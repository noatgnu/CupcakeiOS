import CupcakeModels
import Foundation
import SwiftData

@MainActor
enum TutorialCompletionEvaluator {
    private static let reagentTokenRegex = try! NSRegularExpression(
        pattern: #"%[0-9a-zA-Z-]+\.(name|quantity|scaled_quantity|unit)%"#,
        options: .caseInsensitive
    )

    private enum FieldLookupResult: Equatable {
        case missing
        case scalar(TutorialFieldValue)
        case array([String])
    }

    static func isComplete(
        _ completion: TutorialCompletion,
        visibleScreens: Set<String>,
        baselineCount: Int?,
        in modelContainer: ModelContainer,
        checklistContextKey: String = PendingAnnotationFileStorage.contextKey(forStoreFileName: TutorialNotebook.storeFileName)
    ) -> Bool {
        switch completion {
        case .screenVisible(let screen):
            return visibleScreens.contains(screen)
        case .recordExists(let entity, let whereConditions):
            return countMatching(
                entity: entity,
                whereConditions: whereConditions,
                in: modelContainer,
                checklistContextKey: checklistContextKey
            ) >= 1
        case .recordCount(let entity, let whereConditions, let delta):
            let current = countMatching(
                entity: entity,
                whereConditions: whereConditions,
                in: modelContainer,
                checklistContextKey: checklistContextKey
            )
            let baseline = baselineCount ?? current
            return (current - baseline) >= delta
        case .fieldEquals(let entity, let id, let field, let value):
            return fieldEquals(
                entity: entity,
                id: id,
                field: field,
                value: value,
                in: modelContainer,
                checklistContextKey: checklistContextKey
            )
        case .manual:
            return false
        }
    }

    static func countMatching(
        entity: String,
        whereConditions: [String: TutorialPredicate],
        in modelContainer: ModelContainer,
        checklistContextKey: String = PendingAnnotationFileStorage.contextKey(forStoreFileName: TutorialNotebook.storeFileName)
    ) -> Int {
        let records = fetchRecordSnapshots(entity: entity, in: modelContainer, checklistContextKey: checklistContextKey)
        return records.filter { matchesAll($0, conditions: whereConditions) }.count
    }

    private static func fieldEquals(
        entity: String,
        id: String,
        field: String,
        value: TutorialFieldValue,
        in modelContainer: ModelContainer,
        checklistContextKey: String
    ) -> Bool {
        let normalizedTargetID = id.lowercased()
        let records = fetchRecordSnapshots(entity: entity, in: modelContainer, checklistContextKey: checklistContextKey)
        guard let target = records.first(where: { $0["id"] == .scalar(.string(normalizedTargetID)) }) else {
            return false
        }
        return matches(target[field] ?? .missing, predicate: .equals(value))
    }

    private static func matchesAll(
        _ snapshot: [String: FieldLookupResult],
        conditions: [String: TutorialPredicate]
    ) -> Bool {
        for (field, predicate) in conditions {
            if !matches(snapshot[field] ?? .missing, predicate: predicate) {
                return false
            }
        }
        return true
    }

    private static func matches(_ actual: FieldLookupResult, predicate: TutorialPredicate) -> Bool {
        switch predicate {
        case .notNull(let expectedNonNull):
            switch actual {
            case .missing:
                return !expectedNonNull
            case .scalar, .array:
                return expectedNonNull
            }
        case .contains(let needle):
            guard case .array(let items) = actual else { return false }
            let lowered = needle.lowercased()
            return items.contains { $0.lowercased() == lowered }
        case .equals(let expected):
            guard case .scalar(let actualValue) = actual else { return false }
            switch (actualValue, expected) {
            case (.string(let a), .string(let b)):
                return a.lowercased() == b.lowercased()
            case (.bool(let a), .bool(let b)):
                return a == b
            case (.number(let a), .number(let b)):
                return abs(a - b) < 1e-9
            default:
                return false
            }
        }
    }

    private static func fetchRecordSnapshots(
        entity: String,
        in modelContainer: ModelContainer,
        checklistContextKey: String
    ) -> [[String: FieldLookupResult]] {
        let context = ModelContext(modelContainer)
        switch entity {
        case "sessions":
            let rows = (try? context.fetch(FetchDescriptor<CachedSession>())) ?? []
            return rows.map { row in
                var map: [String: FieldLookupResult] = [
                    "id": .scalar(.string(row.clientID.uuidString.lowercased())),
                    "enabled": .scalar(.bool(row.enabled)),
                    "status": .scalar(.string(row.status)),
                    "protocolIds": .array(row.protocolClientIDs.map { $0.uuidString.lowercased() }),
                ]
                if let name = row.name { map["name"] = .scalar(.string(name)) }
                if let isRunning = row.isRunning { map["isRunning"] = .scalar(.bool(isRunning)) }
                return map
            }
        case "annotations":
            let stepRows = (try? context.fetch(FetchDescriptor<CachedStepAnnotation>())) ?? []
            let sessionRows = (try? context.fetch(FetchDescriptor<CachedSessionAnnotation>())) ?? []
            let mappedStep: [[String: FieldLookupResult]] = stepRows.map { row in
                [
                    "id": .scalar(.string(row.clientID.uuidString.lowercased())),
                    "sessionId": .scalar(.string(row.sessionClientID.uuidString.lowercased())),
                    "stepId": .scalar(.string(row.stepClientID.uuidString.lowercased())),
                    "annotationType": .scalar(.string(row.annotationType)),
                    "text": .scalar(.string(row.annotationText)),
                    "scratched": .scalar(.bool(row.scratched)),
                    "isVariation": .scalar(.bool(row.annotationText.hasPrefix("Variation:"))),
                ]
            }
            let mappedSession: [[String: FieldLookupResult]] = sessionRows.map { row in
                [
                    "id": .scalar(.string(row.clientID.uuidString.lowercased())),
                    "sessionId": .scalar(.string(row.sessionClientID.uuidString.lowercased())),
                    "annotationType": .scalar(.string(row.annotationType)),
                    "text": .scalar(.string(row.annotationText)),
                    "scratched": .scalar(.bool(row.scratched)),
                    "isVariation": .scalar(.bool(row.annotationText.hasPrefix("Variation:"))),
                ]
            }
            return mappedStep + mappedSession
        case "session_annotations":
            let sessionRows = (try? context.fetch(FetchDescriptor<CachedSessionAnnotation>())) ?? []
            return sessionRows.map { row in
                [
                    "id": .scalar(.string(row.clientID.uuidString.lowercased())),
                    "sessionId": .scalar(.string(row.sessionClientID.uuidString.lowercased())),
                    "annotationType": .scalar(.string(row.annotationType)),
                    "text": .scalar(.string(row.annotationText)),
                    "scratched": .scalar(.bool(row.scratched)),
                ]
            }
        case "time_keepers":
            let rows = (try? context.fetch(FetchDescriptor<CachedTimeKeeper>())) ?? []
            return rows.map { row in
                var map: [String: FieldLookupResult] = [
                    "id": .scalar(.string(row.clientID.uuidString.lowercased())),
                    "sessionId": .scalar(.string(row.sessionClientID.uuidString.lowercased())),
                    "started": .scalar(.bool(row.started)),
                    "currentDurationSeconds": .scalar(.number(Double(row.currentDuration))),
                    "originalDurationSeconds": .scalar(.number(Double(row.originalDuration))),
                ]
                if let stepID = row.stepClientID {
                    map["stepId"] = .scalar(.string(stepID.uuidString.lowercased()))
                }
                return map
            }
        case "reagent_actions":
            let rows = (try? context.fetch(FetchDescriptor<CachedReagentAction>())) ?? []
            return rows.map { row in
                var map: [String: FieldLookupResult] = [
                    "id": .scalar(.string(row.clientID.uuidString.lowercased())),
                    "storedReagentId": .scalar(.string(row.storedReagentClientID.uuidString.lowercased())),
                    "actionType": .scalar(.string(row.actionType)),
                    "quantity": .scalar(.number(row.quantity)),
                ]
                if let notes = row.notes { map["notes"] = .scalar(.string(notes)) }
                return map
            }
        case "stored_reagents":
            let rows = (try? context.fetch(FetchDescriptor<CachedStoredReagent>())) ?? []
            return rows.map { row in
                var map: [String: FieldLookupResult] = [
                    "id": .scalar(.string(row.clientID.uuidString.lowercased())),
                    "quantity": .scalar(.number(row.quantity)),
                    "currentQuantity": .scalar(.number(row.currentQuantity)),
                ]
                if let reagentID = row.reagentClientID {
                    map["reagentId"] = .scalar(.string(reagentID.uuidString.lowercased()))
                }
                if let name = row.reagentName { map["reagentName"] = .scalar(.string(name)) }
                if let unit = row.reagentUnit { map["reagentUnit"] = .scalar(.string(unit)) }
                if let barcode = row.barcode, !barcode.isEmpty { map["barcode"] = .scalar(.string(barcode)) }
                if let locID = row.storageObjectServerID {
                    map["storageLocationServerId"] = .scalar(.string(String(locID)))
                }
                return map
            }
        case "projects":
            let rows = (try? context.fetch(FetchDescriptor<CachedProject>())) ?? []
            return rows.map { row in
                var map: [String: FieldLookupResult] = [
                    "id": .scalar(.string(row.clientID.uuidString.lowercased())),
                    "name": .scalar(.string(row.projectName)),
                ]
                if let desc = row.projectDescription { map["description"] = .scalar(.string(desc)) }
                return map
            }
        case "instrument_jobs":
            let rows = (try? context.fetch(FetchDescriptor<CachedInstrumentJob>())) ?? []
            return rows.map { row in
                var map: [String: FieldLookupResult] = [
                    "id": .scalar(.string(row.clientID.uuidString.lowercased())),
                    "jobType": .scalar(.string(row.jobType)),
                    "status": .scalar(.string(row.status)),
                ]
                if let name = row.jobName { map["jobName"] = .scalar(.string(name)) }
                if let projectID = row.projectClientID {
                    map["projectId"] = .scalar(.string(projectID.uuidString.lowercased()))
                }
                return map
            }
        case "protocols":
            let rows = (try? context.fetch(FetchDescriptor<CachedProtocol>())) ?? []
            return rows.map { row in
                [
                    "id": .scalar(.string(row.clientID.uuidString.lowercased())),
                    "title": .scalar(.string(row.protocolTitle)),
                    "isLocallyAuthored": .scalar(.bool(row.isLocallyAuthored)),
                ]
            }
        case "sections":
            let rows = (try? context.fetch(FetchDescriptor<CachedProtocolSection>())) ?? []
            return rows.map { row in
                var map: [String: FieldLookupResult] = [
                    "id": .scalar(.string(row.clientID.uuidString.lowercased())),
                ]
                if let protoID = row.protocolModel?.clientID {
                    map["protocolId"] = .scalar(.string(protoID.uuidString.lowercased()))
                }
                if let desc = row.sectionDescription {
                    map["description"] = .scalar(.string(desc))
                }
                return map
            }
        case "step_reagents":
            let rows = (try? context.fetch(FetchDescriptor<CachedStepReagent>())) ?? []
            return rows.map { row in
                [
                    "id": .scalar(.string(row.clientID.uuidString.lowercased())),
                    "stepId": .scalar(.string(row.stepClientID.uuidString.lowercased())),
                    "quantity": .scalar(.number(row.quantity)),
                    "scalable": .scalar(.bool(row.scalable)),
                    "scalableFactor": .scalar(.number(row.scalableFactor)),
                ]
            }
        case "steps":
            let rows = (try? context.fetch(FetchDescriptor<CachedProtocolStep>())) ?? []
            return rows.map { row in
                let desc = row.stepDescription
                let hasToken = reagentTokenRegex.firstMatch(
                    in: desc,
                    range: NSRange(location: 0, length: (desc as NSString).length)
                ) != nil
                var map: [String: FieldLookupResult] = [
                    "id": .scalar(.string(row.clientID.uuidString.lowercased())),
                    "hasReagentToken": .scalar(.bool(hasToken)),
                ]
                if let sectionID = row.section?.clientID {
                    map["sectionId"] = .scalar(.string(sectionID.uuidString.lowercased()))
                }
                if let duration = row.stepDuration, duration > 0 {
                    map["durationSeconds"] = .scalar(.number(Double(duration)))
                }
                return map
            }
        case "metadata_columns":
            let rows = (try? context.fetch(FetchDescriptor<CachedMetadataColumn>())) ?? []
            return rows.map { row in
                var map: [String: FieldLookupResult] = [
                    "name": .scalar(.string(row.name)),
                ]
                if let value = row.value, !value.isEmpty {
                    map["value"] = .scalar(.string(value))
                }
                return map
            }
        case "bench_checklist":
            return BenchChecklistStore.shared.sessions(for: checklistContextKey).map { sessionID, progress in
                [
                    "id": .scalar(.string(sessionID.lowercased())),
                    "sessionId": .scalar(.string(sessionID.lowercased())),
                    "hasCheckedItems": .scalar(.bool(!progress.isEmpty)),
                    "completedStepCount": .scalar(.number(Double(progress.completedStepIDs.count))),
                    "completedReagentCount": .scalar(.number(Double(progress.completedReagentIDs.count))),
                ]
            }
        default:
            return []
        }
    }
}
