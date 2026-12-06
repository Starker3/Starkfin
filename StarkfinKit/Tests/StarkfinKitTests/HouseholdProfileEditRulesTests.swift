//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

import StarkfinKit
import Testing

struct HouseholdProfileEditRulesTests {

    private let saved = HouseholdProfileFieldValues(name: "Kids", avatarID: "", rating: 10, libraries: .all)

    private func edits(
        savedFields: HouseholdProfileFieldValues? = nil,
        fields: HouseholdProfileFieldValues? = nil,
        savedType: ProfileType = .restricted,
        type: ProfileType = .restricted,
        savedPinToLeave: Bool = false,
        pinToLeave: Bool = false
    ) -> HouseholdProfileEdits {
        HouseholdProfileEditRules.edits(
            savedFields: savedFields ?? saved,
            fields: fields ?? saved,
            savedType: savedType,
            type: type,
            savedPinToLeave: savedPinToLeave,
            pinToLeave: pinToLeave
        )
    }

    @Test
    func `nothing changed shows no Save changes button`() {
        #expect(!edits().hasChanges)
        #expect(edits() == HouseholdProfileEdits(sendsFields: false, newType: nil, newPinToLeave: nil))
    }

    @Test
    func `a typed name is a change before Return is pressed (NER-1010)`() {
        var fields = saved
        fields.name = "Kids room"

        let result = edits(fields: fields)

        #expect(result.hasChanges)
        #expect(result.sendsFields)
    }

    @Test
    func `a name that only differs by spaces is no change`() {
        var fields = saved
        fields.name = "  Kids "

        #expect(!edits(fields: fields).hasChanges)
    }

    @Test
    func `an empty name is no change: the saved name stays`() {
        var fields = saved
        fields.name = "   "

        #expect(!edits(fields: fields).hasChanges)
    }

    @Test
    func `the avatar, age limit and libraries are each a change sent to the server`() {
        var avatar = saved
        avatar.avatarID = "star"
        var rating = saved
        rating.rating = 13
        var libraries = saved
        libraries.libraries = .only(["lib1"])

        for fields in [avatar, rating, libraries] {
            #expect(edits(fields: fields).sendsFields)
        }
    }

    @Test
    func `changing a setting back to what's saved hides the button again`() {
        var fields = saved
        fields.avatarID = "star"
        fields.avatarID = ""

        #expect(!edits(fields: fields).hasChanges)
    }

    @Test
    func `without the server's fields nothing is sent, but this device's settings still save`() {
        var fields = saved
        fields.name = "Other"

        let result = HouseholdProfileEditRules.edits(
            savedFields: nil,
            fields: fields,
            savedType: .restricted,
            type: .full,
            savedPinToLeave: false,
            pinToLeave: false
        )

        #expect(!result.sendsFields)
        #expect(result.newType == .full)
        #expect(result.hasChanges)
    }

    @Test
    func `the profile type is a change`() {
        let result = edits(type: .full)

        #expect(result.newType == .full)
        #expect(!result.sendsFields)
        #expect(result.hasChanges)
    }

    @Test
    func `PIN to leave is a change while the profile stays Restricted`() {
        #expect(edits(pinToLeave: true).newPinToLeave == true)
        #expect(edits(savedPinToLeave: true, pinToLeave: false).newPinToLeave == false)
    }

    @Test
    func `PIN to leave isn't a change once the profile is made Full, as its row is hidden`() {
        let result = edits(type: .full, pinToLeave: true)

        #expect(result.newPinToLeave == nil)
        #expect(result.newType == .full)
    }

    @Test
    func `several changes save together`() {
        var fields = saved
        fields.name = "Kids room"

        let result = edits(fields: fields, pinToLeave: true)

        #expect(result == HouseholdProfileEdits(sendsFields: true, newType: nil, newPinToLeave: true))
    }

    @Test
    func `Back with unsaved changes asks first, Back with none just leaves (owner, 26 Nov)`() {
        var fields = saved
        fields.name = "Kids room"

        #expect(HouseholdProfileEditRules.asksBeforeLeaving(edits(fields: fields)))
        #expect(!HouseholdProfileEditRules.asksBeforeLeaving(edits()))
        #expect(HouseholdProfileEditRules.discardTitle == "Discard changes?")
        #expect(HouseholdProfileEditRules.discardButton == "Discard")
        #expect(HouseholdProfileEditRules.keepEditingButton == "Keep Editing")
    }
}
