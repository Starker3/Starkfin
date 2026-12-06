//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

@testable import StarkfinKit
import Testing

/// Sign out (owner TV test 16 Nov): who may sign out, who leaves with them, and what the confirmation says.
struct SignOutRulesTests {

    private func account(
        _ id: String,
        _ type: ProfileType?,
        name: String? = nil,
        householdProfiles: [String] = [],
        isNew: Bool = false,
        isHouseholdProfile: Bool = false
    ) -> SignOutAccount {
        SignOutAccount(
            summary: ProfileSummary(id: id, type: type, isNew: isNew),
            name: name ?? id.capitalized,
            householdProfileNames: householdProfiles,
            isHouseholdProfile: isHouseholdProfile
        )
    }

    private func summaries(_ accounts: [SignOutAccount]) -> [ProfileSummary] {
        accounts.map(\.summary)
    }

    // MARK: - Who may sign out

    @Test
    func `a Full profile may sign out, the last Full profile included`() {
        let two = summaries([account("dad", .full), account("mum", .full)])
        #expect(SignOutRules.canSignOut("dad", isHouseholdProfile: false, in: two))

        let last = summaries([account("dad", .full), account("kid", .restricted)])
        #expect(SignOutRules.canSignOut("dad", isHouseholdProfile: false, in: last))

        let only = summaries([account("dad", .full)])
        #expect(SignOutRules.canSignOut("dad", isHouseholdProfile: false, in: only))
    }

    @Test
    func `a Restricted profile may not sign out while a Full profile is on this TV`() {
        let profiles = summaries([account("dad", .full), account("kid", .restricted)])
        #expect(!SignOutRules.canSignOut("kid", isHouseholdProfile: false, in: profiles))
    }

    @Test
    func `while no profile is Full, every profile may sign out`() {
        let profiles = summaries([account("kid", .restricted), account("teen", .restricted), account("new", nil, isNew: true)])
        #expect(SignOutRules.canSignOut("kid", isHouseholdProfile: false, in: profiles))
        #expect(SignOutRules.canSignOut("new", isHouseholdProfile: false, in: profiles))

        let alone = summaries([account("kid", .restricted)])
        #expect(SignOutRules.canSignOut("kid", isHouseholdProfile: false, in: alone))
    }

    @Test
    func `a household profile never signs out: it's managed from its main`() {
        let profiles = summaries([account("family", .full)])
        #expect(!SignOutRules.canSignOut("kids", isHouseholdProfile: true, in: profiles))
        #expect(!SignOutRules.canSignOut("kids", isHouseholdProfile: true, in: []))
    }

    @Test
    func `a profile that isn't on this TV can't sign out`() {
        let profiles = summaries([account("dad", .full)])
        #expect(!SignOutRules.canSignOut("ghost", isHouseholdProfile: false, in: profiles))
    }

    // MARK: - Who leaves with them

    @Test
    func `the last Full profile takes every other profile with it`() {
        let accounts = [account("kid", .restricted), account("dad", .full), account("teen", .restricted)]
        #expect(SignOutRules.alsoSigningOut("dad", in: accounts).map(\.summary.id) == ["kid", "teen"])
    }

    @Test
    func `a Full profile that isn't the last one leaves alone`() {
        let accounts = [account("dad", .full), account("mum", .full), account("kid", .restricted)]
        #expect(SignOutRules.alsoSigningOut("dad", in: accounts).isEmpty)
    }

    @Test
    func `the only profile, or a Restricted one while none is Full, leaves alone`() {
        #expect(SignOutRules.alsoSigningOut("dad", in: [account("dad", .full)]).isEmpty)

        let noFull = [account("kid", .restricted), account("teen", .restricted)]
        #expect(SignOutRules.alsoSigningOut("kid", in: noFull).isEmpty)
    }

    @Test
    func `household profiles are never listed as leaving: they go with their main, which names them`() {
        let accounts = [
            account("family", .full, householdProfiles: ["Kids"]),
            account("kids", .full, isHouseholdProfile: true),
            account("guest", .restricted),
        ]
        #expect(SignOutRules.alsoSigningOut("family", in: accounts).map(\.summary.id) == ["guest"])

        // A Full household profile doesn't make the main any less the last Full profile.
        let onlyHousehold = [account("family", .full), account("kids", .full, isHouseholdProfile: true)]
        #expect(SignOutRules.alsoSigningOut("family", in: onlyHousehold).isEmpty)
    }

    @Test
    func `the others are removed first and the signing-out profile last`() {
        let others = [account("kid", .restricted), account("teen", .restricted)]
        #expect(SignOutRules.removalOrder("dad", alsoSigningOut: others) == ["kid", "teen", "dad"])
        #expect(SignOutRules.removalOrder("dad", alsoSigningOut: []) == ["dad"])
    }

    @Test
    func `a failed removal says so`() {
        #expect(SignOutRules.partialFailureMessage == "Couldn't sign out everyone. Try again.")
    }

    // MARK: - The PIN gate (fix round 1, I1)

    @Test
    func `signing out alone uses the sign-out gate`() {
        #expect(SignOutRules.gate(alsoSigningOut: []) == .signOut)
    }

    @Test
    func `taking other profiles along asks the PIN deleting them would, without setting one first`() {
        #expect(SignOutRules.gate(alsoSigningOut: [account("kid", .restricted)]) == .signOutTakingOthers)
    }

    @Test
    func `the names listed are each account's shown name, followed by its household profiles`() {
        let others = [
            account("mum", .restricted, name: "Mum"),
            account("grandparents", .restricted, name: "Grandparents", householdProfiles: ["Kids", "Teen"]),
        ]
        #expect(SignOutRules.listedNames(others) == ["Mum", "Grandparents", "Kids", "Teen"])
    }

    // MARK: - The confirmation

    @Test
    func `the confirmation's title and buttons`() {
        #expect(SignOutRules.title == "Sign out")
        #expect(SignOutRules.signOutButton == "Sign out")
        #expect(SignOutRules.cancelButton == "Cancel")
    }

    @Test
    func `signing out alone asks a plain question`() {
        #expect(SignOutRules.message(name: "Dad", householdProfileNames: [], alsoSigningOut: [])
            == "Sign out of Dad on this Apple TV?")
    }

    @Test
    func `the last Full profile names everyone who leaves with it`() {
        let one = [account("kid", .restricted, name: "Kid")]
        #expect(SignOutRules.message(name: "Dad", householdProfileNames: [], alsoSigningOut: one)
            == "Dad is the last Full profile on this Apple TV. Signing out also signs out Kid.")

        let three = [account("a", .restricted, name: "A"), account("b", .restricted, name: "B"), account("c", .restricted, name: "C")]
        #expect(SignOutRules.message(name: "Dad", householdProfileNames: [], alsoSigningOut: three)
            == "Dad is the last Full profile on this Apple TV. Signing out also signs out A, B and C.")
    }

    @Test
    func `a household main keeps its removal wording`() {
        #expect(SignOutRules.message(name: "Family", householdProfileNames: ["Kids"], alsoSigningOut: [])
            == "Remove Family from this Apple TV? Its household profile Kids goes too. Nothing is deleted on the server.")
    }

    @Test
    func `a household main that is the last Full profile adds the last-Full sentence, without its own profiles twice`() {
        let others = [account("guest", .restricted, name: "Guest")]
        #expect(SignOutRules.message(name: "Family", householdProfileNames: ["Kids", "Teen"], alsoSigningOut: others)
            == "Remove Family from this Apple TV? Its household profiles Kids and Teen go too. Nothing is deleted on the server. "
            + "Family is the last Full profile on this Apple TV. Signing out also signs out Guest.")
    }

    @Test
    func `another main's household profiles are named with it`() {
        let others = [account("grandparents", .restricted, name: "Grandparents", householdProfiles: ["Cousins"])]
        #expect(SignOutRules.message(name: "Dad", householdProfileNames: [], alsoSigningOut: others)
            == "Dad is the last Full profile on this Apple TV. Signing out also signs out Grandparents and Cousins.")
    }

    // MARK: - The profile lock

    @Test
    func `a locked profile gives the unlock PIN before signing out, as before leaving`() {
        #expect(SignOutRules.asksUnlockFirst("kid", lockedProfileID: "kid"))
        #expect(!SignOutRules.asksUnlockFirst("kid", lockedProfileID: nil))
        #expect(!SignOutRules.asksUnlockFirst("kid", lockedProfileID: "teen"))
        // Household profile ids from Homestead may be written differently (household ruling P20).
        #expect(SignOutRules.asksUnlockFirst("abcd-ef", lockedProfileID: "ABCDEF"))
    }
}
