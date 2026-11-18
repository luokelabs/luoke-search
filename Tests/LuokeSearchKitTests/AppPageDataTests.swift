import Foundation
import Testing
@testable import LuokeSearchKit

// The search app page's raw data and taps (top-level ADR 0028, 11-13): why each hit matched, `data/recent`,
// `data/scope`, `data/permissions`, `data/index`, and the page's switches and buttons. Synthetic files only.
extension ReadsPictures {
    struct AppPageDataTests {
        typealias Window = WindowTests

        /// The library's notes and contracts chosen, as the setup card or a plan would.
        static func agent() throws -> (Agent, notes: String, contracts: String) {
            let agent = try Agent()
            let notes = agent.library.root + "/notes", contracts = agent.library.root + "/合同"
            try Window.choose(agent, notes)
            try Window.choose(agent, contracts)
            return (agent, notes, contracts)
        }

        static func tap(_ agent: Agent, _ arguments: [String: Any], on surface: String = SearchService.appPage)
            -> [String: Any] {
            agent.call("search_settings_apply", arguments, tapped: surface)
        }

        static func hits(_ agent: Agent, _ arguments: [String: Any], typed: Bool = false) -> [[String: Any]] {
            let answer = agent.call("search_query", arguments, tapped: typed ? "search-box" : nil)
            return ((answer["structuredContent"] as? [String: Any])?["hits"] as? [[String: Any]]) ?? []
        }

        /// The pieces of `text` that `ranges` point at.
        static func pieces(_ text: String?, _ ranges: Any?) -> [String] {
            guard let text, let ranges = ranges as? [[Int]] else { return [] }
            return ranges.map { (text as NSString).substring(with: NSRange(location: $0[0], length: $0[1])) }
        }

        // MARK: Hits

        @Test("A hit says why it matched: a code, and where the words are in its snippet and its title")
        func hitsSayWhy() throws {
            let (agent, _, _) = try Self.agent()
            let content = try #require(Self.hits(agent, ["query": "押金"]).first)
            #expect(content["title"] as? String == "租赁合同摘要.md")
            #expect(content["reason"] as? String == "content")
            #expect(Self.pieces(content["snippet"] as? String, content["ranges"]) == ["押金"])
            #expect((content["title_ranges"] as? [[Int]])?.isEmpty == true)
            // Only some words inside and no vectors here: may be relevant, not for sure.
            #expect(content["relevance"] as? String == "low")

            // Only in the name: the title's range, no snippet.
            let name = try #require(Self.hits(agent, ["query": "行程"]).first)
            #expect(name["title"] as? String == "行程.html" && name["reason"] as? String == "filename")
            #expect(Self.pieces(name["title"] as? String, name["title_ranges"]) == ["行程"])
            #expect((name["ranges"] as? [[Int]])?.isEmpty == true)
            #expect(name["relevance"] as? String == "high")   // all the words in its name
        }

        @Test("Words read off a picture are `photo_text`")
        func textInAPicture() throws {
            let agent = try Agent()
            try Window.choose(agent, agent.library.root + "/app")
            let hit = try #require(Self.hits(agent, ["query": "构建失败"]).first)
            #expect(hit["reason"] as? String == "photo_text")
            #expect(Self.pieces(hit["snippet"] as? String, hit["ranges"]) == ["构建失败"])
        }

        @Test("A listing with no words is `filter`, and not an answer: relevance low, no ranges")
        func aListing() throws {
            let (agent, _, _) = try Self.agent()
            let hits = Self.hits(agent, ["kinds": ["doc"]])
            #expect(!hits.isEmpty)
            #expect(hits.allSatisfy { $0["reason"] as? String == "filter" && $0["relevance"] as? String == "low" })
            #expect(hits.allSatisfy { ($0["ranges"] as? [[Int]])?.isEmpty == true })
        }

        @Test("Ranges count UTF-16 units, every place a word is, joined where they overlap")
        func rangesInUTF16() {
            let text = "😀押金和押金；Deposit, deposits"
            #expect(Searcher.ranges(of: ["押金"], in: text) == [[2, 2], [5, 2]])
            #expect(Self.pieces(text, Searcher.ranges(of: ["deposit"], in: text)) == ["Deposit", "deposit"])
            // Overlapping or touching: one range.
            #expect(Searcher.ranges(of: ["押金", "金和"], in: text) == [[2, 5]])
            #expect(Searcher.ranges(of: ["押金"], in: nil).isEmpty && Searcher.ranges(of: [], in: text).isEmpty)
        }

        // MARK: data/recent

        @Test("Only searches from the search box are remembered: newest first, each once, at most ten, none with a credential")
        func recentSearches() throws {
            let (agent, _, _) = try Self.agent()
            #expect(try Window.read(agent, "data/recent") as? [String: [String]] == ["queries": []])
            _ = Self.hits(agent, ["query": "押金", "remember": true], typed: true)
            _ = Self.hits(agent, ["query": "疫苗", "remember": true], typed: true)
            _ = Self.hits(agent, ["query": "押金", "remember": true], typed: true)
            _ = Self.hits(agent, ["query": "马拉松"], typed: true)   // not asked to
            _ = Self.hits(agent, ["query": "合同", "remember": true])   // the model on its own: no user action
            _ = Self.hits(agent, ["query": "银行卡密码 123456", "remember": true], typed: true)
            #expect(try Window.read(agent, "data/recent") as? [String: [String]] == ["queries": ["押金", "疫苗"]])
            for n in 0..<12 { agent.service.remember("第 \(n) 次") }
            let queries = try #require((try Window.read(agent, "data/recent") as? [String: [String]])?["queries"])
            #expect(queries.count == 10 && queries.first == "第 11 次")
            // Kept private, in the data directory.
            let attributes = try FileManager.default.attributesOfItem(atPath: RecentSearches.file(agent.directory).path)
            #expect(attributes[.posixPermissions] as? Int == 0o600)
            // Cleared only by a tap on the page.
            #expect(Window.code(agent.call("search_settings_apply", ["clear_recent": true])) == "needs_user_action")
            let cleared = Self.tap(agent, ["clear_recent": true])
            #expect(Window.code(cleared) == nil, "\(cleared)")
            #expect(try Window.read(agent, "data/recent") as? [String: [String]] == ["queries": []])
        }

        // MARK: data/scope

        @Test("The scope lists each folder with its id, path, name and kind; skipped ones apart; the id is what the taps carry")
        func scope() throws {
            let (agent, notes, contracts) = try Self.agent()
            let scope = try #require(try Window.read(agent, "data/scope") as? [String: Any])
            let folders = try #require(scope["folders"] as? [[String: Any]])
            #expect(folders.map { $0["id"] as? String } == [SearchService.folderID(notes), SearchService.folderID(contracts)])
            #expect(folders.map { $0["path"] as? String } == [notes, contracts])
            #expect(folders.map { $0["name"] as? String } == ["notes", "合同"])
            #expect(folders.allSatisfy { $0["kind"] as? String == "folder" && $0["readable"] as? Bool == true
                && $0["connected"] as? Bool == true })
            #expect((scope["skipped"] as? [Any])?.isEmpty == true && (scope["disks"] as? [Any])?.isEmpty == true)
            // 「不搜了」 by the new name, from the app page.
            let removed = Self.tap(agent, ["remove_folder": SearchService.folderID(contracts)])
            #expect(Window.code(removed) == nil, "\(removed)")
            #expect(Settings.load(agent.directory).folders == [notes])
            let after = try #require(try Window.read(agent, "data/scope") as? [String: Any])
            #expect((after["folders"] as? [[String: Any]])?.map { $0["path"] as? String } == [notes])
        }

        @Test("iCloud Drive is `icloud`; a credential in a path is masked")
        func scopeKindsAndMasking() throws {
            let agent = try Agent()
            let icloud = agent.library.scratch.path + "/" + Settings.iCloudDrive
            let secret = agent.library.root + "/身份证 110101199003070017 资料"
            try agent.library.scratch.write(Settings.iCloudDrive + "/a.txt", "一段话")
            try agent.library.scratch.write("files/身份证 110101199003070017 资料/a.txt", "一段话")
            try Window.choose(agent, icloud)
            try Window.choose(agent, secret)
            let folders = try #require((try Window.read(agent, "data/scope") as? [String: Any])?["folders"] as? [[String: Any]])
            #expect(folders.map { $0["kind"] as? String } == ["icloud", "folder"])
            let json = String(decoding: try JSONSerialization.data(withJSONObject: folders), as: UTF8.self)
            #expect(!json.contains("110101199003070017") && json.contains("0017"))
        }

        // MARK: data/permissions and the files switch

        @Test("Files and photos each have the user's switch and macOS's say; files off: nothing from the folders is found, nothing lost")
        func filesSwitch() throws {
            let (agent, _, _) = try Self.agent()
            let permissions = try #require(try Window.read(agent, "data/permissions") as? [String: [String: Any]])
            #expect(permissions["files"]?["on"] as? Bool == true && permissions["files"]?["system"] as? String == "granted")
            // No Photos library in this process: off, and denied (not guessed).
            #expect(permissions["photos"]?["on"] as? Bool == false && permissions["photos"]?["system"] as? String == "denied")
            #expect(permissions["mail"] == nil)

            #expect(Window.code(agent.call("search_settings_apply", ["files": false])) == "needs_user_action")
            let off = Self.tap(agent, ["files": false])
            #expect(Window.code(off) == nil, "\(off)")
            #expect(Settings.load(agent.directory).files == false)
            #expect(Self.hits(agent, ["query": "押金"]).isEmpty)
            #expect(try agent.library.store.item(path: agent.library.root + "/合同/租赁合同摘要.md") != nil)   // kept
            let switched = try #require(try Window.read(agent, "data/permissions") as? [String: [String: Any]])
            #expect(switched["files"]?["on"] as? Bool == false)
            // Nothing read, so nothing to ask macOS for: no folder's needs-access item.
            #expect(agent.service.accessTargets(Settings.load(agent.directory)).isEmpty)

            // The page's progress counts only what's read now: none of the files while they're off.
            #expect(try agent.library.store.readCount(files: false) == 0 && agent.library.store.readCount() > 0)

            #expect(Window.code(Self.tap(agent, ["files": true])) == nil)
            #expect(Self.hits(agent, ["query": "押金"]).first?["title"] as? String == "租赁合同摘要.md")
            // Searches remember the switch until settings.json changes, by whoever (the command line too).
            var settings = Settings.load(agent.directory)
            settings.files = false
            try settings.save(agent.directory)
            #expect(Self.hits(agent, ["query": "押金"]).isEmpty)
            settings.files = true
            try settings.save(agent.directory)
            #expect(Self.hits(agent, ["query": "押金"]).first?["title"] as? String == "租赁合同摘要.md")
        }

        // MARK: data/index, the mode and 「立即索引」

        @Test("The index: needs_setup, ready, paused in manual mode, building once 「立即索引」 is tapped; never a count")
        func indexStates() throws {
            let agent = try Agent()
            #expect(try Window.read(agent, "data/index") as? [String: AnyHashable]
                    == ["mode": "auto", "state": "needs_setup", "progress": NSNull(), "paused": NSNull()])
            let notes = agent.library.root + "/notes"
            try Window.choose(agent, notes)
            #expect((try Window.read(agent, "data/index") as? [String: Any])?["state"] as? String == "ready")

            #expect(Window.code(Self.tap(agent, ["mode": "manual"])) == nil)
            #expect(Settings.load(agent.directory).indexMode == .manual)
            // A file the walk found and nobody read yet.
            try agent.library.scratch.write("files/notes/樱花.md", "# 樱花\n京都的樱花季在四月初。")
            _ = try agent.library.indexer.sync([notes])
            let held = try #require(try Window.read(agent, "data/index") as? [String: Any])
            #expect(held["state"] as? String == "paused" && held["mode"] as? String == "manual")
            #expect(held["paused"] as? [String: AnyHashable] == ["by": "user", "reasons": ["manual"]])
            #expect(agent.service.summary()["text"] as? String == "有没读的，点「立即索引」再读")

            // No resident in this process (`mcp`, `serve --no-watch`): nobody would read, and nobody would end the run.
            #expect(Window.code(Self.tap(agent, ["index_now": true])) == "not_available")
            #expect(ToolState.load(agent.directory).indexNow == nil)
            agent.service.onSettingsChanged = {}
            let now = Self.tap(agent, ["index_now": true])
            #expect(Window.code(now) == nil, "\(now)")
            #expect(ToolState.load(agent.directory).indexNow != nil)
            let building = try #require(try Window.read(agent, "data/index") as? [String: Any])
            #expect(building["state"] as? String == "building")
            let progress = try #require(building["progress"] as? Double)
            #expect(progress > 0 && progress < 1)
            #expect(agent.service.summary()["text"] as? String == "在建索引")
            #expect(Window.code(Self.tap(agent, ["index_now": false])) == "invalid")
            // The rest of a long file isn't "building": its start is searchable, and one on a disk unplugged would
            // keep the page saying so for good.
            try agent.library.indexer.readPending()
            try agent.library.store.db.query("UPDATE items SET state = 'partial' WHERE path LIKE ?", [.text("%running.txt")])
            #expect(try agent.library.store.counts().waitingForRest == 1)
            #expect((try Window.read(agent, "data/index") as? [String: Any])?["state"] as? String == "ready")
            #expect(Window.code(Self.tap(agent, ["mode": "sometimes"])) == "invalid")
        }

        @Test("The window's summary doesn't ask luoke-core (it's read often); data/index does, for its pause")
        func summaryWithoutTheHub() throws {
            let texts = try Texts(2)
            try texts.scratch.write("files/note9.md", "# 笔记 9\n还没读的一份。")
            _ = try Indexer(store: texts.store, crawler: Crawler(home: texts.scratch.path)).sync([texts.scratch.path + "/files"])
            let data = DataDirectory(url: texts.scratch.url.appendingPathComponent("data"))
            var settings = Settings()
            settings.folders = [texts.scratch.path + "/files"]
            try settings.save(data)
            let service = try SearchService(directory: data, hub: texts.hub, opener: Opened().opener, home: texts.scratch.path)
            service.machine = { _ in [] }
            let asked = { texts.fake.requests.count { $0.target.hasSuffix("/tasks") } }
            #expect(service.summary()["text"] as? String == "在建索引")
            #expect(asked() == 0)
            let index = try #require(try service.indexData())
            #expect(index["state"] as? String == "building")
            #expect(asked() > 0)
        }

        @Test("The summary says a status, never a number")
        func summaryWithoutNumbers() throws {
            let (agent, _, _) = try Self.agent()
            let text = try #require(agent.service.summary()["text"] as? String)
            #expect(text == "都建好了")
            #expect(!text.contains { $0.isNumber })
        }

        @Test("Two taps at once are refused; old taps on the base page still work")
        func oneTapAtATime() throws {
            let (agent, notes, _) = try Self.agent()
            #expect(Window.code(Self.tap(agent, ["files": false, "mode": "manual"])) == "invalid")
            let old = Self.tap(agent, ["folder": SearchService.folderID(notes)], on: SearchService.overviewPage)
            #expect(Window.code(old) == nil)
            #expect(!Settings.load(agent.directory).folders.contains(notes))
            // A card's surface isn't a page.
            #expect(Window.code(Self.tap(agent, ["files": false], on: "s-plan-1")) == "needs_user_action")
        }

        // MARK: 「添加」

        @Test("「添加」 asks luoke's own program to show the picker; without it, says so")
        func addFolder() throws {
            let (agent, _, _) = try Self.agent()
            agent.service.hostEnvironment = [:]
            #expect(Window.code(Self.tap(agent, ["add_folder": true])) == "not_available")
            var ends: [Int32] = [0, 0]
            #expect(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends) == 0)
            defer { close(ends[0]); close(ends[1]) }
            agent.service.hostEnvironment = [Opener.hostVariable: String(ends[1])]
            let asked = Self.tap(agent, ["add_folder": true])
            #expect(Window.code(asked) == nil, "\(asked)")
            var buffer = [UInt8](repeating: 0, count: 64)
            let read = Darwin.read(ends[0], &buffer, buffer.count)
            #expect(String(decoding: buffer.prefix(max(read, 0)), as: UTF8.self) == "{\"pick_folder\": true}\n")
            #expect(Window.code(agent.call("search_settings_apply", ["add_folder": true])) == "needs_user_action")
        }

        @Test("After 「添加」 the scope says a folder may still come, until the settings are saved or a while has gone")
        func pickingAFolder() throws {
            let (agent, notes, _) = try Self.agent()
            #expect(agent.service.scopeData()["picking"] as? Bool == false)
            // Settings that can't be read: the key is there all the same.
            let saved = try Data(contentsOf: agent.directory.settingsFile)
            try Data("{".utf8).write(to: agent.directory.settingsFile)
            #expect(agent.service.scopeData()["picking"] as? Bool == false)
            try saved.write(to: agent.directory.settingsFile)
            var ends: [Int32] = [0, 0]
            #expect(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends) == 0)
            defer { close(ends[0]); close(ends[1]) }
            agent.service.hostEnvironment = [Opener.hostVariable: String(ends[1])]
            Thread.sleep(forTimeInterval: 0.05)   // the settings' date before the tap
            #expect(Window.code(Self.tap(agent, ["add_folder": true])) == nil)
            #expect(agent.service.scopeData()["picking"] as? Bool == true)
            #expect(!agent.service.picking(now: AgentSocket.now() + SearchService.pickWait), "cancelled: not for ever")
            // luoke's own program adds the folder picked (another process, the settings command).
            var settings = Settings.load(agent.directory)
            settings.folders.append(notes + "/新的")
            try settings.save(agent.directory)
            #expect(agent.service.scopeData()["picking"] as? Bool == false)
        }

        // MARK: Settings

        @Test("Settings from before read as files on, auto; the plan says what it changes")
        func settingsFromBefore() throws {
            let old = #"{"folders": ["/x"], "photos": true}"#
            let settings = try JSONDecoder().decode(Settings.self, from: Data(old.utf8))
            #expect(settings.files && settings.indexMode == .auto && settings.folders == ["/x"])
            let later = #"{"index_mode": "sometimes"}"#
            #expect(try JSONDecoder().decode(Settings.self, from: Data(later.utf8)).indexMode == .auto)
            let (agent, _, _) = try Self.agent()
            var change = SearchService.Change()
            change.files = false
            change.indexMode = .manual
            let (plan, lines) = try agent.service.plan(change)
            #expect(plan.files == false && plan.indexMode == .manual)
            #expect(lines.map(\.text) == ["不读文件夹里的文件（已读的留在索引里，搜的时候不出来）", "只在点「立即索引」时建索引"])
        }
    }

    // MARK: The resident

    struct ManualIndexTests {
        static func resident(_ library: Library, _ settings: Settings) throws -> (Resident, DataDirectory) {
            let data = DataDirectory(url: library.scratch.url.appendingPathComponent("data"))
            try settings.save(data)
            let resident = try Resident(directory: data, hub: nil)
            resident.machine = { _ in [] }   // on battery or not, this test reads
            resident.backlogEvery = 0.5
            return (resident, data)
        }

        @Test("Manual: nothing is read until 「立即索引」; then all of it, and the run ends by itself")
        func manualWaitsForTheTap() throws {
            let library = try Library()
            var settings = Settings()
            settings.folders = [library.root]
            settings.indexMode = .manual
            let (resident, data) = try Self.resident(library, settings)
            resident.start()
            defer { resident.stop() }
            let searcher = Searcher(store: library.store)
            Thread.sleep(forTimeInterval: 1.5)
            #expect(try searcher.search("押金").hits.isEmpty)
            // A folder never walked is walked for its names (the page says files wait), but nothing is read.
            #expect(try eventually(10) { try library.store.counts().waitingToRead > 0 })
            #expect(try searcher.search("押金").hits.isEmpty)
            #expect(try library.store.readCount() == 0)
            #expect(ToolState.load(data).firstPassDone == nil)   // nothing waiting isn't "all read" here
            try ToolState.update(data) { $0.indexNow = Date().timeIntervalSince1970 }
            resident.settingsChanged()
            #expect(try eventually(20) { try searcher.search("押金").hits.first?.title == "租赁合同摘要.md" })
            #expect(eventually(20) { ToolState.load(data).indexNow == nil })
            #expect(try library.store.counts().waitingToRead == 0)
            #expect(ToolState.load(data).firstPassDone != nil)   // the run read all that waited
            // The run is over: a new file waits for the next tap.
            try library.scratch.write("files/notes/樱花.md", "# 樱花\n京都的樱花季在四月初。")
            Thread.sleep(forTimeInterval: 1.5)
            #expect(try searcher.search("樱花季").hits.isEmpty)
        }

        @Test("Files off: the resident walks and reads no folder")
        func filesOffReadsNothing() throws {
            let library = try Library()
            var settings = Settings()
            settings.folders = [library.root]
            settings.files = false
            let (resident, _) = try Self.resident(library, settings)
            resident.start()
            defer { resident.stop() }
            Thread.sleep(forTimeInterval: 1.5)
            #expect(try library.store.counts().items.isEmpty && library.store.counts().waitingToRead == 0)
        }

        @Test("Files off: what waits from before isn't read (the first pass leaves it)")
        func filesOffLeavesWhatWaits() throws {
            let library = try Library()
            let data = DataDirectory(url: library.scratch.url.appendingPathComponent("data"))
            _ = try library.indexer.sync([library.root])
            let waiting = try library.store.counts().waitingToRead
            #expect(waiting > 0)
            var settings = Settings()
            settings.folders = [library.root]
            settings.files = false
            try settings.save(data)
            let report = try FirstPass(directory: data, store: library.store, hub: nil).run()
            #expect(report.read == 0 && report.sync.removed == 0)
            #expect(try library.store.counts().waitingToRead == waiting)
        }

        @Test("Manual: luoke-core's idle job reads nothing either, unless a 「立即索引」 run is on")
        func manualJob() throws {
            let library = try Library()
            let data = DataDirectory(url: library.scratch.url.appendingPathComponent("data"))
            var settings = Settings()
            settings.folders = [library.root]
            settings.indexMode = .manual
            try settings.save(data)
            #expect(try FirstPass(directory: data, store: library.store, hub: nil).run().read == 0)
            try ToolState.update(data) { $0.indexNow = Date().timeIntervalSince1970 }
            #expect(try FirstPass(directory: data, store: library.store, hub: nil).run().read > 0)
        }
    }
}
