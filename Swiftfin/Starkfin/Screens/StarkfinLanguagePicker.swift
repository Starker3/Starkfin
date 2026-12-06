//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Mirrors Swiftfin tvOS/Starkfin/Settings/StarkfinLanguagePicker.swift at 0ddb08d0. Keep in step: Scripts/Starkfin/check-ios-copies.sh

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

        Menu {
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
                router.route(to: .starkfinLanguages(title: title, cultures: cultures, selection: selection) {})
            }
        } label: {
            LabeledContent(title, value: menu.selectedRow.map { menu.rows[$0].name } ?? L10n.none)
        }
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

    let title: String
    let cultures: [CultureDto]
    let selection: Binding<String?>
    /// When the page closes, by a pick or by Back.
    let onClose: () -> Void

    /// The None row's id; cultures use their index.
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
                // Start on the current choice, so Back keeps it without a long scroll.
                let target = currentRow ?? noneRow
                proxy.scrollTo(target, anchor: .center)
            }
        }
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
        .id(id)
    }
}

extension CultureDto {

    /// The full list's name for it: the system's own name for the language (upstream's `displayTitle`), with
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
