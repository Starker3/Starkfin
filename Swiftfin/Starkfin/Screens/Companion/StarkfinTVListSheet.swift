//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import SwiftUI

/// The TV list (iOS part 4 spec §1): the TVs this phone can control, each with its name and app and what it's playing,
/// read every second while open (`StarkfinCompanionHost`). Plan ruling P8:
/// - To connect (`onChoose` is `nil`): "This iPhone" first, which disconnects, and a check on the connected row.
///   Choosing a TV connects and closes the list.
/// - "Play on…" (`onChoose` set): the TVs only; choosing one hands it to `onChoose` and closes the list.
struct StarkfinTVListSheet: View {

    @Environment(\.dismiss)
    private var dismiss

    let companion: StarkfinCompanionStore
    var onChoose: ((CompanionSession) -> Void)?

    private var isConnecting: Bool {
        onChoose == nil
    }

    var body: some View {
        NavigationStack {
            List {
                if isConnecting {
                    thisDeviceRow
                }

                ForEach(companion.targets) { session in
                    row(session)
                }

                if companion.targets.isEmpty {
                    emptyRow
                }
            }
            .scrollContentBackground(.hidden)
            .starkfinBackground()
            .navigationTitle(isConnecting ? "TVs" : "Play on a TV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.close) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }

    private var thisDeviceRow: some View {
        let isSelected = companion.link == nil

        return Button {
            companion.disconnect()
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: UIDevice.isPad ? "ipad" : "iphone")
                    .font(.title3)
                    .foregroundStyle(isSelected ? StarkfinTheme.accent : StarkfinTheme.text)
                    // The icons stop growing at the first accessibility size, so the name has room (QA, largest text).
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .accessibilityHidden(true)

                Text(CompanionCopy.thisDevice(StarkfinDevice.name))
                    .font(.body)
                    .foregroundStyle(StarkfinTheme.text)

                Spacer(minLength: 8)

                if isSelected {
                    checkmark
                }
            }
        }
        .listRowBackground(StarkfinTheme.surface)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func row(_ session: CompanionSession) -> some View {
        let isConnected = isConnecting && companion.link?.deviceID == session.deviceID
        let playing = CompanionTargets.nowPlayingLine(of: session)
        let spoken = [
            companion.title(of: session),
            playing.map { "playing \($0)" },
        ]
            .compactMap(\.self)
            .joined(separator: ", ")

        return Button {
            if let onChoose {
                onChoose(session)
            } else {
                companion.connect(to: session)
            }
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "tv")
                    .font(.title3)
                    .foregroundStyle(isConnected ? StarkfinTheme.accent : StarkfinTheme.text)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(companion.title(of: session))
                        .font(.body)
                        .foregroundStyle(StarkfinTheme.text)

                    if let playing {
                        Text(playing)
                            .font(.subheadline)
                            .foregroundStyle(StarkfinTheme.dimText)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                if isConnected {
                    checkmark
                }
            }
        }
        .listRowBackground(StarkfinTheme.surface)
        .accessibilityLabel(Text(verbatim: spoken))
        .accessibilityAddTraits(isConnected ? .isSelected : [])
    }

    /// "No TVs found…" once a read has answered; before, a spinner, or "Couldn't reach the server." while the reads
    /// fail (plan ruling P8).
    private var emptyRow: some View {
        Group {
            if companion.hasRead {
                Text(companion.listsHousehold ? CompanionCopy.noHouseholdTVs : CompanionCopy.noTVs)
                    .font(.subheadline)
                    .foregroundStyle(StarkfinTheme.dimText)
            } else if companion.lastReadFailed {
                Text(CompanionCopy.serverUnreachable)
                    .font(.subheadline)
                    .foregroundStyle(StarkfinTheme.dimText)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Looking for TVs")
            }
        }
        .listRowBackground(Color.clear)
    }

    private var checkmark: some View {
        Image(systemName: "checkmark")
            .font(.body.weight(.semibold))
            .foregroundStyle(StarkfinTheme.accent)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityHidden(true)
    }
}
