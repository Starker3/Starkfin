<div align="center">
  <img src="readme/icon.png" alt="Starkfin app icon" width="128" height="128">
  <h1>Starkfin</h1>
  <p>A <a href="https://jellyfin.org">Jellyfin</a> app for Apple TV, iPhone and iPad, built on <a href="https://github.com/jellyfin/Swiftfin">Swiftfin</a>.</p>
  <p><a href="https://starkfin.app"><b>starkfin.app</b></a> · <a href="https://starkfin.app/guides/">Guides</a> · <a href="https://starkfin.app/support/">Support</a> · <a href="https://starkfin.app/privacy/">Privacy</a></p>
</div>

<p align="center"><img src="readme/tv-home.jpg" alt="Starkfin's Home screen on Apple TV: a large picture of the episode in focus, with Continue Watching underneath" width="100%"></p>

This is the source code of Starkfin 1.0, the version on the App Store. Most development happens in a private repository, and each App Store release is published here with a tag. Issues and pull requests are welcome. Accepted changes go into the next release. For help with the app, see [starkfin.app/support](https://starkfin.app/support/).

## What Starkfin adds to Swiftfin

<table>
  <tr>
    <td width="50%"><img src="readme/tv-whos-watching.jpg" alt="Who's Watching on Apple TV, with a profile picture for each person"></td>
    <td width="50%"><img src="readme/tv-film.jpg" alt="A film's page on Apple TV, with its artwork, details and Play button"></td>
  </tr>
  <tr>
    <td><b>Who's Watching.</b> Each person picks their profile when the app opens, and gets their own Continue Watching and favourites. Profiles can have a PIN.</td>
    <td><b>A new look.</b> Home, film and show pages, libraries and search are redesigned for the TV.</td>
  </tr>
  <tr>
    <td><img src="readme/tv-requests.jpg" alt="Requests on Apple TV: titles you asked for, each marked pending, processing or available"></td>
    <td align="center"><img src="readme/phone-home.jpg" alt="Home on iPhone" width="31%"> <img src="readme/phone-film.jpg" alt="A film's page on iPhone" width="31%"> <img src="readme/phone-remote.jpg" alt="The iPhone working as the remote for a TV" width="31%"></td>
  </tr>
  <tr>
    <td><b>Requests.</b> Find films and shows that aren't in the library and request them through Seerr. It goes through the <a href="https://github.com/n00bcodr/Jellyfin-Enhanced">Jellyfin Enhanced</a> plugin, so the app needs only your Jellyfin sign-in.</td>
    <td><b>iPhone and iPad.</b> The same app on your phone, which can also play things on a TV running Starkfin and work as its remote.</td>
  </tr>
</table>

With the Homestead plugin on the server, one Jellyfin account can hold a whole household's profiles, with rating limits for children. Playback, server support and everything else come from Swiftfin.

For Samsung TVs there's [Starkfin-other](https://github.com/Starker3/Starkfin-other).

## Building

Open `Swiftfin.xcodeproj` in Xcode. The `Swiftfin tvOS` scheme builds the Apple TV app, and `Swiftfin` builds the iPhone and iPad app.

To sign it, create `XcodeConfig/DevelopmentTeam.xcconfig` containing `DEVELOPMENT_TEAM = <your team ID>` and a `PRODUCT_BUNDLE_IDENTIFIER` of your own.

The StarkfinKit package has its own tests: `cd StarkfinKit && swift test`.

## Licence

Starkfin's code is under the [Mozilla Public License 2.0](LICENSE.md), like Swiftfin. Swiftfin's files keep their Jellyfin copyright line. Starkfin's own files are Copyright (c) 2026 Starkfin contributors.

The MPL doesn't cover the Starkfin name, logo, icons, screenshots or other artwork. They are Copyright (c) 2026 Starker3, all rights reserved. [ARTWORK.md](ARTWORK.md) lists them, along with the images that come from someone else. If you publish a modified version, give it a different name and replace them.

Libraries the app uses keep their own licences, listed in the app under **Open-source licences** in Settings. The video player uses libmpv, which is distributed under the GPL.

The films and shows in the screenshots are made up, for illustration only. Jellyfin is a trademark of its owners, and Starkfin isn't made by the Jellyfin project.
