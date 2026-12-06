//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import SwiftUI

struct VideoPlayer: View {

    @Router
    private var router

    @State
    private var safeAreaInsets: EdgeInsets = .init()
    @State
    private var viewState: ViewState = .init()

    #if os(tvOS)
    /// Starkfin: the failure alert's message, once the server ping is back (NER-887). The alert waits for it.
    @State
    private var starkfinFailureMessage: String?
    #endif

    let mediaSession: MediaSession

    #if os(iOS)
    private var remotePlaybackBody: some View {
        VStack(spacing: 16) {
            Image(systemName: "tv")
                .font(.system(size: 56))

            // swiftlint:disable:next nested_l10n
            Text(L10n.castingTo(mediaSession.player?.displayTitle ?? L10n.unknown))
                .font(.title2)

            if mediaSession.state == .playback, !mediaSession.playbackState.isReady {
                Text(L10n.castConnectionSuspended)
                    .font(.callout)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
    }
    #endif

    private var starkfinIsShowingFailure: Bool {
        #if os(tvOS)
        mediaSession.state == .error && starkfinFailureMessage != nil
        #else
        mediaSession.state == .error
        #endif
    }

    private var starkfinFailureText: String {
        #if os(tvOS)
        starkfinFailureMessage ?? L10n.unableToLoadThisItem
        #else
        L10n.unableToLoadThisItem
        #endif
    }

    var body: some View {
        Container(
            viewState: viewState,
            mediaSession: mediaSession,
            videoSize: { (mediaSession.player as? any VideoMediaPlayer)?.videoState.videoSize ?? .zero }
        ) { videoLayout in
            if let player = mediaSession.player as? any VideoMediaPlayer {
                return player.videoPlayerBody(layout: videoLayout).eraseToAnyView()
            }

            #if os(iOS)
            if mediaSession.isRemotePlayback {
                return remotePlaybackBody.eraseToAnyView()
            }
            #endif

            return Color.black.eraseToAnyView()
        } subtitles: { videoLayout, bottomClearance in
            // Starkfin: the player's own subtitles, above the dimming and clear of the controls (NER-1084).
            if let player = mediaSession.player as? any VideoMediaPlayer {
                return player.subtitleOverlayBody(layout: videoLayout, bottomClearance: bottomClearance).eraseToAnyView()
            }

            return EmptyView().eraseToAnyView()
        } playbackControls: {
            PlaybackControls()
        }
        .onAppear {
            if mediaSession.player == nil, mediaSession.state != .stopped {
                mediaSession.attach(player: Defaults[.VideoPlayer.mediaPlayerType].makePlayer())
            }
        }
        .prefersStatusBarHidden(!viewState.isPresentingControls)
        .onChange(of: mediaSession.commandError, initial: true) { _, message in
            guard let message else { return }

            viewState.toastProxy.present(message, systemName: "exclamationmark.triangle")
        }
        .preference(
            key: PresentationControllerShouldDismissPreferenceKey.self,
            value: viewState.presentationControllerShouldDismiss
        )
        .onChange(of: mediaSession.state, initial: true) { _, newState in
            if newState == .stopped, !viewState.isBeingDismissed {
                router.dismiss()
            }
        }
        .alert(
            L10n.error,
            isPresented: .constant(starkfinIsShowingFailure)
        ) {
            Button(L10n.retry) { mediaSession.retry() }

            Button(L10n.close, role: .cancel) {
                mediaSession.stop()
                router.dismiss()
            }
        } message: {
            Text(starkfinFailureText)
        }
        #if os(tvOS)
        // Starkfin: says whether the server is down before the alert does (NER-887).
        .task(id: mediaSession.state == .error) {
            starkfinFailureMessage = nil
            guard mediaSession.state == .error else { return }

            let reachable = await StarkfinServerPing.isReachable()
            guard !Task.isCancelled else { return }

            starkfinFailureMessage = PlaybackStallAdvice.failureMessage(
                serverReachable: reachable,
                fallback: L10n.unableToLoadThisItem
            )
        }
        // Starkfin: a spinner while playback waits for data, and why when it can tell (NER-887).
        .starkfinStallNotice(mediaSession)
        // Starkfin: posters in the player's panels don't start playback on Play/Pause (NER-890).
        .environment(\.starkfinPosterPlay, false)
        // Starkfin: asks before a slow line plays Original (NER-793).
        .starkfinQualityPrompt()
        #endif
        .environment(\.safeAreaInsets, safeAreaInsets)
        .colorScheme(.dark)
        .supportedOrientations(.allButUpsideDown)
        .ignoresSafeArea()
        .persistentSystemOverlays(.hidden)
        .toolbar(.hidden, for: .navigationBar)
        .onSizeChanged { _, safeArea in
            self.safeAreaInsets = safeArea.max(EdgeInsets.edgePadding)
        }
    }
}
