import Foundation

enum TutorialDecodeError: Error, LocalizedError, Equatable {
    case unknownCompletionKind(String)
    case invalidPredicate(String)
    case missingField(String)
    case missingTutorialFile(String)

    var errorDescription: String? {
        switch self {
        case .unknownCompletionKind(let kind):
            "Unknown tutorial completion kind: \(kind)"
        case .invalidPredicate(let reason):
            "Invalid tutorial predicate: \(reason)"
        case .missingField(let field):
            "Missing required tutorial field: \(field)"
        case .missingTutorialFile(let id):
            "Bundled tutorial file not found: \(id)"
        }
    }
}

enum TutorialFieldValue: Equatable {
    case string(String)
    case bool(Bool)
    case number(Double)
}

extension TutorialFieldValue: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let boolValue = try? container.decode(Bool.self) {
            self = .bool(boolValue)
            return
        }
        if let intValue = try? container.decode(Int.self) {
            self = .number(Double(intValue))
            return
        }
        if let doubleValue = try? container.decode(Double.self) {
            self = .number(doubleValue)
            return
        }
        if let stringValue = try? container.decode(String.self) {
            self = .string(stringValue)
            return
        }
        throw TutorialDecodeError.invalidPredicate("Unsupported field value type")
    }
}

enum TutorialPredicate: Equatable {
    case equals(TutorialFieldValue)
    case contains(String)
    case notNull(Bool)
}

extension TutorialPredicate: Decodable {
    private enum CodingKeys: String, CodingKey {
        case equals
        case contains
        case notNull
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawKeys = try decoder.container(keyedBy: DynamicKey.self).allKeys.map(\.stringValue)
        let allowed: Set<String> = ["equals", "contains", "notNull"]
        for key in rawKeys where !allowed.contains(key) {
            throw TutorialDecodeError.invalidPredicate("Unknown operator \(key)")
        }
        if container.contains(.equals) {
            self = .equals(try container.decode(TutorialFieldValue.self, forKey: .equals))
        } else if container.contains(.contains) {
            self = .contains(try container.decode(String.self, forKey: .contains))
        } else if container.contains(.notNull) {
            self = .notNull(try container.decode(Bool.self, forKey: .notNull))
        } else {
            throw TutorialDecodeError.invalidPredicate("Predicate has no operator")
        }
    }
}

private struct DynamicKey: CodingKey {
    var stringValue: String
    var intValue: Int?
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

enum TutorialCompletion: Equatable {
    case screenVisible(screen: String)
    case recordExists(entity: String, whereConditions: [String: TutorialPredicate])
    case recordCount(entity: String, whereConditions: [String: TutorialPredicate], delta: Int)
    case fieldEquals(entity: String, id: String, field: String, value: TutorialFieldValue)
    case manual
}

extension TutorialCompletion: Decodable {
    private enum CodingKeys: String, CodingKey {
        case kind
        case screen
        case entity
        case whereConditions = "where"
        case delta
        case id
        case field
        case value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(String.self, forKey: .kind)
        switch kind {
        case "screenVisible":
            guard let screen = try container.decodeIfPresent(String.self, forKey: .screen), !screen.isEmpty else {
                throw TutorialDecodeError.missingField("screen")
            }
            self = .screenVisible(screen: screen)
        case "recordExists":
            guard let entity = try container.decodeIfPresent(String.self, forKey: .entity), !entity.isEmpty else {
                throw TutorialDecodeError.missingField("entity")
            }
            let whereMap = try container.decodeIfPresent([String: TutorialPredicate].self, forKey: .whereConditions) ?? [:]
            self = .recordExists(entity: entity, whereConditions: whereMap)
        case "recordCount":
            guard let entity = try container.decodeIfPresent(String.self, forKey: .entity), !entity.isEmpty else {
                throw TutorialDecodeError.missingField("entity")
            }
            let whereMap = try container.decodeIfPresent([String: TutorialPredicate].self, forKey: .whereConditions) ?? [:]
            let delta = try container.decodeIfPresent(Int.self, forKey: .delta) ?? 1
            self = .recordCount(entity: entity, whereConditions: whereMap, delta: delta)
        case "fieldEquals":
            guard let entity = try container.decodeIfPresent(String.self, forKey: .entity), !entity.isEmpty else {
                throw TutorialDecodeError.missingField("entity")
            }
            guard let id = try container.decodeIfPresent(String.self, forKey: .id), !id.isEmpty else {
                throw TutorialDecodeError.missingField("id")
            }
            guard let field = try container.decodeIfPresent(String.self, forKey: .field), !field.isEmpty else {
                throw TutorialDecodeError.missingField("field")
            }
            let value = try container.decode(TutorialFieldValue.self, forKey: .value)
            self = .fieldEquals(entity: entity, id: id, field: field, value: value)
        case "manual":
            self = .manual
        default:
            throw TutorialDecodeError.unknownCompletionKind(kind)
        }
    }
}

struct TutorialStep: Decodable, Equatable, Identifiable {
    let id: String
    let title: String
    let body: String
    let anchor: String?
    let anchorOverrides: [String: String]?
    let bodyOverrides: [String: String]?
    let completion: TutorialCompletion

    var resolvedAnchor: String? {
        anchorOverrides?["apple"] ?? anchor
    }

    var resolvedBody: String {
        bodyOverrides?["apple"] ?? body
    }
}

struct TutorialDefinition: Decodable, Equatable, Identifiable {
    let id: String
    let version: Int
    let title: String
    let summary: String
    let estimatedMinutes: Int
    let steps: [TutorialStep]
    var topic: String? = nil

    func matches(search query: String) -> Bool {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !terms.isEmpty else { return true }
        let haystack = ([title, summary, topic ?? ""] + steps.map(\.title)).joined(separator: " ")
        return terms.allSatisfy { haystack.localizedStandardContains($0) }
    }
}

enum TutorialStatus: String, CaseIterable, Identifiable {
    case notStarted
    case inProgress
    case completed

    var id: String { rawValue }

    var label: String {
        switch self {
        case .notStarted: "Not started"
        case .inProgress: "In progress"
        case .completed: "Completed"
        }
    }
}

struct TutorialTopicGroup: Identifiable, Equatable {
    let topic: String
    let tutorials: [TutorialDefinition]

    var id: String { topic }

    static func grouping(_ tutorials: [TutorialDefinition]) -> [TutorialTopicGroup] {
        var groups: [TutorialTopicGroup] = []
        for tutorial in tutorials {
            let topic = tutorial.topic ?? "Other"
            if let index = groups.firstIndex(where: { $0.topic == topic }) {
                groups[index] = TutorialTopicGroup(topic: topic, tutorials: groups[index].tutorials + [tutorial])
            } else {
                groups.append(TutorialTopicGroup(topic: topic, tutorials: [tutorial]))
            }
        }
        return groups
    }
}

enum TutorialCatalog {
    struct Index: Decodable {
        let version: Int
        let tutorials: [String]
        let seedVersion: Int
        let seedSHA256: String
    }

    static func loadIndex(in bundle: Bundle = .main) throws -> Index {
        guard let url = bundledURL(forID: "index", in: bundle) else {
            throw TutorialDecodeError.missingTutorialFile("index")
        }
        let index = try JSONDecoder().decode(Index.self, from: Data(contentsOf: url))
        guard index.version == 1 else {
            throw TutorialDecodeError.missingTutorialFile("supported catalog index")
        }
        return index
    }

    static func decode(_ data: Data) throws -> TutorialDefinition {
        try JSONDecoder().decode(TutorialDefinition.self, from: data)
    }

    static func bundledURL(forID id: String, in bundle: Bundle = .main) -> URL? {
        bundle.url(forResource: id, withExtension: "json", subdirectory: "Resources/Tutorial/tutorials")
            ?? bundle.url(forResource: id, withExtension: "json", subdirectory: "Tutorial/tutorials")
            ?? bundle.url(forResource: id, withExtension: "json", subdirectory: "tutorials")
            ?? bundle.url(forResource: id, withExtension: "json")
    }

    static func loadBundled(in bundle: Bundle = .main) throws -> [TutorialDefinition] {
        try loadIndex(in: bundle).tutorials.map { id in
            guard let url = bundledURL(forID: id, in: bundle) else {
                throw TutorialDecodeError.missingTutorialFile(id)
            }
            let data = try Data(contentsOf: url)
            return try decode(data)
        }
    }
}
