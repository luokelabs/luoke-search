import Foundation

/// The raw data the window's search app page is drawn from (top-level ADR 0028: the page's content, order, buttons
/// and words are the agent's; this tool gives data and actions only). Read-only JSON resources, no A2UI, no sentences,
/// no counts of files (design rule §18.1, item 2): `data/recent`, `data/scope`, `data/permissions`, `data/index`.
/// The page's taps come back through `search_settings_apply`, as the base page's do.
extension SearchService {
    /// The search app page's surface: a tap on it says the user tapped there, as one on the base page does.
    public static let appPage = "search-app"

    /// The surfaces whose taps change the settings at once (no card to confirm): the base page and the app page.
    static func isPage(_ surfaceID: String?) -> Bool {
        surfaceID == overviewPage || surfaceID == appPage
    }

    // MARK: data/recent

    /// The searches the user typed in the window's search box (`search_query` with `remember`), newest first.
    public func recentData() -> [String: Any] {
        ["queries": RecentSearches.load(directory)]
    }

    /// Notes a search typed in the window's search box. Kept on this Mac only, in the data directory; never logged.
    /// One with a credential in it isn't kept (it would be written out whole).
    public func remember(_ query: String) {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= RecentSearches.longest, Secrets.mask(text) == text else { return }
        try? RecentSearches.add(text, directory)
    }

    /// The page's 「清除」 on the recent searches.
    public func clearRecent(surfaceID: String?) throws -> String {
        guard Self.isPage(surfaceID) else {
            throw ToolFailure("needs_user_action", "这个操作要你在螺壳搜索的页面上点过才能执行。")
        }
        try RecentSearches.clear(directory)
        return "最近搜过的清掉了。"
    }

    // MARK: data/scope

    /// The folders searched, the folders skipped, and the disks plugged in that could be. Each with the `id` its
    /// buttons carry (`folderID`, `diskID`): the page never sends a path back. Paths and names with credentials
    /// masked, as everywhere else.
    public func scopeData() -> [String: Any] {
        guard let settings = Settings.read(directory) else {
            return ["folders": [], "skipped": [], "disks": [], "picking": picking()]
        }
        let mounted = mountedVolumes()
        let searched = settings.searched(restricted: restrictFolders, home: home, mounted: mounted)
        // Only the resident knows what macOS lets the app read (`judgesAccess`): elsewhere, not said.
        let access = judgesAccess ? folderAccess.answers(searched.filter { FileManager.default.fileExists(atPath: $0) })
            : [:]
        let icloud = Settings.homeScope(home: home)[1]
        let diskPaths = Set(settings.volumes.map(\.path) + Volumes.roots(settings.volumes, mounted: mounted))
        func kind(_ path: String) -> String {
            let spelled = Crawler.canonical(path)
            if spelled == icloud || spelled.hasPrefix(icloud + "/") { return "icloud" }
            return diskPaths.contains(path) ? "disk" : "folder"
        }
        var folders: [[String: Any]] = searched.map { path -> [String: Any] in
            // A chosen disk whose place another has taken isn't searched (`Volumes.roots`), so isn't here.
            let connected = !settings.volumes.contains { $0.path == path } || FileManager.default.fileExists(atPath: path)
            return ["id": Self.folderID(path), "path": Secrets.mask(path), "name": quietName(path), "kind": kind(path),
                    "readable": access[path].map { $0 as Any } ?? NSNull(), "connected": connected]
        }
        // Chosen disks not plugged in: still listed, so they can be taken out.
        folders += settings.volumes.filter { volume in
            !searched.contains(volume.path) && !mounted.contains { $0.uuid == volume.uuid }
        }.map { volume -> [String: Any] in
            ["id": Self.folderID(volume.path), "path": Secrets.mask(volume.path), "name": quietName(volume.path),
             "kind": "disk", "readable": NSNull(), "connected": false]
        }
        let skipped = settings.skipFolders.map { path -> [String: Any] in
            ["id": Self.folderID(path), "path": Secrets.mask(path), "name": quietName(path)]
        }
        let disks = mounted.filter { disk in
            !settings.volumes.contains { $0.uuid == disk.uuid } && !searched.contains(disk.path)
        }.map { disk -> [String: Any] in ["id": Self.diskID(disk.uuid), "name": Secrets.mask(disk.name), "connected": true] }
        return ["folders": folders, "skipped": skipped, "disks": disks, "picking": picking()]
    }

    /// How long after 「添加」 the page may wait for the folder picked: the picker is luoke's own, and says nothing back
    /// here when it's cancelled.
    static let pickWait: TimeInterval = 90

    /// Whether a folder picked after 「添加」 may still come (`data/scope` → `picking`): asked less than `pickWait` ago
    /// and the settings not saved since. The page reads the scope again meanwhile, so the folder shows up when added.
    /// The 90 s go by the monotonic clock (`now`, `AgentSocket.now`): the Mac's clock set back mustn't keep the page
    /// reading for longer. Only the settings file's date is compared with the time of day.
    func picking(now: TimeInterval = AgentSocket.now()) -> Bool {
        guard let asked = pickAsked, now - asked.uptime < Self.pickWait else { return false }
        guard let saved = Resident.modified(directory.settingsFile) else { return true }
        return saved < asked.date
    }

    // MARK: data/permissions

    /// Each switch: `on`, the user's say in this tool; `system`, what macOS lets the app do (`granted`, `ask`,
    /// `denied`, or `unknown` where this process can't tell: only the resident judges, `judgesAccess`). Mail isn't
    /// searched yet, so it isn't here.
    public func permissionsData() -> [String: Any] {
        let settings = Settings.load(directory)
        return [
            "files": ["on": settings.files, "system": filesAccess(settings)] as [String: Any],
            "photos": ["on": settings.photos, "system": permissionStates()["photos"] ?? "denied"] as [String: Any],
        ]
    }

    /// Whether macOS lets the app read the chosen folders (and the protected places in a searched home folder), whether
    /// or not files are on now: one refused is `denied`, all allowed `granted`, else (not asked yet, macOS still
    /// asking, nothing chosen) `ask`.
    func filesAccess(_ settings: Settings) -> String {
        guard judgesAccess else { return "unknown" }
        let targets = Self.accessTargets(settings.searched(restricted: restrictFolders, home: home,
                                                           mounted: mountedVolumes()),
                                         skipped: settings.skipFolders, home: home)
            .filter { FileManager.default.fileExists(atPath: $0) }
        guard !targets.isEmpty else { return "ask" }
        let answers = folderAccess.answers(targets)
        if targets.contains(where: { answers[$0] == false }) { return "denied" }
        return targets.allSatisfy { answers[$0] == true } ? "granted" : "ask"
    }

    // MARK: data/index

    /// `mode` (`auto`, `manual`); `state`: `needs_setup` (nothing chosen, or the settings can't be read), `building`,
    /// `paused` (something waits and isn't read now: the Mac or luoke-core holds it, or manual mode with no
    /// 「立即索引」 run on), `ready`; `progress` 0–1 while building, else null; `paused` why, as `search_status` says it
    /// (`by` and `reasons`; `by: "user"`, `reasons: ["manual"]` for manual mode). No counts.
    /// `askingHub`: whether luoke-core is asked if it paused its background work (`GET /tasks`, as `search_status`).
    /// The sidebar's summary, read at every look at the outbox, doesn't ask: only the Mac's own state holds it there.
    public func indexData(askingHub: Bool = true) throws -> [String: Any] {
        guard let settings = Settings.read(directory), chosen(settings) else {
            let mode = (Settings.read(directory)?.indexMode ?? .auto).rawValue
            return ["mode": mode, "state": "needs_setup", "progress": NSNull(), "paused": NSNull()]
        }
        var out: [String: Any] = ["mode": settings.indexMode.rawValue, "progress": NSNull(), "paused": NSNull()]
        let library = FirstPass.usable(photos, settings) != nil
        // Building while something it would read now waits to be read through once. The rest of long files isn't:
        // their start is searchable already, and one on a disk unplugged would keep it building for good.
        let waiting = try store.pendingCount(photos: library, files: settings.files)
        guard waiting > 0 else {
            out["state"] = "ready"
            return out
        }
        if !FirstPass.reads(settings, ToolState.load(directory)) {
            out["state"] = "paused"
            out["paused"] = ["by": "user", "reasons": ["manual"]] as [String: Any]
            return out
        }
        let paused: [String: Any]? = askingHub ? try status()["paused"] as? [String: Any]
            : Resident.paused(store, counts: try store.counts(), photos: library, task: nil, background: nil,
                              onBattery: settings.onBattery, files: settings.files, held: machine)
                .map { ["by": $0.by, "reasons": $0.reasons, "reading": $0.reading] }
        if let paused, paused["reading"] as? Bool == true {
            out["state"] = "paused"
            out["paused"] = ["by": paused["by"] ?? "mac", "reasons": paused["reasons"] ?? []] as [String: Any]
            return out
        }
        out["state"] = "building"
        out["progress"] = Self.progress(read: try store.readCount(photos: library, files: settings.files), waiting: waiting)
        return out
    }

    /// Read through once (a long file's start counts), out of that and what waits, both of the sources read now (files
    /// while they're on, photos with a library at hand; those not on this Mac now left out). Two decimals, rounded down.
    static func progress(read: Int, waiting: Int) -> Double {
        let total = read + waiting
        guard total > 0 else { return 1 }
        return (min(max(Double(read) / Double(total), 0), 1) * 100).rounded(.down) / 100
    }

    // MARK: The page's taps

    /// The 「文件」 switch: files read and found, or not (what was read stays in the index).
    public func flipFiles(_ on: Bool, surfaceID: String?) throws -> String {
        _ = try pageTapped(surfaceID)
        var change = Change()
        change.files = on
        guard try carryOut(change) else { return "已经是这样了。" }
        return on ? "文件夹里的文件会读进来，也搜得到了。" : "不读文件夹里的文件了；已读的留着，搜的时候不出来。"
    }

    /// 自动 or 手动.
    public func setIndexMode(_ mode: Settings.IndexMode, surfaceID: String?) throws -> String {
        _ = try pageTapped(surfaceID)
        var change = Change()
        change.indexMode = mode
        guard try carryOut(change) else { return "已经是这样了。" }
        return mode == .auto ? "有新文件就会自动建索引。" : "以后点「立即索引」才建索引。"
    }

    /// 「立即索引」: the resident walks the folders and reads whatever waits, now and step after step, in manual mode
    /// too (`ToolState.indexNow`, `Resident`), held only as the first pass is (the Mac's state, luoke-core's pause).
    public func indexNow(surfaceID: String?) throws -> String {
        _ = try pageTapped(surfaceID)
        // Only the resident reads it and ends the run: without one here (`serve --no-watch`, `mcp`) it would stay on
        // and keep manual mode reading.
        guard let onSettingsChanged else { throw ToolFailure("not_available", "现在没有在建索引的螺壳搜索，打开螺壳再试。") }
        try ToolState.update(directory) { $0.indexNow = Date().timeIntervalSince1970 }
        onSettingsChanged()
        return "开始建索引了。"
    }

    /// 「添加」 in the searched folders: luoke's own program shows the folder picker and adds what was picked
    /// (`Opener.pickFolderOnHost`). Nothing is added here.
    public func addFolder(surfaceID: String?) throws -> String {
        _ = try pageTapped(surfaceID)
        switch Opener.pickFolderOnHost(environment: hostEnvironment) {
        case true?:
            pickAsked = (Date(), AgentSocket.now())
            return "请在螺壳打开的窗口里选要搜的文件夹。"
        case false?: throw ToolFailure("unavailable", "螺壳现在打不开选文件夹的窗口，过一会儿再试。")
        case nil: throw ToolFailure("not_available", "要在螺壳里才能选文件夹。")
        }
    }
}

/// The searches typed in the window's search box (`data/recent`), newest first, at most `kept`, each once. In the data
/// directory (private, out of backups), `recent.json`, 600.
enum RecentSearches {
    static let kept = 10
    /// Longer than this isn't something typed in a search box.
    static let longest = 200

    static func file(_ directory: DataDirectory) -> URL { directory.url.appendingPathComponent("recent.json") }

    static func load(_ directory: DataDirectory) -> [String] {
        guard let data = try? Data(contentsOf: file(directory)),
              let stored = try? JSONDecoder().decode(Saved.self, from: data) else { return [] }
        return Array(stored.queries.prefix(kept))
    }

    static func add(_ query: String, _ directory: DataDirectory) throws {
        try Stored.locked(directory) {
            var queries = load(directory)
            queries.removeAll { $0 == query }
            queries.insert(query, at: 0)
            try Stored.write(Saved(queries: Array(queries.prefix(kept))), to: file(directory))
        }
    }

    static func clear(_ directory: DataDirectory) throws {
        try Stored.locked(directory) {
            let url = file(directory)
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        }
    }

    struct Saved: Codable {
        var queries: [String]
    }
}
