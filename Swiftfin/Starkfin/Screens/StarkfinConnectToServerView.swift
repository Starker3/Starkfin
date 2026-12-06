//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Shared/Views/ConnectToServerView/ConnectToServerView.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

import Combine
import SwiftUI

/// Server selection in the Starkfin look (iOS foundation spec 3, owner 17 Nov). Swiftfin's behaviour: the view
/// model, local discovery every 12 s and the duplicate-server sheet of `ConnectToServerView`. The wording follows
/// the Apple TV's Connect panel.
struct StarkfinConnectToServerView: View {

    @FocusState
    private var isURLFocused: Bool

    @Router
    private var router

    @State
    private var duplicateServer: ServerState?
    @State
    private var url = ""

    /// Its `@Stateful` core is built here, not on body's first `events` read (NER-797).
    @StateObject
    private var viewModel: ConnectToServerViewModel = {
        let viewModel = ConnectToServerViewModel()
        _ = viewModel.events
        return viewModel
    }()

    private let timer = Timer.publish(every: 12, on: .main, in: .common).autoconnect()

    private var isConnecting: Bool {
        viewModel.state == .connecting
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                StarkfinWordmark()
                    .padding(.top, 24)

                Text(L10n.connectToJellyfinServerStart)
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(StarkfinTheme.dimText)

                TextField(L10n.url, text: $url)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .focused($isURLFocused)
                    .onSubmit(connect)
                    .disabled(isConnecting)
                    .starkfinField()

                if isConnecting {
                    Button(L10n.cancel, role: .cancel) {
                        viewModel.cancel()
                    }
                    .buttonStyle(StarkfinPillButtonStyle())
                } else {
                    Button(L10n.connect, action: connect)
                        .buttonStyle(StarkfinPillButtonStyle(isProminent: true))
                        .disabled(url.isEmpty)
                }

                localServers
            }
            .padding(24)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .starkfinBackground()
        .preferredColorScheme(.dark)
        .navigationTitle(L10n.connect)
        .toolbarTitleDisplayMode(.inline)
        .navigationBarCloseButton(disabled: isConnecting) {
            router.dismiss()
        }
        .topBarTrailing {
            if isConnecting {
                ProgressView()
            }
        }
        .interactiveDismissDisabled(isConnecting)
        .onFirstAppear {
            isURLFocused = true
            viewModel.searchForServers()
        }
        .onReceive(timer) { _ in
            guard !isConnecting else { return }

            viewModel.searchForServers()
        }
        .onReceive(viewModel.events, perform: onEvent)
        .sheet(item: $duplicateServer) { server in
            ConnectToServerView.DuplicateServerConnectionView(server: server) {
                viewModel.addConnection(serverState: server)
                duplicateServer = nil
                router.dismiss()
            }
        }
        .errorMessage($viewModel.error)
    }

    private var localServers: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.localServers)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(StarkfinTheme.dimText)

            if viewModel.localServers.isEmpty {
                Text(L10n.noLocalServersFound)
                    .font(.callout)
                    .foregroundStyle(StarkfinTheme.dimText)
            } else {
                ForEach(viewModel.localServers) { server in
                    Button {
                        url = server.currentURL.absoluteString
                        connect()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(server.name)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(StarkfinTheme.text)

                                Text(server.currentURL.absoluteString)
                                    .font(.footnote)
                                    .foregroundStyle(StarkfinTheme.dimText)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .foregroundStyle(StarkfinTheme.dimText)
                        }
                        .starkfinField()
                    }
                    .buttonStyle(StarkfinPressableButtonStyle())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(isConnecting)
    }

    private func connect() {
        guard !url.isEmpty, !isConnecting else { return }

        isURLFocused = false
        viewModel.connect(url: url)
    }

    private func onEvent(_ event: ConnectToServerViewModel._Event) {
        switch event {
        case let .connected(server):
            UIDevice.feedback(.success)
            Notifications[.didConnectToServer].post(server)
            router.dismiss()

        case let .duplicateServer(server):
            UIDevice.feedback(.warning)
            duplicateServer = server

        case .error:
            UIDevice.feedback(.error)
            isURLFocused = true
        }
    }
}
