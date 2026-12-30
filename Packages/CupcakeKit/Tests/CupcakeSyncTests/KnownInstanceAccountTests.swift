import Foundation
import Testing

import CupcakeModels

@Suite("KnownInstance account matching")
struct KnownInstanceAccountTests {
    private let server = "https://lab.example.org/api/v1/"

    @Test func matchesTheEntryOwnedByTheSameUser() {
        let jane = KnownInstance(label: "Lab", baseURLString: server, lastUsername: "jane", userID: 7)
        let john = KnownInstance(label: "Lab", baseURLString: server, lastUsername: "john", userID: 8)

        let match = KnownInstance.account(in: [jane, john], baseURLString: server, userID: 8, usernames: ["john"])

        #expect(match?.id == john.id)
    }

    @Test func aDifferentUserOnTheSameServerGetsNoMatch() {
        let jane = KnownInstance(label: "Lab", baseURLString: server, lastUsername: "jane", userID: 7)

        let match = KnownInstance.account(in: [jane], baseURLString: server, userID: 8, usernames: ["john"])

        #expect(match == nil)
    }

    @Test func aLegacyEntryIsClaimedOnlyByItsLastUsername() {
        let legacy = KnownInstance(label: "Lab", baseURLString: server, lastUsername: "Jane")

        #expect(KnownInstance.account(in: [legacy], baseURLString: server, userID: 7, usernames: ["jane"])?.id == legacy.id)
        #expect(KnownInstance.account(in: [legacy], baseURLString: server, userID: 8, usernames: ["john"]) == nil)
    }

    @Test func anOwnedEntryIsNeverClaimedByUsernameAlone() {
        let jane = KnownInstance(label: "Lab", baseURLString: server, lastUsername: "jane", userID: 7)

        #expect(!jane.belongs(toUserID: 9, usernames: ["jane"]))
    }

    @Test func entriesOnOtherServersAreIgnored() {
        let other = KnownInstance(label: "Other", baseURLString: "https://other.example.org/api/v1/", lastUsername: "jane", userID: 7)

        #expect(KnownInstance.account(in: [other], baseURLString: server, userID: 7, usernames: ["jane"]) == nil)
    }

    @Test func instancesSavedBeforeUserIDsStillDecode() throws {
        let json = #"[{"id":"11111111-1111-4111-8111-111111111111","label":"Lab","baseURLString":"https://lab.example.org/api/v1/","lastUsername":"jane"}]"#

        let decoded = try JSONDecoder().decode([KnownInstance].self, from: Data(json.utf8))

        #expect(decoded.first?.userID == nil)
        #expect(decoded.first?.lastUsername == "jane")
    }
}
