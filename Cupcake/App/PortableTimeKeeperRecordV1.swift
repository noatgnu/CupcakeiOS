import CupcakeModels
import Foundation

nonisolated struct PortableTimeKeeperRecordV1: Codable, Equatable, Identifiable, PortableAuthoredRecordV1 {
    var createdByServerId: String?
    var createdByUsername: String?

    let id: String
    let sourceServerId: String?
    let sessionId: String
    let stepId: String?
    let started: Bool
    let startTimeIso: String?
    let currentDurationSeconds: Int32
    let originalDurationSeconds: Int32

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidDuration
    }

    init(exporting timer: CachedTimeKeeper) throws {
        guard let current = Int32(exactly: timer.currentDuration),
              let original = Int32(exactly: timer.originalDuration),
              current >= 0, original >= 0 else {
            throw ValidationError.invalidDuration
        }
        id = timer.clientID.uuidString.lowercased()
        sourceServerId = timer.serverID.map(String.init)
        sessionId = timer.sessionClientID.uuidString.lowercased()
        stepId = timer.stepClientID?.uuidString.lowercased()
        started = timer.started
        startTimeIso = timer.startTime
        currentDurationSeconds = current
        originalDurationSeconds = original
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        guard record.hasValidAuthor else { throw ValidationError.invalidIdentifier }
        return record
    }

    private func validate() throws {
        guard PortableRecordValuesV1.isLocalID(id),
              PortableRecordValuesV1.isLocalID(sessionId),
              stepId.map(PortableRecordValuesV1.isLocalID) != false,
              sourceServerId.map(PortableRecordValuesV1.isServerID) != false else {
            throw ValidationError.invalidIdentifier
        }
        guard currentDurationSeconds >= 0, originalDurationSeconds >= 0 else {
            throw ValidationError.invalidDuration
        }
    }
}
