import Foundation

func sshText(_ english: String, _ chinese: String) -> String {
    Locale.preferredLanguages.first?.hasPrefix("zh") == true ? chinese : english
}

enum SSHError: Error { case invalid, version, unreadable }

struct SSHProfile: Codable, Identifiable, Equatable {
    enum Auth: String, Codable, CaseIterable { case automatic, key, agent, password }
    var id = UUID()
    var name = ""
    var host = ""
    var port = 22
    var user = ""
    var group = ""
    var auth = Auth.automatic
    var key = ""
    var alias = ""
    var jump = ""
    var notes = ""
    var favorite = false
    var color = 0
    var inherit = true

    var destination: String { alias.isEmpty ? host : alias }
    var address: String { (user.isEmpty ? "" : user + "@") + (host.isEmpty ? alias : host) }
    var fingerprint: String { "\(destination.lowercased())|\(port)|\(user)" }
    var valid: Bool {
        func token(_ value: String) -> Bool {
            !value.hasPrefix("-")
                && value.range(of: #"[^a-zA-Z0-9_.:\[\]%-]"#, options: .regularExpression) == nil
        }
        return !name.trimmingCharacters(in: .whitespaces).isEmpty && !destination.isEmpty && token(host)
            && token(alias) && token(user) && !user.contains(":") && (1...65535).contains(port)
            && (jump.isEmpty
                || jump.split(separator: ",", omittingEmptySubsequences: false).allSatisfy {
                    $0.range(
                        of:
                            #"^(?:[a-zA-Z0-9_][a-zA-Z0-9_.-]*@)?(?:[a-zA-Z0-9_][a-zA-Z0-9_.-]*|\[[a-fA-F0-9:]+\])(?::[0-9]{1,5})?$"#,
                        options: .regularExpression) != nil
                })
            && (key.isEmpty || key.hasPrefix("/") || key.hasPrefix("~/"))
            && (auth != .key || !key.isEmpty) && (0...6).contains(color)
            && [name, host, alias, user, jump, key, notes, group].allSatisfy {
                $0.count <= 4096 && $0.rangeOfCharacter(from: .controlCharacters) == nil
                    && !$0.contains("PRIVATE KEY-----")
            }
    }

    func matches(_ query: String) -> Bool {
        let fields = [name, host, alias, user, group, notes].map { $0.lowercased() }
        return query.lowercased().split(separator: " ").allSatisfy { term in
            fields.contains { field in
                var rest = field[...]
                for c in term {
                    guard let index = rest.firstIndex(of: c) else { return false }
                    rest = rest[rest.index(after: index)...]
                }
                return true
            }
        }
    }
}

enum SSHCommandBuilder {
    static func arguments(_ p: SSHProfile) throws -> [String] {
        guard p.valid else { throw SSHError.invalid }
        var args = ["/usr/bin/ssh"]
        if !p.inherit || p.alias.isEmpty {
            args += ["-p", String(p.port)]
            if !p.user.isEmpty { args += ["-l", p.user] }
            if !p.jump.isEmpty { args += ["-J", p.jump] }
            if !p.key.isEmpty && p.auth != .agent && p.auth != .password {
                args += ["-i", (p.key as NSString).expandingTildeInPath]
            }
        }
        switch p.auth {
        case .automatic: break
        case .key: args += ["-o", "IdentitiesOnly=yes", "-o", "PreferredAuthentications=publickey"]
        case .agent: args += ["-o", "PreferredAuthentications=publickey", "-o", "IdentityFile=none"]
        case .password: args += ["-o", "PreferredAuthentications=keyboard-interactive,password"]
        }
        return args + ["--", p.destination]
    }

    static func command(_ p: SSHProfile) throws -> String {
        quote(try arguments(p))
    }

    static func sessionCommand(_ p: SSHProfile) throws -> String {
        let prompt = sshText(
            "SSH disconnected. Press any key to reconnect, Cmd+W to close.",
            "SSH 连接已断开。按任意键重新连接，按 ⌘W 关闭。")
        let reconnecting = sshText(
            "Reconnecting to \(p.destination)…", "正在重新连接 \(p.destination)…")
        // Probe inside the allocated PTY so password and MFA connections only
        // authenticate once. Start the user's login shell with the chosen TERM.
        let remote = quote(["sh", "-c", #"""
            if infocmp xterm-ghostty >/dev/null 2>&1; then
                export TERM=xterm-ghostty
            else
                export TERM=xterm-256color
            fi
            exec "${SHELL:-/bin/sh}" -l
            """#])
        // Keep the terminal child alive between attempts. Pass the SSH argv
        // separately so neither the profile nor the prompt becomes shell code.
        let script = #"""
            prompt_text=$1
            remote=$2
            reconnect_text=$3
            client=$4
            shift 4
            while true; do
                # Respect custom terminals, configured commands and non-PTY sessions.
                if [[ $TERM == xterm-ghostty ]] &&
                    settings=$("$client" -G "$@" 2>/dev/null) &&
                    ! print -r -- "$settings" | /usr/bin/grep -Eq '^(remotecommand |requesttty (no|false)$|sessiontype (none|subsystem)$|stdinnull yes$)'; then
                    TERM=xterm-256color "$client" -t "$@" "$remote"
                else
                    "$client" "$@"
                fi
                printf '\n%s\n' "$prompt_text"
                read -rsk1 || exit 0
                printf '%s\n' "$reconnect_text"
                # Consume the rest of a function key or pasted input locally.
                while read -rsk1 -t0; do :; done
            done
            """#
        let launcher = ["/bin/zsh", "-f", "-c", script, "ghostty-ssh", prompt, remote, reconnecting]
        return quote(launcher + (try arguments(p)))
    }

    private static func quote(_ args: [String]) -> String {
        args.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(
            separator: " ")
    }
}

struct SSHLibrary: Codable, Equatable {
    var version = 1
    var profiles = [SSHProfile]()
    var groups = [String]()
    var recent = [UUID]()

    static func parent(_ path: String) -> String {
        path.split(separator: "/").dropLast().joined(separator: "/")
    }

    mutating func ensure(_ path: String) {
        var current = ""
        for part in path.split(separator: "/") {
            current = current.isEmpty ? String(part) : current + "/" + part
            if !groups.contains(current) { groups.append(current) }
        }
    }

    mutating func moveGroup(_ path: String, to target: String, deleteContents: Bool = false) throws {
        guard groups.contains(path), !groups.contains(target), !target.hasPrefix(path + "/") else {
            throw SSHError.invalid
        }
        func inside(_ value: String) -> Bool { value == path || value.hasPrefix(path + "/") }
        if target.isEmpty {
            groups.removeAll(where: inside)
            if deleteContents { profiles.removeAll { inside($0.group) } }
        } else {
            ensure(Self.parent(target))
            groups = groups.map { inside($0) ? target + $0.dropFirst(path.count) : $0 }
        }
        for i in profiles.indices where inside(profiles[i].group) {
            profiles[i].group = target.isEmpty ? "" : target + profiles[i].group.dropFirst(path.count)
        }
        recent.removeAll { id in !profiles.contains { $0.id == id } }
    }

    mutating func merge(_ incoming: SSHLibrary, selected: Set<UUID>, replace: Bool) {
        if incoming.profiles.allSatisfy({ selected.contains($0.id) }) {
            for group in incoming.groups { ensure(group) }
        }
        for var p in incoming.profiles where selected.contains(p.id) && p.valid {
            ensure(p.group)
            let oldID = p.id
            if let i = profiles.firstIndex(where: { $0.id == p.id || $0.fingerprint == p.fingerprint }) {
                guard replace else { continue }
                p.id = profiles[i].id
                profiles[i] = p
            } else {
                profiles.append(p)
            }
            if incoming.recent.contains(oldID) && !recent.contains(p.id) { recent.append(p.id) }
        }
        recent = Array(recent.prefix(12))
    }

    func checked() throws -> Self {
        guard version == 1 else { throw SSHError.version }
        let ids = Set(profiles.map(\.id))
        let paths = Set(groups)
        guard ids.count == profiles.count, paths.count == groups.count,
            Set(recent).count == recent.count, Set(recent).isSubset(of: ids),
            groups.allSatisfy({ path in
                !path.isEmpty && !path.hasPrefix("#") && !path.contains("PRIVATE KEY-----")
                    && path.rangeOfCharacter(from: .controlCharacters) == nil && path.count <= 512
                    && !path.contains("//") && !path.hasPrefix("/")
                    && !path.hasSuffix("/") && path.split(separator: "/").count <= 20
                    && (Self.parent(path).isEmpty || paths.contains(Self.parent(path)))
            }),
            profiles.allSatisfy({ $0.valid && ($0.group.isEmpty || paths.contains($0.group)) })
        else { throw SSHError.invalid }
        return self
    }
}
