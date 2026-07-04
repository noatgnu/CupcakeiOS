import CupcakeModels
import Foundation
import Testing

@testable import Cupcake

struct PortableInstrumentJobRecordsV1Tests {
    @Test func instrumentUsageAndMaintenanceLogRoundTrip() throws {
        let instrument = CachedInstrument(
            serverID: 50,
            instrumentName: "Orbitrap Mass Spec",
            instrumentDescription: "High-res MS",
            enabled: true,
            acceptsBookings: true,
            allowOverlappingBookings: false,
            maintenanceOverdue: false,
            metadataTableServerID: 77,
            ownerServerID: 4,
            isVaulted: false
        )
        let instRecord = try PortableInstrumentRecordV1(exporting: instrument)
        let decodedInst = try PortableInstrumentRecordV1.decode(line: JSONEncoder().encode(instRecord))
        #expect(decodedInst == instRecord)
        #expect(decodedInst.id == PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:instrument:50"))

        let usage = CachedInstrumentUsage(
            serverID: 51,
            instrumentServerID: 50,
            instrumentName: "Orbitrap Mass Spec",
            timeStarted: "2026-12-13T09:00:00Z",
            timeEnded: "2026-12-13T11:00:00Z",
            usageDescription: "Sample batch A",
            approved: true,
            maintenance: false
        )
        let usageRecord = try PortableInstrumentUsageRecordV1(exporting: usage, resolvedInstrumentID: instRecord.id)
        let decodedUsage = try PortableInstrumentUsageRecordV1.decode(line: JSONEncoder().encode(usageRecord))
        #expect(decodedUsage == usageRecord)
        #expect(decodedUsage.instrumentId == instRecord.id)

        let log = CachedMaintenanceLog(
            serverID: 52,
            instrumentServerID: 50,
            instrumentName: "Orbitrap Mass Spec",
            maintenanceDate: "2026-12-01",
            maintenanceType: "calibration",
            status: "completed",
            maintenanceDescription: "Mass calibration",
            maintenanceNotes: "Within 1 ppm",
            isTemplate: false
        )
        let logRecord = try PortableMaintenanceLogRecordV1(exporting: log, resolvedInstrumentID: instRecord.id)
        let decodedLog = try PortableMaintenanceLogRecordV1.decode(line: JSONEncoder().encode(logRecord))
        #expect(decodedLog == logRecord)
        #expect(decodedLog.instrumentId == instRecord.id)
    }

    @Test func instrumentJobAndAnnotationRoundTrip() throws {
        let projectID = UUID()
        let instID = try PortableInstrumentRecordV1.localID(forServerID: 50)
        let groupID = try PortableLabGroupRecordV1.localID(forServerID: 10)
        let job = CachedInstrumentJob(
            serverID: 60,
            jobName: "Phospho Run 1",
            jobType: "analysis",
            status: "submitted",
            projectClientID: projectID,
            instrumentServerID: 50,
            submittedAt: "2026-12-13T10:00:00Z",
            metadataTableServerID: 78,
            labGroupServerID: 10,
            staffServerIDs: [2, 3],
            staffUsernames: ["alice", "bob"],
            canEditStaffOnlyColumns: true,
            funder: "MRC",
            costCenter: "CC-100",
            ownerServerID: 1,
            ownerUsername: "lead"
        )
        let jobRecord = try PortableInstrumentJobRecordV1(
            exporting: job,
            resolvedProjectServerID: 7,
            resolvedInstrumentID: instID,
            resolvedLabGroupID: groupID
        )
        let decodedJob = try PortableInstrumentJobRecordV1.decode(line: JSONEncoder().encode(jobRecord))
        #expect(decodedJob == jobRecord)
        #expect(decodedJob.projectServerId == "7")
        #expect(decodedJob.staffServerIds == ["2", "3"])

        let usageID = UUID().uuidString.lowercased()
        let ann = CachedInstrumentJobAnnotation(
            serverID: 61,
            instrumentJobClientID: job.clientID,
            annotationText: "Loaded 12 vials",
            annotationType: "text",
            role: "staff",
            order: 1,
            instrumentUsageServerID: 51
        )
        let annRecord = try PortableInstrumentJobAnnotationRecordV1(exporting: ann, resolvedUsageID: usageID)
        let decodedAnn = try PortableInstrumentJobAnnotationRecordV1.decode(line: JSONEncoder().encode(annRecord))
        #expect(decodedAnn == annRecord)
        #expect(decodedAnn.instrumentUsageId == usageID)
    }
}
