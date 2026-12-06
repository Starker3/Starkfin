#!/usr/bin/env python3
"""A fake Chromecast for testing Starkfin's Cast sender (NER-1073) without hardware.

It advertises itself over Bonjour as `_googlecast._tcp`, accepts TLS on port 8009 with a throwaway self-signed
certificate (as real Chromecasts present a self-signed device certificate), and imitates Google's Default Media
Receiver (app CC1AD845) closely enough for the sender's whole flow:

  CONNECT / CLOSE, PING / PONG (it pings every 5 s too), receiver GET_STATUS / LAUNCH / STOP,
  media LOAD / PLAY / PAUSE / SEEK / SET_PLAYBACK_RATE / STOP / GET_STATUS, with MEDIA_STATUS replies that,
  like the real receiver, include `media` only when it changes, a position that runs on while playing, and
  IDLE/FINISHED at the end of the duration.

It does not prove compatibility with Google's real receiver: it follows the same reading of the protocol as the
sender. The real-device test still has the last word.

Standard library only (plus macOS's `dns-sd` and `openssl`). Optional `--show` plays the stream with ffplay at 10%
volume (restarted on seek and play; closed on pause and stop).

Misbehaviour switches, for the cases that are hard to arrange on a real TV:
  --launch-delay S     answer LAUNCH after S seconds (a cold TV)
  --load-delay S       answer LOAD after S seconds (a slow transcode start)
  --go-silent-after S  after S seconds stop sending and answering heartbeats (the phone should call it lost)
  --stop-app-after S   S seconds after a LOAD, close the receiver app (someone pressed stop on the TV)
  --extra-app-entry    list an extra running app without sessionId/transportId (as some Android TVs do)
  --fail-load          answer every LOAD with LOAD_FAILED

Stream URLs carry the Jellyfin token: the log never prints query strings.

By default only this Mac may connect (the iOS Simulator and tools here); connections from other hosts are refused,
because other devices on the network (Android phones show cast controls for any session on the Wi-Fi) would otherwise
join and receive every status, including the stream URL. It is still advertised on the network, so other devices'
cast lists show it while it runs (Apple's frameworks don't see a local-only Bonjour registration). `--lan` lets any
host connect, for a test from a real iPhone; use it only while testing. `--local-only` keeps the advertisement on this
Mac (visible to `dns-sd`, not to Network.framework).

Usage: python3 -I Scripts/Starkfin/fake-chromecast.py [--name "Starkfin Fake TV"] [--lan] [--show] [switches]
Stop with Ctrl-C.
"""

import argparse
import asyncio
import json
import ipaddress
import os
import re
import shutil
import signal
import ssl
import struct
import subprocess
import sys
import tempfile
import time
import uuid
from urllib.parse import urlsplit

APP_ID = "CC1AD845"
NS_CONNECTION = "urn:x-cast:com.google.cast.tp.connection"
NS_HEARTBEAT = "urn:x-cast:com.google.cast.tp.heartbeat"
NS_RECEIVER = "urn:x-cast:com.google.cast.receiver"
NS_MEDIA = "urn:x-cast:com.google.cast.media"
PLATFORM = "receiver-0"
MAX_FRAME = 64 * 1024
# PAUSE | SEEK | STREAM_VOLUME | STREAM_MUTE
SUPPORTED_MEDIA_COMMANDS = 1 | 2 | 4 | 8


def log(text):
    print(time.strftime("%H:%M:%S"), text, flush=True)


def redact(url):
    """The URL without its query string (it carries the Jellyfin token)."""
    if not isinstance(url, str):
        return url
    parts = urlsplit(url)
    return f"{parts.scheme}://{parts.netloc}{parts.path}" + ("?…" if parts.query else "")


# MARK: - Protobuf CastMessage (fields 1-7)


def _varint(value):
    out = bytearray()
    while value >= 0x80:
        out.append((value & 0x7F) | 0x80)
        value >>= 7
    out.append(value)
    return bytes(out)


def encode(source, destination, namespace, payload):
    body = bytearray()
    body += _varint(1 << 3) + _varint(0)
    for field, text in ((2, source), (3, destination), (4, namespace)):
        data = text.encode()
        body += _varint(field << 3 | 2) + _varint(len(data)) + data
    body += _varint(5 << 3) + _varint(0)
    data = payload.encode()
    body += _varint(6 << 3 | 2) + _varint(len(data)) + data
    return struct.pack(">I", len(body)) + bytes(body)


def decode(body):
    index, fields = 0, {}

    def varint():
        nonlocal index
        result = shift = 0
        while True:
            if index >= len(body) or shift >= 64:
                raise ValueError("bad varint")
            byte = body[index]
            index += 1
            result |= (byte & 0x7F) << shift
            if not byte & 0x80:
                return result
            shift += 7

    while index < len(body):
        key = varint()
        field, wire = key >> 3, key & 7
        if wire == 0:
            fields[field] = varint()
        elif wire == 2:
            length = varint()
            if index + length > len(body):
                raise ValueError("bad length")
            fields[field] = bytes(body[index:index + length])
            index += length
        elif wire == 1:
            index += 8
        elif wire == 5:
            index += 4
        else:
            raise ValueError("bad wire type")

    payload = fields.get(6, b"").decode() if fields.get(5, 0) == 0 else None
    return fields[2].decode(), fields[3].decode(), fields[4].decode(), payload


# MARK: - Shared receiver state (one TV, any number of phones)


class Receiver:

    def __init__(self, options):
        self.options = options
        self.started_at = time.monotonic()
        self.app = None  # {"sessionId", "transportId"}
        self.media = None  # see load()
        self.next_media_session = 1
        self.next_transport = 1
        self.clients = set()
        self.player = None

    # Position

    def position(self):
        media = self.media
        if not media:
            return 0.0
        position = media["base"]
        if media["state"] == "PLAYING":
            position += (time.monotonic() - media["since"]) * media["rate"]
        if media.get("duration"):
            position = min(position, media["duration"])
        return position

    def set_state(self, state, idle_reason=None):
        media = self.media
        media["base"] = self.position()
        media["since"] = time.monotonic()
        media["state"] = state
        media["idleReason"] = idle_reason

    # Statuses

    def receiver_status(self):
        applications = []
        if self.options.extra_app_entry:
            applications.append({"appId": "E8C28D3C", "displayName": "Backdrop", "isIdleScreen": True})
        if self.app:
            applications.append({
                "appId": APP_ID,
                "displayName": "Default Media Receiver",
                "sessionId": self.app["sessionId"],
                "transportId": self.app["transportId"],
                "namespaces": [{"name": NS_MEDIA}],
                "statusText": "Ready To Cast",
            })
        return {"applications": applications, "volume": {"level": 1.0, "muted": False}}

    def media_entries(self, include_media):
        media = self.media
        if not media:
            return []
        entry = {
            "mediaSessionId": media["mediaSessionId"],
            "playerState": media["state"],
            "currentTime": round(self.position(), 3),
            "playbackRate": media["rate"],
            "supportedMediaCommands": SUPPORTED_MEDIA_COMMANDS,
            "volume": {"level": 1.0, "muted": False},
        }
        if media.get("idleReason"):
            entry["idleReason"] = media["idleReason"]
        if include_media:
            entry["media"] = media["info"]
        return [entry]

    # Broadcasts

    def broadcast(self, namespace, payload, source=None, skip=None):
        source = source or self.app_source(namespace)
        for client in list(self.clients):
            # Like a real receiver: only senders with a virtual connection to the source hear from it.
            if client is skip or source not in client.virtual:
                continue
            client.send(source, "*", namespace, payload)

    def app_source(self, namespace):
        return self.app["transportId"] if namespace == NS_MEDIA and self.app else PLATFORM

    def broadcast_media(self, include_media=False, skip=None):
        if not self.app:
            return
        self.broadcast(NS_MEDIA, {"type": "MEDIA_STATUS", "requestId": 0,
                                  "status": self.media_entries(include_media)}, skip=skip)

    def broadcast_receiver(self, skip=None):
        self.broadcast(NS_RECEIVER, {"type": "RECEIVER_STATUS", "requestId": 0,
                                     "status": self.receiver_status()}, source=PLATFORM, skip=skip)

    # App

    def launch(self):
        if not self.app:
            self.app = {"sessionId": str(uuid.uuid4()).upper(), "transportId": f"web-{self.next_transport}"}
            self.next_transport += 1
            log(f"app {APP_ID} launched ({self.app['transportId']})")

    def stop_app(self, reason):
        if not self.app:
            return
        transport = self.app["transportId"]
        self.stop_player()
        self.media = None
        self.app = None
        log(f"app stopped ({reason})")
        for client in list(self.clients):
            if transport in client.virtual:
                client.send(transport, "*", NS_CONNECTION, {"type": "CLOSE"})
                client.virtual.discard(transport)
        self.broadcast_receiver()

    # Optional playback window

    def show(self):
        if not self.options.show or not self.media:
            return
        self.stop_player()
        if self.media["state"] != "PLAYING":
            return
        ffplay = shutil.which("ffplay")
        if not ffplay:
            return
        args = [ffplay, "-loglevel", "error", "-volume", "10", "-window_title", self.options.name,
                "-ss", str(int(self.position())), self.media["info"]["contentId"]]
        self.player = subprocess.Popen(args, stdin=subprocess.DEVNULL)

    def stop_player(self):
        if self.player and self.player.poll() is None:
            self.player.terminate()
        self.player = None

    # Ticks: end of media, scheduled stop

    async def tick(self):
        while True:
            await asyncio.sleep(0.5)
            media = self.media
            if media and media["state"] == "PLAYING" and media.get("duration") and self.position() >= media["duration"]:
                self.set_state("IDLE", "FINISHED")
                self.stop_player()
                log("media finished")
                self.broadcast_media()
            stop_at = self.media and self.media.get("stopAt")
            if stop_at and time.monotonic() >= stop_at:
                self.media["stopAt"] = None
                self.stop_app("--stop-app-after")


# MARK: - One phone's connection


class Client:

    def __init__(self, receiver, reader, writer):
        self.receiver = receiver
        self.reader = reader
        self.writer = writer
        self.virtual = set()
        peer = writer.get_extra_info("peername")
        self.name = f"{peer[0]}:{peer[1]}" if peer else "?"
        self.closed = False

    @property
    def silent(self):
        after = self.receiver.options.go_silent_after
        return after is not None and time.monotonic() - self.receiver.started_at >= after

    def send(self, source, destination, namespace, payload):
        if self.closed:
            return
        if namespace == NS_HEARTBEAT and self.silent:
            return
        text = json.dumps(payload, separators=(",", ":"))
        if namespace != NS_HEARTBEAT:
            log(f"→ {self.name} {short(namespace)} {summary(payload)}")
        self.writer.write(encode(source, destination, namespace, text))

    async def run(self):
        log(f"connected {self.name}")
        heartbeat = asyncio.create_task(self.heartbeat())
        buffer = b""
        try:
            while True:
                data = await self.reader.read(65536)
                if not data:
                    break
                buffer += data
                while len(buffer) >= 4:
                    (length,) = struct.unpack(">I", buffer[:4])
                    if length > MAX_FRAME:
                        raise ValueError(f"frame too large: {length}")
                    if len(buffer) < 4 + length:
                        break
                    body, buffer = buffer[4:4 + length], buffer[4 + length:]
                    await self.handle(*decode(body))
                await self.writer.drain()
        except (ConnectionError, ValueError, ssl.SSLError) as error:
            log(f"connection error {self.name}: {error}")
        finally:
            self.closed = True
            heartbeat.cancel()
            self.receiver.clients.discard(self)
            self.writer.close()
            log(f"disconnected {self.name}")

    async def heartbeat(self):
        while True:
            await asyncio.sleep(5)
            self.send(PLATFORM, "*", NS_HEARTBEAT, {"type": "PING"})
            await self.writer.drain()

    async def handle(self, source, destination, namespace, payload):
        if payload is None:
            return
        message = json.loads(payload)
        kind = message.get("type")
        request_id = message.get("requestId", 0)
        receiver = self.receiver

        if namespace == NS_HEARTBEAT:
            if kind == "PING" and not self.silent:
                self.send(destination, source, NS_HEARTBEAT, {"type": "PONG"})
            return

        log(f"← {self.name} {short(namespace)} {summary(message)} (to {destination})")

        if namespace == NS_CONNECTION:
            if kind == "CONNECT":
                self.virtual.add(destination)
                receiver.clients.add(self)
            elif kind == "CLOSE":
                self.virtual.discard(destination)
            return

        if namespace == NS_RECEIVER:
            if kind == "GET_STATUS":
                self.reply_receiver(source, request_id)
            elif kind == "LAUNCH":
                if message.get("appId") != APP_ID:
                    self.send(PLATFORM, source, NS_RECEIVER,
                              {"type": "LAUNCH_ERROR", "requestId": request_id, "reason": "NOT_FOUND"})
                    return
                if not receiver.app and receiver.options.launch_delay:
                    await asyncio.sleep(receiver.options.launch_delay)
                receiver.launch()
                self.reply_receiver(source, request_id)
                receiver.broadcast_receiver(skip=self)
            elif kind == "STOP":
                if receiver.app and message.get("sessionId") in (None, receiver.app["sessionId"]):
                    receiver.stop_app("STOP from a phone")
                self.reply_receiver(source, request_id)
            else:
                self.send(PLATFORM, source, NS_RECEIVER, {"type": "INVALID_REQUEST", "requestId": request_id,
                                                         "reason": "INVALID_COMMAND"})
            return

        if namespace == NS_MEDIA:
            await self.handle_media(source, destination, message, kind, request_id)

    def reply_receiver(self, destination, request_id):
        self.send(PLATFORM, destination, NS_RECEIVER,
                  {"type": "RECEIVER_STATUS", "requestId": request_id, "status": self.receiver.receiver_status()})

    async def handle_media(self, source, destination, message, kind, request_id):
        receiver = self.receiver
        app = receiver.app
        if not app or destination != app["transportId"]:
            return

        def reply(include_media=False):
            self.send(app["transportId"], source, NS_MEDIA,
                      {"type": "MEDIA_STATUS", "requestId": request_id,
                       "status": receiver.media_entries(include_media)})

        def error(kind_, reason):
            self.send(app["transportId"], source, NS_MEDIA, {"type": kind_, "requestId": request_id, "reason": reason})

        if kind == "GET_STATUS":
            reply(include_media=True)
            return

        if kind == "LOAD":
            if receiver.options.load_delay:
                await asyncio.sleep(receiver.options.load_delay)
            if receiver.options.fail_load:
                error("LOAD_FAILED", "--fail-load")
                return
            info = dict(message.get("media") or {})
            stream = info.get("contentId") or info.get("contentUrl")
            info["contentId"] = stream
            duration = info.get("duration")
            receiver.stop_player()
            receiver.media = {
                "mediaSessionId": receiver.next_media_session,
                "info": info,
                "duration": duration if isinstance(duration, (int, float)) and duration > 0 else None,
                "base": float(message.get("currentTime") or 0),
                "since": time.monotonic(),
                "rate": float(message.get("playbackRate") or 1),
                "state": "PLAYING" if message.get("autoplay", True) else "PAUSED",
                "idleReason": None,
                "stopAt": (time.monotonic() + receiver.options.stop_app_after)
                if receiver.options.stop_app_after is not None else None,
            }
            receiver.next_media_session += 1
            title = (info.get("metadata") or {}).get("title")
            log(f"loaded “{title}” {redact(stream)} at {receiver.media['base']:.0f}s, {receiver.media['state']}")
            reply(include_media=True)
            receiver.broadcast_media(include_media=True, skip=self)
            receiver.show()
            return

        media = receiver.media
        if not media or message.get("mediaSessionId") != media["mediaSessionId"]:
            error("INVALID_REQUEST", "INVALID_MEDIA_SESSION_ID")
            return

        if kind == "PLAY":
            receiver.set_state("PLAYING")
        elif kind == "PAUSE":
            receiver.set_state("PAUSED")
        elif kind == "SEEK":
            media["base"] = float(message.get("currentTime") or 0)
            media["since"] = time.monotonic()
        elif kind == "SET_PLAYBACK_RATE":
            receiver.set_state(media["state"])
            media["rate"] = float(message.get("playbackRate") or 1)
        elif kind == "STOP":
            receiver.set_state("IDLE", "CANCELLED")
        else:
            error("INVALID_REQUEST", "INVALID_COMMAND")
            return

        reply()
        receiver.broadcast_media(skip=self)
        if kind == "STOP":
            receiver.stop_player()
        elif kind in ("PLAY", "PAUSE", "SEEK"):
            receiver.show()


def short(namespace):
    return namespace.rsplit(".", 1)[-1]


def summary(message):
    shown = {}
    for key, value in message.items():
        if key in ("status",):
            entries = value if isinstance(value, list) else [value]
            shown[key] = [
                {k: v for k, v in entry.items() if k in ("playerState", "currentTime", "idleReason", "mediaSessionId")}
                if isinstance(entry, dict) and "playerState" in entry
                else {"apps": [a.get("appId") for a in entry.get("applications", [])]} if isinstance(entry, dict) else entry
                for entry in entries
            ]
        elif key == "media":
            shown[key] = {"contentId": redact((value or {}).get("contentId"))}
        else:
            shown[key] = value
    return json.dumps(shown, separators=(",", ":"))


# MARK: - Main


def local_addresses():
    """This Mac's own addresses (loopback and every interface), the only peers allowed without --lan."""
    addresses = {ipaddress.ip_address("127.0.0.1"), ipaddress.ip_address("::1")}
    output = subprocess.run(["ifconfig"], capture_output=True, text=True).stdout
    for match in re.finditer(r"\binet6? ([0-9a-fA-F:.]+)", output):
        try:
            addresses.add(ipaddress.ip_address(match.group(1)))
        except ValueError:
            pass
    return addresses


def make_certificate(directory):
    key, cert = os.path.join(directory, "key.pem"), os.path.join(directory, "cert.pem")
    subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", key, "-out", cert,
                    "-days", "2", "-subj", "/CN=Starkfin Fake Chromecast"], check=True, capture_output=True)
    return cert, key


async def main(options):
    receiver = Receiver(options)
    workdir = tempfile.mkdtemp(prefix="fake-chromecast-")
    cert, key = make_certificate(workdir)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(cert, key)

    allowed = None if options.lan else local_addresses()
    refused = set()

    async def on_connect(reader, writer):
        peer = writer.get_extra_info("peername")
        if allowed is not None and (not peer or ipaddress.ip_address(peer[0].split("%")[0]) not in allowed):
            host = peer[0] if peer else "?"
            if host not in refused:
                refused.add(host)
                log(f"refusing {host} (not this Mac; use --lan to allow the network); further attempts not logged")
            writer.close()
            return
        await Client(receiver, reader, writer).run()

    server = await asyncio.start_server(on_connect, host=options.host, port=options.port, ssl=context)
    device_id = options.id or uuid.uuid4().hex
    txt = [f"id={device_id}", f"fn={options.name}", "md=Starkfin Fake Chromecast", "ca=4101", "ve=05", "st=0", "rs="]
    service = f"Starkfin-Fake-{device_id[:8]}"
    scope = ["-lo"] if options.local_only else []
    bonjour = subprocess.Popen(["dns-sd"] + scope + ["-R", service, "_googlecast._tcp", "local", str(options.port)] + txt,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    log(f"“{options.name}” on port {options.port}, advertised as {service} (id {device_id[:8]}…), "
        + ("any host may connect" if options.lan else "only this Mac may connect"))
    tick = asyncio.create_task(receiver.tick())

    stop = asyncio.Event()
    loop = asyncio.get_running_loop()
    for signum in (signal.SIGINT, signal.SIGTERM):
        loop.add_signal_handler(signum, stop.set)
    try:
        await stop.wait()
    finally:
        tick.cancel()
        receiver.stop_player()
        bonjour.terminate()
        server.close()
        shutil.rmtree(workdir, ignore_errors=True)
        log("stopped")


def parse():
    parser = argparse.ArgumentParser(description="A fake Chromecast (Default Media Receiver) for testing.")
    parser.add_argument("--name", default="Starkfin Fake TV", help="the name phones show")
    parser.add_argument("--id", help="the Bonjour TXT id (default: random each run)")
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=8009)
    parser.add_argument("--lan", action="store_true", help="let any host connect (for a real iPhone)")
    parser.add_argument("--local-only", action="store_true", help="advertise on this Mac only (dns-sd sees it)")
    parser.add_argument("--show", action="store_true", help="play the stream with ffplay at 10%% volume")
    parser.add_argument("--launch-delay", type=float, default=0)
    parser.add_argument("--load-delay", type=float, default=0)
    parser.add_argument("--go-silent-after", type=float)
    parser.add_argument("--stop-app-after", type=float)
    parser.add_argument("--extra-app-entry", action="store_true")
    parser.add_argument("--fail-load", action="store_true")
    return parser.parse_args()


if __name__ == "__main__":
    try:
        asyncio.run(main(parse()))
    except KeyboardInterrupt:
        sys.exit(0)
