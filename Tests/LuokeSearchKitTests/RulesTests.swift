import Foundation
import Testing
@testable import LuokeSearchKit

struct RulesTests {
    @Test("Files named like passwords, keys and certificates are never read", arguments: [
        "密码.txt", "我的密碼.docx", "银行口令.md", "私钥备份.txt", "钱包助记词.txt", "passwords.xlsx", "My Passwords.docx",
        "aws-credentials.csv", "github_recovery_codes.txt", "api-key.txt", "API Keys.md", "id_rsa", "id_ed25519.pub",
        ".env", ".env.local", "server.pem", "cert.p12", "vault.kdbx", "secrets.md", "パスワード.txt",
    ])
    func credentialFiles(_ name: String) {
        #expect(Rules.isCredentialFile(name))
        #expect(Rules.classify(URL(fileURLWithPath: "/x/" + name)) != .index(.doc))
    }

    @Test("Ordinary names that only look a bit like one are read", arguments: [
        "secretary-notes.docx", "Token economics.md", "Key dates.txt", "毕业证书.pdf", "keynote.pdf", "租赁合同.pdf",
        "passport-photo.jpg",
    ])
    func ordinaryNames(_ name: String) {
        #expect(!Rules.isCredentialFile(name))
    }

    @Test("#18: a Keynote deck saved as one file (.key, a zip) isn't a credential; a key file named .key is")
    func keynoteOrKey() throws {
        let scratch = try Scratch()
        let zip = ZipWriter.make([("index.apxl", "<keynote/>")])   // what a Keynote deck saved as one file is
        let deck = try scratch.write("files/Q3 review.key", data: zip)
        let upper = try scratch.write("files/Launch.KEY", data: zip)
        // A made-up key, its first line in two pieces: the public tree's scan takes a whole one for a real key.
        let pem = try scratch.write("files/server.key", "-----BEGIN " + "PRIVATE KEY-----\n"
                                    + "MIIBVQIBADANBgkqhkiG9w0BAQEFAASCAT8wggE7AgEAAkEA\n-----END PRIVATE KEY-----\n")
        let empty = try scratch.write("files/empty.key", data: Data())
        let named = try scratch.write("files/api key backup.key", data: zip)   // a zip, but its name says credential
        let paired = try scratch.write("files/private.key", data: zip)          // so does "private" with "key"
        #expect(Rules.classify(deck) == .ignore)
        #expect(Rules.classify(upper) == .ignore)
        #expect(Rules.classify(pem) == .skip("credential file"))
        #expect(Rules.classify(empty) == .skip("credential file"))
        #expect(Rules.classify(named) == .skip("credential file"))
        #expect(Rules.classify(paired) == .skip("credential file"))
        #expect(Rules.classify(URL(fileURLWithPath: scratch.path + "/files/gone.key")) == .skip("credential file"))
        // Contents only in iCloud: not opened (that would download it), so it stays a credential.
        #expect(Rules.isZip(deck))
        #expect(!Rules.isZip(deck, isDataless: { _ in true }))
        // Walking the folder: the deck is passed over like any type that isn't read, the key reported.
        let walk = Crawler(home: scratch.path).walk([scratch.path + "/files"])
        #expect(walk.skipped["credential file"] == 4)
        #expect(walk.files.isEmpty)
    }

    @Test func kindsByName() {
        #expect(Rules.kind(of: URL(fileURLWithPath: "/x/a.MD")) == .doc)
        #expect(Rules.kind(of: URL(fileURLWithPath: "/x/a.pdf")) == .pdf)
        #expect(Rules.kind(of: URL(fileURLWithPath: "/x/IMG_1001.heic")) == .image)
        #expect(Rules.kind(of: URL(fileURLWithPath: "/x/截屏2026-09-20 上午10.05.33.png")) == .screenshot)
        #expect(Rules.kind(of: URL(fileURLWithPath: "/x/Screenshot 2026-10-02 at 11.20.51.png")) == .screenshot)
        #expect(Rules.kind(of: URL(fileURLWithPath: "/x/memo.m4a")) == .audio)
        #expect(Rules.kind(of: URL(fileURLWithPath: "/x/clip.mkv")) == .video)
        #expect(Rules.kind(of: URL(fileURLWithPath: "/x/main.swift")) == nil)
        #expect(Rules.kind(of: URL(fileURLWithPath: "/x/data.json")) == nil)
    }

    @Test func typeScriptIsNotVideo() throws {
        let scratch = try Scratch()
        let file = try scratch.write("app.ts", String(repeating: "export const x = 1;\n", count: 40))
        #expect(Rules.kind(of: file) == nil)
        var stream = Data(count: 188 * 4)
        for packet in 0..<4 { stream[packet * 188] = 0x47 }
        #expect(Rules.kind(of: try scratch.write("clip.ts", data: stream)) == .video)
    }

    @Test func foldersSkipped() {
        let home = "/home/someone"
        let skip = { (path: String) in Rules.skipReason(folder: URL(fileURLWithPath: path), home: home, excluded: [home + "/Old"]) }
        #expect(skip(home + "/.ssh") != nil)
        #expect(skip(home + "/Library") != nil)
        #expect(skip(home + "/Music") == "~/Music")
        #expect(skip(home + "/Movies/TV") == "~/Movies/TV")
        #expect(skip(home + "/Movies") == nil)
        #expect(skip(home + "/Documents/Movies/TV") == nil)
        #expect(skip(home + "/Code/app/node_modules") != nil)
        #expect(skip(home + "/Media/cache.noindex") != nil)
        #expect(skip(home + "/Old/2019") != nil)
        #expect(skip(home + "/Documents/Library") == nil)
        #expect(skip(home + "/Oldies") == nil)
        #expect(skip(home + "/Documents") == nil)
    }

    @Test func codeProjectsOnlyGiveScreenshots() {
        #expect(Rules.isProject(["README.md", "Package.swift", "Sources"]))
        #expect(Rules.isProject(["App.xcodeproj"]))
        #expect(!Rules.isProject(["合同.pdf", "notes.md"]))
        let inProject = { (name: String) in Rules.classify(URL(fileURLWithPath: "/p/" + name), inProject: true) }
        #expect(inProject("README.md") == .skip("in a code project"))
        #expect(inProject("Screenshot 2026-10-01 at 10.00.00.png") == .index(.screenshot))
    }

    @Test func notesKeptInGitAreNotACodeProject() {
        // An Obsidian vault, a Logseq graph, a folder of notes: git only keeps their history.
        #expect(!Rules.isProject([".git", ".obsidian", "日记", "附件", "想法.md"]))
        #expect(!Rules.isProject([".git", ".gitignore", "logseq", "pages", "journals", "assets"]))
        #expect(!Rules.isProject([".git", "周报.md", "读书.MD", "旅行.markdown", "日记"]))
        // Pictures, PDFs and canvases beside the notes don't make it code, however many.
        #expect(!Rules.isProject([".git", "a.md", "b.md", "c.md", "1.png", "2.png", "3.png", "4.pdf", "图.canvas"]))
        // A notes app's folder is notes whatever else is in it.
        #expect(!Rules.isProject([".obsidian", "requirements.txt", "想法.md"]))
        // A code project still is one: another marker, a bundle, a source, config or build file, or too few notes.
        #expect(Rules.isProject([".git", "package.json", "a.md", "b.md", "c.md"]))
        #expect(Rules.isProject([".git", "App.xcodeproj", "a.md", "b.md", "c.md"]))
        #expect(Rules.isProject([".git", "main.c", "a.md", "b.md", "c.md"]))
        #expect(Rules.isProject([".git", "index.ts", "a.md", "b.md", "c.md"]))
        #expect(Rules.isProject([".git", "Foo.sln", "src", "README.md", "CHANGELOG.md", "CONTRIBUTING.md"]))
        #expect(Rules.isProject([".git", "docker-compose.yml", "services", "README.md", "CHANGELOG.md", "SECURITY.md"]))
        #expect(Rules.isProject([".git", "Makefile", "src", "README.md", "CHANGELOG.md", "CONTRIBUTING.md"]))
        #expect(Rules.isProject([".git", "README.md", "CHANGELOG.md", "LICENSE", "src"]))
        #expect(Rules.isProject([".git", "logseq", "README.md", "src"]))
        #expect(Rules.isProject([".git"]))
        #expect(!Rules.isProject(["想法.md"]))
    }

    @Test func aVaultInGitIsWalkedForItsNotes() throws {
        let scratch = try Scratch()
        try scratch.write("笔记/.git/HEAD", "ref: refs/heads/main\n")
        try scratch.write("笔记/.obsidian/app.json", "{}")
        try scratch.write("笔记/想法.md", "# 想法")
        try scratch.write("笔记/日记/2026-11-01.md", "今天")
        // A code repo kept inside the vault is still one.
        try scratch.write("笔记/工具/.git/HEAD", "ref: refs/heads/main\n")
        try scratch.write("笔记/工具/Makefile", "all:\n")
        try scratch.write("笔记/工具/README.md", "# tool")
        // A code repo beside it is too.
        try scratch.write("app/.git/HEAD", "ref: refs/heads/main\n")
        try scratch.write("app/Makefile", "all:\n")
        try scratch.write("app/README.md", "# app")
        try scratch.write("app/docs/guide.md", "# guide")
        // A site built from a vault: the project keeps the vault in a subfolder, which is read.
        try scratch.write("site/package.json", "{}")
        try scratch.write("site/README.md", "# site")
        try scratch.write("site/content/.obsidian/app.json", "{}")
        try scratch.write("site/content/首页.md", "# 首页")
        let crawler = Crawler(home: scratch.path)
        let relative = { (files: [FoundFile]) in Set(files.map { String($0.path.dropFirst(scratch.path.count + 1)) }) }
        #expect(relative(crawler.walk([scratch.path]).files) == ["笔记/想法.md", "笔记/日记/2026-11-01.md", "site/content/首页.md"])
        // What FSEvents reports goes by the same rules: files, a folder, and the vault as the folder chosen.
        let changed = ["笔记/日记/2026-11-01.md", "笔记/工具/README.md", "app/docs/guide.md", "site/README.md", "site/content/首页.md"]
        #expect(relative(crawler.walk(changed.map { scratch.path + "/" + $0 }, under: scratch.path).files)
                == ["笔记/日记/2026-11-01.md", "site/content/首页.md"])
        #expect(relative(crawler.walk([scratch.path + "/笔记/日记"], under: scratch.path).files) == ["笔记/日记/2026-11-01.md"])
        #expect(crawler.walk([scratch.path + "/笔记/想法.md"], under: scratch.path + "/笔记").files.count == 1)
    }
}
