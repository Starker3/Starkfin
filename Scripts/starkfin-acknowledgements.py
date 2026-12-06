#!/usr/bin/env python3
"""Build Swiftfin tvOS/Resources/Acknowledgements.json for Settings > Open-source licences.

Usage: starkfin-acknowledgements.py [--ios] <SourcePackages/checkouts folder>
With --ios it writes Swiftfin/Resources/Acknowledgements.json for the iOS app instead, which also lists the iOS-only packages.

Run it after adding, removing or updating a Swift package. It reads Package.resolved for the package
URLs and versions, and each checkout's licence file. Build-time-only packages (macros, CLI tools) and
packages only the iOS app uses are left out.

With --ios the libmpv entry also carries Libmpv.xcframework's SOURCE_NOTICES.txt (mpv's and FFmpeg's
copyright notices and the full GPL and LGPL texts), read from the artifacts folder beside the checkouts.
"""
import json
import pathlib
import re
import sys

# Libmpv.xcframework's own notices, relative to the SourcePackages folder that holds the checkouts.
LIBMPV_NOTICES = pathlib.Path("artifacts/mpvui/Libmpv-GPL/Libmpv.xcframework/SOURCE_NOTICES.txt")

ROOT = pathlib.Path(__file__).resolve().parent.parent
RESOLVED = ROOT / "Swiftfin.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
OUT = ROOT / "Swiftfin tvOS/Resources/Acknowledgements.json"
IOS_OUT = ROOT / "Swiftfin/Resources/Acknowledgements.json"

# Not in the tvOS app: build-time only, or iOS only.
SKIP = {"swift-syntax", "swift-argument-parser", "statefulmacro",
        "lnpopupcontroller", "lnpopupui", "lnswiftuiutils", "mantis"}
# Not in the iOS app: build-time only, or tvOS only.
IOS_SKIP = {"swift-syntax", "swift-argument-parser", "statefulmacro", "tvospicker"}

LICENCE_NAMES = [
    (r"Mozilla Public License,? (Version|v\.?) ?2\.0", "MPL 2.0"),
    (r"GNU LESSER GENERAL PUBLIC LICENSE", "LGPL"),
    (r"GNU GENERAL PUBLIC LICENSE", "GPL"),
    (r"Apache License,?\s+Version 2\.0", "Apache 2.0"),
    (r"Permission is hereby granted, free of charge", "MIT"),
    (r"Redistribution and use in source and binary forms", "BSD"),
    (r"This software is provided 'as-is'", "zlib"),
]


def licence_name(text):
    for pattern, name in LICENCE_NAMES:
        if re.search(pattern, text, re.IGNORECASE):
            return name
    return "See licence"


def licence_text(folder):
    for path in sorted(folder.iterdir()):
        if re.match(r"(LICEN[CS]E|COPYING)(\.(md|txt))?$", path.name, re.IGNORECASE) and path.is_file():
            return path.read_text(errors="replace").strip()
    return None


def main():
    # Starkfin for iOS: `--ios` writes the iOS app's list (iOS foundation plan, Task 11).
    ios = sys.argv[1] == "--ios"
    checkouts = pathlib.Path(sys.argv[2] if ios else sys.argv[1])
    skip = IOS_SKIP if ios else SKIP
    out = IOS_OUT if ios else OUT
    pins = json.loads(RESOLVED.read_text())["pins"]
    entries = []
    for pin in pins:
        identity = pin["identity"]
        if identity in skip:
            continue
        url = pin["location"].removesuffix(".git")
        folder = checkouts / url.rstrip("/").split("/")[-1]
        if not folder.exists():
            folder = next((p for p in checkouts.iterdir() if p.name.lower() == identity), folder)
        text = licence_text(folder) if folder.exists() else None
        if text is None:
            sys.exit(f"No licence file for {identity} in {folder}")
        state = pin.get("state", {})
        licence = licence_name(text)
        entries.append({
            "name": url.rstrip("/").split("/")[-1],
            "version": state.get("version") or (state.get("revision") or "")[:8],
            "url": url,
            "licence": licence,
            "text": text,
        })

    vendored = [
        ("Swiftfin", "", "https://github.com/jellyfin/Swiftfin", ROOT / "LICENSE.md",
         "Starkfin is built on Swiftfin, the Jellyfin client for Apple devices. Starkfin's own code is under the same licence."),
        ("MPVUI", "0.7.0", "https://github.com/LePips/MPVUI", ROOT / "Vendor/MPVUI/LICENSE",
         "A copy is kept in Vendor/MPVUI with Starkfin's fixes, listed in Vendor/MPVUI/STARKFIN.md."),
    ]
    for name, version, url, path, note in vendored:
        text = path.read_text(errors="replace").strip()
        entries.append({"name": name, "version": version, "url": url, "licence": licence_name(text),
                        "text": f"{note}\n\n{text}"})

    libmpv_text = (
        "The video player uses a build of libmpv, with FFmpeg and the libraries they depend on, made by the "
        "MPVUI project (Libmpv.xcframework from the MPVUI 0.7.0 release). This build is licensed under the "
        "GNU General Public License.\n\n"
        "The source code and build scripts for this build are available from the MPVUI project: "
        "https://github.com/LePips/MPVUI. The upstream sources are at https://github.com/mpv-player/mpv and "
        "https://ffmpeg.org.\n\n"
    )
    if ios:
        # Starkfin for iOS: the notices and licence texts the build ships with, in full (App Store readiness C11).
        # The Apple TV keeps the link until its page is checked with this much text on the A10X.
        notices = checkouts.parent / LIBMPV_NOTICES
        if not notices.is_file():
            sys.exit(f"No {LIBMPV_NOTICES.name} at {notices}")
        libmpv_text += ("The notices and licences that come with this build follow.\n\n"
                        + notices.read_text(errors="replace").strip())
    else:
        libmpv_text += "The full text of the GNU General Public License is at https://www.gnu.org/licenses/gpl-3.0.html."
    entries.append({
        "name": "libmpv and FFmpeg",
        "version": "MPVUI 0.7.0 release",
        "url": "https://github.com/LePips/MPVUI/releases/tag/0.7.0",
        "licence": "GPL",
        "text": libmpv_text,
    })

    entries.sort(key=lambda e: e["name"].lower())
    out.write_text(json.dumps(entries, indent=1, ensure_ascii=False) + "\n")
    print(f"{len(entries)} entries, {out.stat().st_size // 1024} KB -> {out.relative_to(ROOT)}")
    for e in entries:
        print(f"  {e['name']:32} {e['licence']}")


if __name__ == "__main__":
    main()
