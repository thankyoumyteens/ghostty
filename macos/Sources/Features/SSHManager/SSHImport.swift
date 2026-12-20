import Foundation

enum SSHImport {
    private static func run(_ executable: String, _ args: [String]) throws -> String {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: executable)
        task.arguments = args
        task.environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8"]
        let pipe = Pipe()
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        try task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else {
            throw SSHError.unreadable
        }
        return text
    }

    static func openSSH(_ file: String = NSHomeDirectory() + "/.ssh/config") throws -> SSHLibrary {
        var aliases = [String]()
        var lines = [String]()
        let base = (file as NSString).deletingLastPathComponent
        var count = 0
        func expand(_ path: String, _ depth: Int) throws {
            count += 1
            guard depth < 16, count < 512 else { throw SSHError.invalid }
            let source = try String(contentsOfFile: path, encoding: .utf8)
            for raw in source.components(separatedBy: .newlines) {
                let parts = raw.split(maxSplits: 1, whereSeparator: { $0.isWhitespace || $0 == "=" })
                guard parts.count == 2 else { continue }
                let keyword = parts[0].lowercased()
                let value = parts[1].drop(while: { $0.isWhitespace || $0 == "=" })
                let words =
                    value.split(separator: "#").first?.split(whereSeparator: \.isWhitespace).map {
                        String($0).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                    } ?? []
                switch keyword {
                case "include":
                    for word in words {
                        let full = (word as NSString).expandingTildeInPath
                        var paths = glob_t()
                        defer { globfree(&paths) }
                        if glob(full.hasPrefix("/") ? full : base + "/" + full, 0, nil, &paths) == 0 {
                            for i in 0..<Int(paths.gl_matchc) {
                                try expand(String(cString: paths.gl_pathv[i]!), depth + 1)
                            }
                        }
                    }
                case "match": lines.append("Host !*")
                case "host":
                    for word in words
                    where SSHProfile(name: word, host: word).valid && !aliases.contains(word) {
                        aliases.append(word)
                    }
                    lines.append(raw)
                case "user", "hostname", "port", "identityfile", "proxyjump": lines.append(raw)
                default: continue
                }
            }
        }
        try expand(file, 0)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: dir) }
        let config = dir.appendingPathComponent("config")
        try lines.joined(separator: "\n").write(to: config, atomically: true, encoding: .utf8)
        var data = SSHLibrary()
        for alias in aliases {
            let result = try run("/usr/bin/ssh", ["-G", "-F", config.path, "--", alias])
            var fields = [String: String]()
            for line in result.split(separator: "\n") {
                let parts = line.split(separator: " ", maxSplits: 1)
                if parts.count == 2 {
                    if fields[String(parts[0])] == nil { fields[String(parts[0])] = String(parts[1]) }
                }
            }
            var profile = SSHProfile(
                name: alias, host: fields["hostname"] ?? alias, port: Int(fields["port"] ?? "") ?? 22,
                user: fields["user"] ?? "", alias: alias, inherit: true)
            if let key = fields["identityfile"], key != "none",
                lines.contains(where: { $0.lowercased().contains("identityfile") && $0.contains(key) }) {
                profile.key = key
            }
            if let jump = fields["proxyjump"], jump != "none" { profile.jump = jump }
            if profile.valid { data.profiles.append(profile) }
        }
        return data
    }

    static func tabby(_ path: String? = nil, sshConfig: String = NSHomeDirectory() + "/.ssh/config") throws -> SSHLibrary {
        let support = NSHomeDirectory() + "/Library/Application Support/"
        guard
            let file = path
                ?? ["tabby/config.yaml", "Tabby/config.yaml", "terminus/config.yaml"].map({ support + $0 })
                .first(where: FileManager.default.fileExists(atPath:))
        else { throw SSHError.unreadable }
        // System Psych handles YAML quoting and nested structures. Only allowlisted fields cross the pipe.
        let script = #"""
            require 'yaml'
            require 'json'
            data = YAML.safe_load(File.read(ARGV.fetch(0)))
            groups = Array(data['groups']).select{|g| g.is_a?(Hash)}.map{|g| [g['id'],g]}.to_h
            rows = []
            Array(data.fetch('profiles')).each do |p|
              next unless p['type'] == 'ssh'
              o = p['options'] || {}
              key = Array(o['privateKeys']).first
              key = key['file'] if key.is_a?(Hash)
              key = '' unless key.is_a?(String) && key.start_with?('/', '~/', 'file:///')
              group = p['group']
              names = []
              20.times do
                break unless group
                g = groups[group]
                names.unshift((g ? g['name'] : group).to_s.gsub('/', '-'))
                group = g && (g['parent'] || g['group'])
              end
              rows << [p['name'],o['host'],o['port'] || 22,o['user'],key,names.join('/')].map(&:to_s)
            end
            puts JSON.generate(rows)
            """#
        let result = try run("/usr/bin/ruby", ["--disable-gems", "-e", script, file])
        let rows = try JSONDecoder().decode([[String]].self, from: Data(result.utf8))
        // Pass the original Host token to ssh so options such as ServerAliveInterval
        // stay live. Never select an alias by IP alone or replace a Tabby identity.
        let aliases = (try? openSSH(sshConfig))?.profiles ?? []
        var data = SSHLibrary()
        for row in rows where row.count == 6 {
            var key = row[4]
            if key.hasPrefix("file:///") {
                guard let url = URL(string: key), url.isFileURL, url.host?.isEmpty != false,
                    url.query == nil, url.fragment == nil else { throw SSHError.invalid }
                key = url.path
            }
            var p = SSHProfile(
                name: row[0].isEmpty ? row[1] : row[0], host: row[1], port: Int(row[2]) ?? 0, user: row[3],
                group: row[5], key: key)
            if p.valid {
                if let match = aliases.first(where: {
                    $0.alias == p.name && $0.host.lowercased() == p.host.lowercased()
                        && $0.port == p.port && $0.user == p.user
                        && ($0.key as NSString).expandingTildeInPath == (p.key as NSString).expandingTildeInPath
                }) {
                    p.alias = match.alias
                }
                data.ensure(p.group)
                data.profiles.append(p)
            }
        }
        return try data.checked()
    }
}
