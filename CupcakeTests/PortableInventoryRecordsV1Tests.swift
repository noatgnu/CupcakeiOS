import CupcakeModels
import Foundation
import Testing

@testable import Cupcake

struct PortableInventoryRecordsV1Tests {
    @Test func storageObjectResolvesParentAndValidatesAccessGroups() throws {
        let parentID = try PortableStorageObjectRecordV1.localID(forServerID: 100)
        #expect(parentID == PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:storage-object:100"))

        let shelf = CachedStorageObject(
            serverID: 101,
            objectType: "shelf",
            objectName: "Shelf 2",
            objectDescription: "Top rack",
            storedAtServerID: 100,
            accessLabGroups: [10, 11],
            pngBase64: "data:image/png;base64,iVBORw0KGgo="
        )
        let record = try PortableStorageObjectRecordV1(exporting: shelf, resolvedParentID: parentID)
        let decoded = try PortableStorageObjectRecordV1.decode(line: JSONEncoder().encode(record))
        #expect(decoded == record)
        #expect(decoded.parentStorageObjectId == parentID)
        #expect(decoded.accessLabGroupServerIds == ["10", "11"])

        let badShelf = CachedStorageObject(serverID: 102, objectType: "shelf", objectName: "Bad", accessLabGroups: [0])
        #expect(throws: PortableStorageObjectRecordV1.ValidationError.invalidIdentifier) {
            _ = try PortableStorageObjectRecordV1(exporting: badShelf)
        }
    }

    @Test func storedReagentAndActionRoundTripAndRejectNonFiniteQuantities() throws {
        let storageID = try PortableStorageObjectRecordV1.localID(forServerID: 101)
        let reagentDef = CachedReagent(serverID: 20, name: "RIPA Buffer", unit: "mL")
        let stored = CachedStoredReagent(
            serverID: 200,
            reagentServerID: 20,
            reagentClientID: reagentDef.clientID,
            reagentName: "RIPA Buffer",
            reagentUnit: "mL",
            storageObjectServerID: 101,
            storageObjectName: "Shelf 2",
            quantity: 500.0,
            currentQuantity: 450.0,
            barcode: "RIPA-001",
            expirationDate: "2027-06-30",
            lowStockThreshold: 50.0,
            molecularWeight: 120.5,
            notes: "Keep cold",
            shareable: true,
            accessAll: false,
            accessUsers: [3],
            accessLabGroups: [10],
            notifyOnLowStock: true,
            metadataTableServerID: 55
        )
        let storedRecord = try PortableStoredReagentRecordV1(exporting: stored, resolvedStorageObjectID: storageID)
        let decodedStored = try PortableStoredReagentRecordV1.decode(line: JSONEncoder().encode(storedRecord))
        #expect(decodedStored == storedRecord)
        #expect(decodedStored.storageObjectId == storageID)
        #expect(decodedStored.reagentId == reagentDef.clientID.uuidString.lowercased())

        let action = CachedReagentAction(
            serverID: 300,
            storedReagentClientID: stored.clientID,
            actionType: "reserve",
            quantity: 50.0,
            notes: "Step 1 lysis",
            sessionServerID: 1,
            stepServerID: 2,
            stepReagentServerID: 3
        )
        let actionRecord = try PortableReagentActionRecordV1(exporting: action)
        let decodedAction = try PortableReagentActionRecordV1.decode(line: JSONEncoder().encode(actionRecord))
        #expect(decodedAction == actionRecord)
        #expect(decodedAction.actionType == "reserve")

        let nanStored = CachedStoredReagent(quantity: .nan, currentQuantity: 0)
        #expect(throws: PortableStoredReagentRecordV1.ValidationError.invalidQuantity) {
            _ = try PortableStoredReagentRecordV1(exporting: nanStored)
        }
    }

    @Test func storedReagentAnnotationAndSubscriptionUseDeterministicUUIDv3() throws {
        let storedID = UUID().uuidString.lowercased()
        let annotation = CachedStoredReagentAnnotation(
            serverID: 400,
            storedReagentServerID: 200,
            folderServerID: 9,
            folderName: "MSDS",
            annotationText: "Safety sheet attached",
            annotationType: "text",
            scratched: false
        )
        let annotationRecord = try PortableStoredReagentAnnotationRecordV1(exporting: annotation, resolvedStoredReagentID: storedID)
        let decodedAnnotation = try PortableStoredReagentAnnotationRecordV1.decode(line: JSONEncoder().encode(annotationRecord))
        #expect(decodedAnnotation == annotationRecord)
        #expect(decodedAnnotation.storedReagentId == storedID)

        let subscription = CachedReagentSubscription(
            storedReagentServerID: 200,
            serverID: 500,
            notifyOnLowStock: true,
            notifyOnExpiry: true
        )
        let subRecord = try PortableReagentSubscriptionRecordV1(exporting: subscription, resolvedStoredReagentID: storedID)
        let decodedSub = try PortableReagentSubscriptionRecordV1.decode(line: JSONEncoder().encode(subRecord))
        #expect(decodedSub == subRecord)
        #expect(decodedSub.notifyOnExpiry == true)
    }
}
