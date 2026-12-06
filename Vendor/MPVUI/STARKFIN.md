# MPVUI (vendored)

A copy of [LePips/MPVUI](https://github.com/LePips/MPVUI) **0.7.0** (`23ba5a72375d7472a15898418a49de2c2e9d0d9a`), the version upstream Swiftfin pins. Only `Package.swift`, `Sources`, `Tests`, `LICENSE` and `README.md` are copied. The libmpv binary still downloads from MPVUI's GitHub release (see `Package.swift`).

It's vendored so Starkfin can carry fixes MPVUI hasn't released yet. Each change is marked `// Starkfin:` and listed here. When MPVUI releases a version containing them, switch the project back to the remote package and delete this folder.

## Starkfin changes

- `Sources/Views/MPVDisplayMatchingCoordinator.swift`: **Match Frame Rate stall on Apple TV.**
  - **The race:** tvOS can post `AVDisplayManagerModeSwitchEnd` while `isDisplayModeSwitchInProgress` still reads `true`. No further notification follows, so the coordinator kept its "switching" flag, and mpv stayed paused while the player reported playing.
  - **The fix:** while a switch is reported in progress, the coordinator re-reads the display manager until it reports the switch finished. As a safety net, it releases the pause after 10 s.

- `Sources/Engine/MPVAppleSessionAdapter.swift`: **host presentation on tvOS** (NER-846).
  - **The problem:** MPVUI sets `avfoundation-presentation=media` on every Apple platform. Media mode keeps the `AVSampleBufferDisplayLayer` timebase on the host clock and servos it to follow mpv's audio clock, re-anchoring after pause/resume and on large errors. Its own comment says re-anchors "repeat, skip, or drop frames" (plezy#1776). On the Apple TV this showed as a single-frame skip every few seconds and heavy judder after a pause or display sleep, with mpv reporting no dropped frames.
  - **The fix:** tvOS uses `host`, which is libmpv's own tvOS default ("tvOS has no PiP. Use host timebase to avoid accumulated drift"). iOS keeps `media`, which picture in picture needs.
  - **Upstream:** reported as [LePips/MPVUI#11](https://github.com/LePips/MPVUI/issues/11) (1 Nov 2026), with a PR offered. Same symptom as [edde746/plezy#1776](https://github.com/edde746/plezy/issues/1776). When updating MPVUI, check that issue before dropping this change.
