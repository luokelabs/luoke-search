import Foundation
import Testing
@testable import LuokeSearchKit

extension ReadsPictures {
    /// The Photos library not allowed yet, a picture in a chosen folder: the folder's picture is a file, found and
    /// opened as files are; what the library holds is neither found nor opened. Both at once looked like a conflict
    /// in testing (「待允许：照片图库」 above, photos that open below), 2026-11-23: the photos that opened were files.
    struct PhotoLibraryVersusFilesTests {
        @Test func folderPicturesOpenWhileTheLibraryWaits() throws {
            let photos = FakePhotos([.photo("A1", "海边日落.HEIC")], access: .notAsked)
            let agent = try Agent(photos: photos)
            var settings = Settings()
            settings.photos = true
            try settings.save(agent.directory)
            try agent.library.scratch.write("files/旅行/海边日落.jpg",
                                            data: Drawn.photo(taken: "2026:08:01 18:30:00", offset: "+08:00"))
            _ = try agent.library.index()
            // As if read while it was allowed: it stays in the index, kept for when it's allowed again.
            try agent.service.store.addPhoto(try #require(photos.asset("A1")))

            let answer = try #require(agent.call("search_query", ["query": "海边日落"])["structuredContent"]
                                      as? [String: Any])
            let hits = try #require(answer["hits"] as? [[String: Any]])
            #expect(hits.map { $0["title"] as? String } == ["海边日落.jpg"])
            #expect(hits.first?["kind"] as? String == "image")
            let skipped = try #require(answer["skipped"] as? [[String: Any]])
            #expect(skipped.map { $0["why"] as? String } == ["needs_access"])

            let file = try #require(hits.first?["id"] as? String)
            _ = agent.call("search_open", ["id": file], tapped: "q-1")
            #expect(agent.opened.log == ["open 海边日落.jpg -1"])

            let photo = try agent.service.store.db.scalarInt("SELECT id FROM items WHERE path = 'photos:A1'")
            let refused = agent.call("search_open", ["id": String(photo)], tapped: "q-1")
            #expect(refused["isError"] as? Bool == true)
            let text = (refused["content"] as? [[String: Any]])?.first?["text"] as? String ?? ""
            #expect(text.contains("设置 · 隐私与权限"), "\(text)")
            #expect(agent.opened.log == ["open 海边日落.jpg -1"])   // Photos wasn't opened

            // Allowed: the library's is found too (so it was hidden above, not missing).
            photos.access = .allowed
            let both = try #require((agent.call("search_query", ["query": "海边日落"])["structuredContent"]
                                     as? [String: Any])?["hits"] as? [[String: Any]])
            #expect(Set(both.compactMap { $0["title"] as? String }) == ["海边日落.jpg", "海边日落.HEIC"])
        }
    }
}
