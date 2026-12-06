//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

/// A household profile's fields that Homestead keeps: each update sends all four (plan D3).
public struct HouseholdProfileFieldValues: Equatable, Sendable {

    public var name: String
    /// A `BuiltInAvatar.id`, empty for the letter. Homestead gets its colour (and a cartoon as its picture, NER-1080);
    /// the choice is stored on the device.
    public var avatarID: String
    public var rating: Int?
    public var libraries: LibraryChoice

    public init(name: String, avatarID: String, rating: Int?, libraries: LibraryChoice) {
        self.name = name
        self.avatarID = avatarID
        self.rating = rating
        self.libraries = libraries
    }
}

/// What "Save changes" on a household profile's page saves (NER-1010).
public struct HouseholdProfileEdits: Equatable, Sendable {

    /// The name, avatar, age limit or libraries changed: one update to Homestead, with the main account's PIN.
    public var sendsFields: Bool
    /// The profile type to store on this device, when it changed.
    public var newType: ProfileType?
    /// PIN to leave on this device, when it changed.
    public var newPinToLeave: Bool?

    public init(sendsFields: Bool, newType: ProfileType?, newPinToLeave: Bool?) {
        self.sendsFields = sendsFields
        self.newType = newType
        self.newPinToLeave = newPinToLeave
    }

    /// The page shows its Save changes button.
    public var hasChanges: Bool {
        sendsFields || newType != nil || newPinToLeave != nil
    }
}

/// iOS's household profile page holds its changes until Save changes is pressed (owner, 26 Nov). It used to send each
/// change as it was made, but saved a typed name only on Return, so a name typed before Back was lost (NER-1010).
public enum HouseholdProfileEditRules {

    /// Back with unsaved changes asks first (owner, 26 Nov).
    public static let discardTitle = "Discard changes?"
    public static let discardButton = "Discard"
    public static let keepEditingButton = "Keep Editing"

    /// Back asks before leaving: there's something Save changes would save.
    public static func asksBeforeLeaving(_ edits: HouseholdProfileEdits) -> Bool {
        edits.hasChanges
    }

    /// - Parameters:
    ///   - savedFields: What Homestead last accepted; `nil` while the profile's age limit is unknown, when nothing
    ///     can be sent (plan D3).
    ///   - fields: The page's fields now.
    ///   - savedType, type: The profile type stored on this device, and the page's choice.
    ///   - savedPinToLeave, pinToLeave: PIN to leave on this device, and the page's choice. Only a Restricted profile
    ///     shows it, so it isn't a change once the page's choice is Full.
    public static func edits(
        savedFields: HouseholdProfileFieldValues?,
        fields: HouseholdProfileFieldValues,
        savedType: ProfileType,
        type: ProfileType,
        savedPinToLeave: Bool,
        pinToLeave: Bool
    ) -> HouseholdProfileEdits {
        HouseholdProfileEdits(
            sendsFields: savedFields.map { fieldsChanged(from: $0, to: fields) } ?? false,
            newType: type == savedType ? nil : type,
            newPinToLeave: type == .restricted && pinToLeave != savedPinToLeave ? pinToLeave : nil
        )
    }

    /// An empty name or one that only differs by spaces is no change: the saved name stays.
    private static func fieldsChanged(from saved: HouseholdProfileFieldValues, to fields: HouseholdProfileFieldValues) -> Bool {
        let nameChanged = HouseholdFormRules.trimmedName(fields.name).map { $0 != saved.name } ?? false

        return nameChanged
            || fields.avatarID != saved.avatarID
            || fields.rating != saved.rating
            || fields.libraries != saved.libraries
    }
}
