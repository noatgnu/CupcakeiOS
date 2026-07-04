import CupcakeModels
import Foundation
import Testing

@testable import Cupcake

struct PortableProjectLabGroupTimeKeeperV1Tests {
    @Test func projectRoundTripsAndRejectsInvalidServerID() throws {
        let created = Date(timeIntervalSince1970: 1_733_678_400)
        let updated = Date(timeIntervalSince1970: 1_733_678_900)
        let project = CachedProject(
            serverID: 42,
            projectName: "Proteomics Study",
            projectDescription: "Benchmark cohort",
            createdAt: created,
            updatedAt: updated
        )
        let record = try PortableProjectRecordV1(exporting: project)
        let line = try JSONEncoder().encode(record)
        let decoded = try PortableProjectRecordV1.decode(line: line)
        #expect(decoded == record)
        #expect(decoded.sourceServerId == "42")
        #expect(decoded.createdAtUnixMs == 1_733_678_400_000)

        let badProject = CachedProject(serverID: 0, projectName: "Bad")
        #expect(throws: PortableProjectRecordV1.ValidationError.invalidIdentifier) {
            _ = try PortableProjectRecordV1(exporting: badProject)
        }
    }

    @Test func labGroupGeneratesDeterministicUUIDv3AndResolvesParent() throws {
        let parentID = try PortableLabGroupRecordV1.localID(forServerID: 10)
        #expect(PortableRecordValuesV1.isLocalID(parentID))
        #expect(parentID == PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:lab-group:10"))

        let child = CachedLabGroup(
            serverID: 11,
            name: "Mass Spec Core",
            groupDescription: "Core facility",
            parentGroupServerID: 10,
            fullPathNames: ["Proteomics", "Mass Spec Core"],
            creatorServerID: 7,
            creatorName: "Lead Scientist",
            allowProcessJobs: true,
            memberCount: 6,
            subGroupsCount: 0,
            isMember: true
        )
        let record = try PortableLabGroupRecordV1(exporting: child, resolvedParentID: parentID)
        let decoded = try PortableLabGroupRecordV1.decode(line: JSONEncoder().encode(record))
        #expect(decoded == record)
        #expect(decoded.parentGroupId == parentID)
        #expect(decoded.parentGroupName == "Proteomics")
        #expect(decoded.sourceServerId == "11")
    }

    @Test func timeKeeperRoundTripsAndRejectsNegativeDuration() throws {
        let sessionID = UUID()
        let stepID = UUID()
        let timer = CachedTimeKeeper(
            serverID: 88,
            sessionClientID: sessionID,
            stepClientID: stepID,
            started: true,
            startTime: "2026-12-13T12:00:00Z",
            currentDuration: 240,
            originalDuration: 300
        )
        let record = try PortableTimeKeeperRecordV1(exporting: timer)
        let decoded = try PortableTimeKeeperRecordV1.decode(line: JSONEncoder().encode(record))
        #expect(decoded == record)
        #expect(decoded.sessionId == sessionID.uuidString.lowercased())
        #expect(decoded.stepId == stepID.uuidString.lowercased())

        let badTimer = CachedTimeKeeper(
            sessionClientID: sessionID,
            currentDuration: -1,
            originalDuration: 300
        )
        #expect(throws: PortableTimeKeeperRecordV1.ValidationError.invalidDuration) {
            _ = try PortableTimeKeeperRecordV1(exporting: badTimer)
        }
    }
}
