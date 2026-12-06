//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import JellyfinAPI
import StarkfinKit
import SwiftUI

/// Settings' language menus (owner, 16 Nov): upstream's `CulturePicker` listed all of the server's ~500
/// languages, which made the menu slow to use. This one shows None, English, the current choice when it isn't
/// on the list (or the stored code itself, when the server doesn't list it), the other twelve alphabetically,
/// with fixed English names (`LanguageMenuRules`), then "More languages…", which pushes the full list. It
/// stores the culture's `ThreeLetterISOLanguageName`, as `CulturePicker` does. The item editor keeps
/// `CulturePicker`'s full list.
struct StarkfinLanguagePicker: View {

    @Router
    private var router

    @StateObject
    private var viewModel: PagingLibraryViewModel<CultureLibrary>

    /// Back on this row when "More languages…" closes: tvOS otherwise puts focus at the top of Settings.
    @FocusState
    private var isRowFocused: Bool

    private let title: String
    private let selection: Binding<String?>

    init(_ title: String, threeLetterISOLanguageName: Binding<String?>) {
        self.title = title
        self.selection = threeLetterISOLanguageName
        self._viewModel = .init(wrappedValue: .init(library: .init()))
    }

    private var cultures: [CultureDto] {
        Array(viewModel.elements)
    }

    var body: some View {
        let cultures = cultures
        let menu = LanguageMenuRules.menu(
            cultures.map(\.starkfinLanguageMenuCulture),
            current: selection.wrappedValue,
            code: .threeLetter
        )

        ListRowMenu(
            title,
            subtitle: menu.selectedRow.map { menu.rows[$0].name }
        ) {
            // Tagged by row position. A stored code the server doesn't list has a row (no culture): picking it
            // keeps the stored value.
            Picker(
                title,
                selection: Binding<Int?>(
                    get: { menu.selectedRow },
                    set: { position in
                        guard let position else {
                            selection.wrappedValue = nil
                            return
                        }
                        guard let culture = menu.rows[position].culture else { return }

                        selection.wrappedValue = cultures[culture].threeLetterISOLanguageName
                    }
                )
            ) {
                Text(L10n.none)
                    .tag(nil as Int?)

                ForEach(Array(menu.rows.enumerated()), id: \.offset) { position, row in
                    Text(row.name)
                        .tag(position as Int?)
                }
            }
            .pickerStyle(.inline)

            Button("More languages…") {
                router.route(to: .starkfinLanguages(title: title, cultures: cultures, selection: selection) {
                    Task { @MainActor in
                        // After the pop's animation, or tvOS moves focus again.
                        try? await Task.sleep(for: .milliseconds(500))
                        isRowFocused = true
                    }
                })
            }
        }
        .focused($isRowFocused)
        .enabled(viewModel.state == .content)
        .onFirstAppear {
            viewModel.refresh()
        }
    }
}

/// "More languages…": the server's full list, as `CulturePicker` showed it, with None first. Picking one sets
/// it and goes back to Settings.
struct StarkfinLanguageListView: View {

    @Router
    private var router

    @FocusState
    private var focusedRow: Int?

    let title: String
    let cultures: [CultureDto]
    let selection: Binding<String?>
    /// When the page closes, by a pick or by Back.
    let onClose: () -> Void

    /// The None row's focus id; cultures use their index.
    private let noneRow = -1

    /// The checked row: None when nothing is stored, nil for a stored code the server doesn't list.
    private var currentRow: Int? {
        guard let stored = selection.wrappedValue, !stored.isEmpty else { return noneRow }

        return LanguageMenuRules.index(of: stored, in: cultures.map(\.starkfinLanguageMenuCulture), code: .threeLetter)
    }

    var body: some View {
        let currentRow = currentRow

        ScrollViewReader { proxy in
            Form {
                Section {
                    row(L10n.none, id: noneRow, isSelected: currentRow == noneRow) {
                        selection.wrappedValue = nil
                    }

                    ForEach(cultures.indices, id: \.self) { index in
                        row(cultures[index].starkfinLanguageName, id: index, isSelected: currentRow == index) {
                            selection.wrappedValue = cultures[index].threeLetterISOLanguageName
                        }
                    }
                }
            }
            .onAppear {
                // Start on the current choice, so Back or Select keeps it without a long scroll. The list
                // builds its rows lazily, so scroll first, then focus once the row is there.
                let target = currentRow ?? noneRow
                proxy.scrollTo(target, anchor: .center)
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(300))
                    focusedRow = target
                }
            }
        }
        .defaultFocus($focusedRow, currentRow ?? noneRow)
        .navigationTitle(title)
        .onDisappear(perform: onClose)
    }

    private func row(_ name: String, id: Int, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            router.dismiss()
        } label: {
            HStack {
                Text(name)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if isSelected {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                }
            }
        }
        .focused($focusedRow, equals: id)
        .id(id)
    }
}

extension CultureDto {

    /// The full list's name for it: the Apple TV's own name for the language (upstream's `displayTitle`), with
    /// Māori's macron kept. The short list uses `LanguageMenuRules`' fixed English names instead.
    var starkfinLanguageName: String {
        LanguageMenuRules.shownName(displayTitle)
    }

    var starkfinLanguageMenuCulture: LanguageMenuCulture {
        LanguageMenuCulture(
            name: starkfinLanguageName,
            twoLetter: twoLetterISOLanguageName,
            threeLetter: threeLetterISOLanguageName,
            threeLetterNames: threeLetterISOLanguageNames ?? []
        )
    }
}

extension NavigationRoute {

    static func starkfinLanguages(
        title: String,
        cultures: [CultureDto],
        selection: Binding<String?>,
        onClose: @escaping () -> Void
    ) -> NavigationRoute {
        NavigationRoute(id: "starkfinLanguages-\(title)") {
            StarkfinLanguageListView(title: title, cultures: cultures, selection: selection, onClose: onClose)
        }
    }
}
