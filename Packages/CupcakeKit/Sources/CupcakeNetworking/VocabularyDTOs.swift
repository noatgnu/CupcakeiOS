import Foundation

public struct VocabularyDTO: Decodable, Sendable, Identifiable {
    public let id: Int
    public let key: String
    public let label: String
    public let kind: String
    public let description: String
    public let provider: String
    public let storage: String
    public let status: String
    public let approved: Bool
    public let labGroup: Int64?
    public let labGroupName: String?
    public let owner: Int64?
    public let ownerUsername: String?
    public let plugin: Int64?
    public let pluginName: String?
    public let sdrfShortName: String
    public let liveSearch: Bool
    public let canManage: Bool
    public let termCount: Int
    public let lastLoadedAt: String?
    public let lastError: String?
    public let createdAt: String
    public let updatedAt: String
}

public struct VocabularyTermDTO: Decodable, Sendable, Identifiable {
    public let id: Int
    public let vocabulary: String
    public let externalId: String
    public let name: String
    public let description: String
    public let synonyms: [String]
    public let obsolete: Bool
    public let fetchedAt: String?
}
