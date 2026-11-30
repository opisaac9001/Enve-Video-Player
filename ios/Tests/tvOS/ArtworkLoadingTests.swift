import XCTest
@testable import EnvePlexTV

@MainActor
final class ArtworkLoadingTests: XCTestCase {
    func testPrefetchAndVisibleCardsShareOneRequest() async throws {
        let url = URL(string: "http://127.0.0.1:18096/Items/cache-\(UUID().uuidString)/Images/Primary")!
        let cache = RemoteImageCache_tvOS.shared
        async let first = cache.load(url)
        async let duplicate = cache.load(url)
        await cache.prefetch([url, url])
        let images = await (first, duplicate)
        XCTAssertNotNil(images.0)
        XCTAssertNotNil(images.1)
        XCTAssertNotNil(cache.cached(url))
        let (data, _) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:18096/fixture/images")!)
        let requests = try JSONDecoder().decode([String: Int].self, from: data)
        XCTAssertEqual(requests[url.path], 1)
    }
}
