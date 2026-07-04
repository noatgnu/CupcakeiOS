import Foundation

enum StorageBreadcrumbResolver {
    struct Node {
        let id: Int64
        let name: String
        let parentID: Int64?

        init(id: Int64, name: String, parentID: Int64?) {
            self.id = id
            self.name = name
            self.parentID = parentID
        }
    }

    static func resolve(
        startingAt serverID: Int64,
        separator: String = " › ",
        cacheLookup: (Int64) -> Node?,
        fetch: (Int64) async -> Node?
    ) async -> String? {
        guard var node = await lookup(serverID, cacheLookup: cacheLookup, fetch: fetch) else { return nil }
        var names = [node.name]
        var visited: Set<Int64> = [node.id]
        while let parentID = node.parentID, !visited.contains(parentID) {
            visited.insert(parentID)
            guard let parent = await lookup(parentID, cacheLookup: cacheLookup, fetch: fetch) else { break }
            node = parent
            names.append(node.name)
        }
        return names.reversed().joined(separator: separator)
    }

    private static func lookup(_ serverID: Int64, cacheLookup: (Int64) -> Node?, fetch: (Int64) async -> Node?) async -> Node? {
        if let cached = cacheLookup(serverID) { return cached }
        return await fetch(serverID)
    }
}
