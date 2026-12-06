//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import CoreImage
import CoreImage.CIFilterBuiltins
import StarkfinKit
import SwiftUI

/// One block of the policy, as the page draws it.
private struct StarkfinPolicyBlock: Identifiable {

    enum Kind {
        case title
        case heading
        case paragraph
        case bullet
    }

    let id: Int
    let kind: Kind
    let text: String

    /// The bundled `PrivacyPolicy.md` (a copy of `docs/app-store/PRIVACY-POLICY.md` without its draft note), read
    /// line by line: `#` the title, `##` a heading, `-` a bullet, anything else a paragraph. `**` is dropped.
    static let all: [StarkfinPolicyBlock] = {
        guard let url = Bundle.main.url(forResource: "PrivacyPolicy", withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }

        var blocks: [StarkfinPolicyBlock] = []
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces).replacing("**", with: "")
            guard !trimmed.isEmpty else { continue }

            let kind: Kind
            var body = trimmed
            if trimmed.hasPrefix("## ") {
                kind = .heading
                body = String(trimmed.dropFirst(3))
            } else if trimmed.hasPrefix("# ") {
                kind = .title
                body = String(trimmed.dropFirst(2))
            } else if trimmed.hasPrefix("- ") {
                kind = .bullet
                body = "• " + trimmed.dropFirst(2)
            } else {
                kind = .paragraph
            }
            blocks.append(StarkfinPolicyBlock(id: blocks.count, kind: kind, text: body))
        }
        return blocks
    }()
}

/// Settings > Privacy policy. The Apple TV has no browser, so the policy's text is bundled (it works offline) and a
/// QR code opens the web page on a phone (NER-1077). Each block can take focus, so the remote scrolls the text.
struct StarkfinPrivacyPolicyView: View {

    private let blocks = StarkfinPolicyBlock.all

    var body: some View {
        HStack(alignment: .top, spacing: 60) {
            VStack(spacing: 24) {
                if let qr = Self.qrCode(for: StarkfinPrivacyPolicy.urlString) {
                    Image(decorative: qr, scale: 1)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 360, height: 360)
                        .padding(20)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityLabel("QR code for the privacy policy web page")
                }

                Text("Scan to read this on your phone")
                    .font(.callout)
                    .foregroundStyle(StarkfinTheme.dimText)

                Text(verbatim: StarkfinPrivacyPolicy.urlString)
                    .font(.caption)
                    .foregroundStyle(StarkfinTheme.dimText)
            }
            .frame(width: 440)

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ForEach(blocks) { block in
                        Text(block.text)
                            .font(Self.font(for: block.kind))
                            .fontWeight(block.kind == .paragraph || block.kind == .bullet ? .regular : .semibold)
                            .foregroundStyle(StarkfinTheme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .starkfinFocusRow()
                            .focusable()
                    }
                }
                .padding(.vertical, 40)
                // Room for the focused block's lift, which the clip below would otherwise cut.
                .padding(.horizontal, 24)
            }
            // tvOS scroll views don't clip, so text scrolled up would draw over the page title.
            .clipped()
        }
        .padding(.horizontal, 80)
        .navigationTitle("Privacy policy")
    }

    private static func font(for kind: StarkfinPolicyBlock.Kind) -> Font {
        switch kind {
        case .title: .title3
        case .heading: .headline
        case .paragraph, .bullet: .callout
        }
    }

    /// The QR code for `string`, sharp at any size (nearest-neighbour scaled up from CoreImage's one-pixel modules).
    private static func qrCode(for string: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"

        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)) else { return nil }

        return CIContext().createCGImage(output, from: output.extent)
    }
}

extension NavigationRoute {

    static var starkfinPrivacyPolicy: NavigationRoute {
        NavigationRoute(id: "starkfinPrivacyPolicy") {
            StarkfinPrivacyPolicyView()
        }
    }
}
