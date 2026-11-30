import Foundation

/// Offset paging over cursors: adjacent pages use `next_cursor`, jumps `seek`; `key` must cover filters, sort and limit.
struct SiloCatalogPager {
    private struct Traversal {
        var windowCursor: String?
        var cursors: [Int: String] = [:]
    }

    private var traversals: [String: Traversal] = [:]

    func positionQuery(key: String, offset: Int) -> [URLQueryItem] {
        guard offset > 0 else { return [] }
        let traversal = traversals[key]
        if let cursor = traversal?.cursors[offset] {
            return [URLQueryItem(name: "cursor", value: cursor)]
        }
        var query = [URLQueryItem(name: "seek", value: String(offset))]
        if let window = traversal?.windowCursor {
            query.insert(URLQueryItem(name: "cursor", value: window), at: 0)
        }
        return query
    }

    mutating func record(key: String, offset: Int, count: Int, page: SiloPageInfo?, windowCursor: String) {
        if offset == 0 { traversals[key] = Traversal() }
        var traversal = traversals[key] ?? Traversal()
        if traversal.windowCursor == nil { traversal.windowCursor = windowCursor }
        if let page, page.hasMore, let next = page.nextCursor {
            traversal.cursors[offset + count] = next
        }
        traversals[key] = traversal
    }

    mutating func reset(key: String) {
        traversals[key] = nil
    }
}
