import Combine
import Foundation

struct SSHStorage {
    let url: URL
    var backup: URL { url.appendingPathExtension("bak") }
    static func read(_ file: URL) throws -> SSHLibrary {
        // Decode through the version envelope before migrating any future format.
        struct Header: Decodable { let version: Int }
        let data = try Data(contentsOf: file)
        let decoder = JSONDecoder()
        guard try decoder.decode(Header.self, from: data).version == 1 else { throw SSHError.version }
        return try decoder.decode(SSHLibrary.self, from: data).checked()
    }

    func load() throws -> (SSHLibrary, Bool) {
        if !FileManager.default.fileExists(atPath: url.path)
            && !FileManager.default.fileExists(atPath: backup.path) {
            return (.init(), false)
        }
        do { return (try Self.read(url), false) } catch SSHError.version {
            throw SSHError.version
        } catch { return (try Self.read(backup), true) }
    }

    static func write(_ value: SSHLibrary, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value.checked())
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    func save(_ value: SSHLibrary) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        if FileManager.default.fileExists(atPath: url.path) {
            do {
                let previous = try Self.read(url)
                try Self.write(previous, to: backup)
            } catch SSHError.version { throw SSHError.version } catch is DecodingError {
                try archive()
            } catch SSHError.invalid { try archive() }
        } else if !FileManager.default.fileExists(atPath: backup.path) {
            try Self.write(value, to: backup)
        }
        try Self.write(value, to: url)
    }

    private func archive() throws {
        try FileManager.default.copyItem(at: url, to: url.appendingPathExtension(UUID().uuidString))
    }
}

@MainActor final class SSHStore: ObservableObject {
    static let shared = SSHStore()
    @Published private(set) var library = SSHLibrary()
    @Published var ready = false
    @Published var message = ""
    private let io = DispatchQueue(label: "com.walter.ghostty.ssh.storage", qos: .utility)
    private let disk = SSHStorage(
        url: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.walter.ghostty/SSH/profiles.json"))

    private init() {
        io.async { [disk] in
            do {
                let (data, recovered) = try disk.load()
                DispatchQueue.main.async {
                    self.library = data
                    self.ready = true
                    if recovered { self.message = sshText("Recovered from backup", "已从备份恢复") }
                }
            } catch {
                DispatchQueue.main.async {
                    self.message = sshText("Cannot load SSH data. Editing disabled.", "无法读取 SSH 数据，已禁止写入。")
                }
            }
        }
    }

    func change(_ edit: (inout SSHLibrary) throws -> Void) {
        guard ready else { return }
        do {
            var next = library
            try edit(&next)
            library = try next.checked()
            io.async { [disk, next] in
                do { try disk.save(next) } catch {
                    DispatchQueue.main.async {
                        self.message = sshText("Save failed. Export a copy before quitting.", "保存失败，请退出前导出副本。")
                    }
                }
            }
        } catch { message = sshText("Invalid or duplicate entry", "无效或重复的记录") }
    }
    func flush() { io.sync {} }
}
