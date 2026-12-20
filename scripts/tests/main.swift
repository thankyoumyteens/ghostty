import Foundation

func test() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let disk = SSHStorage(url: dir.appendingPathComponent("profiles.json"))
    var data = SSHLibrary()
    let profile = SSHProfile(
        name: "Local", host: "127.0.0.1", port: 1, user: "tester", group: "Dev/Web", key: "/tmp/a'b",
        jump: "a@jump:22", notes: "build host", favorite: true)
    precondition(profile.matches("dvwb") && profile.matches("bld") && profile.matches("127 tester"))
    let args = try SSHCommandBuilder.arguments(profile)
    precondition(
        args == ["/usr/bin/ssh", "-p", "1", "-l", "tester", "-J", "a@jump:22", "-i", "/tmp/a'b", "--", "127.0.0.1"])
    let command = try SSHCommandBuilder.command(profile)
    precondition(command.contains("'\\''"))
    for bad in ["-oProxyCommand=x", "x y", "$(echo test)", "user:secret@host", "x\n"] {
        precondition(!SSHProfile(name: "test", host: bad).valid)
    }
    for auth in [SSHProfile.Auth.agent, .password, .key] {
        var modified = profile
        modified.auth = auth
        let flags = try SSHCommandBuilder.arguments(modified)
        precondition(flags.contains("-i") == (auth == .key))
        precondition(flags.contains("-o"))
    }
    for port in [-1, 0, 65536] {
        precondition(!SSHProfile(name: "test", host: "localhost", port: port).valid)
    }
    precondition(!SSHProfile(name: "test", host: "localhost", jump: "user:password@jump").valid)
    data.ensure(profile.group)
    data.profiles = [profile]
    data.recent = [profile.id]
    try disk.save(data)
    let first = try disk.load()
    precondition(first.0 == data && !first.1)
    try data.moveGroup("Dev", to: "Test")
    precondition(data.profiles.first?.group == "Test/Web")
    try disk.save(data)
    try Data("broken".utf8).write(to: disk.url)
    let backup = try disk.load()
    precondition(backup.1 && backup.0 == first.0)
    try disk.save(data)
    try Data(#"{"version":99}"#.utf8).write(to: disk.url)
    do {
        _ = try disk.load()
        fatalError("version")
    } catch SSHError.version {}
    try data.moveGroup("Test", to: "")
    precondition(data.profiles.first?.group == "")
    let config = dir.appendingPathComponent("config")
    try "Include *.conf\nHost *\n User tester\n Port 2022\nMatch exec \"false\"\n User ignored\n".write(
        to: config, atomically: true, encoding: .utf8)
    try
        "Host test-a test-b\n HostName 127.0.0.1\n IdentityFile ~/.ssh/test\n ProxyJump jump\nHost test-*\n Port 2222\n"
        .write(to: dir.appendingPathComponent("a.conf"), atomically: true, encoding: .utf8)
    let imported = try SSHImport.openSSH(config.path)
    precondition(imported.profiles.count == 2)
    for p in imported.profiles {
        precondition(
            p.inherit && p.user == "tester" && p.port == 2222 && p.jump == "jump" && p.key == "~/.ssh/test")
        let alias = try SSHCommandBuilder.arguments(p)
        precondition(alias == ["/usr/bin/ssh", "--", p.alias])
    }
    let yaml = """
        groups:
          - id: g
            name: Test
        profiles:
          - type: ssh
            name: Local
            group: g
            options:
              host: 127.0.0.1
              port: 2222
              user: tester
              password: ignored-field
              privateKeys:
                - file: /tmp/test
        """
    try yaml.write(to: config, atomically: true, encoding: .utf8)
    let sshConfig = dir.appendingPathComponent("ssh-config")
    let tabby = try SSHImport.tabby(config.path, sshConfig: sshConfig.path)
    precondition(tabby.profiles.first?.key == "/tmp/test" && tabby.groups == ["Test"])
    precondition(tabby.profiles[0].alias.isEmpty)
    let hostConfig = """
        Host Local
          HostName 127.0.0.1
          User tester
          Port 2222
          IdentityFile /tmp/test
          ServerAliveInterval 30
          ServerAliveCountMax 6
        """
    for field in ["Local", "127.0.0.1", "tester", "2222", "/tmp/test"] {
        try hostConfig.replacingOccurrences(of: field, with: field + "1")
            .write(to: sshConfig, atomically: true, encoding: .utf8)
        let mismatch = try SSHImport.tabby(config.path, sshConfig: sshConfig.path)
        precondition(mismatch.profiles[0].alias.isEmpty)
    }
    try hostConfig.write(to: sshConfig, atomically: true, encoding: .utf8)
    let linked = try SSHImport.tabby(config.path, sshConfig: sshConfig.path)
    let linkedArgs = try SSHCommandBuilder.arguments(linked.profiles[0])
    precondition(linkedArgs == ["/usr/bin/ssh", "--", "Local"])
    var expected = tabby.profiles[0]
    expected.id = linked.profiles[0].id
    expected.alias = "Local"
    precondition(linked.profiles[0] == expected)
    let uriYaml = yaml.replacingOccurrences(of: "file: /tmp/test", with: "file:///tmp/test%20key%2B1")
    try uriYaml.write(to: config, atomically: true, encoding: .utf8)
    let uriImport = try SSHImport.tabby(config.path, sshConfig: sshConfig.path)
    precondition(uriImport.profiles.first?.key == "/tmp/test key+1")
    let uriArgs = try SSHCommandBuilder.arguments(uriImport.profiles[0])
    precondition(uriArgs.contains("/tmp/test key+1"))
    let json = try JSONEncoder().encode(tabby)
    precondition(!String(decoding: json, as: UTF8.self).contains("ignored-field"))
    for _ in 0..<2 { data.merge(tabby, selected: Set(tabby.profiles.map(\.id)), replace: false) }
    precondition(data.profiles.count == 2)
    var conflict = tabby
    conflict.profiles[0].id = UUID()
    conflict.profiles[0].name = "Renamed"
    data.merge(conflict, selected: [], replace: true)
    precondition(data.profiles.last?.name == "Local")
    data.merge(conflict, selected: [conflict.profiles[0].id], replace: true)
    precondition(data.profiles.count == 2 && data.profiles.last?.name == "Renamed")
    precondition(data.profiles.last?.id == tabby.profiles.first?.id)
    try data.moveGroup("Test", to: "", deleteContents: true)
    precondition(data.profiles.count == 1)
    var invalid = data
    invalid.profiles.append(profile)
    precondition((try? invalid.checked()) == nil)
    let rows = (0..<1000).map { SSHProfile(name: "Server \($0)", host: "node\($0)", group: "Dev/Web") }
    let start = Date()
    let hits = rows.filter { $0.matches("srv999") }
    precondition(hits.count == 1)
    print("1000 profiles, filter ms:", Date().timeIntervalSince(start) * 1000)
    if CommandLine.arguments.contains("--local") {
        print("Tabby count", try SSHImport.tabby().profiles.count)
        print("OpenSSH count", try SSHImport.openSSH().profiles.count)
    }
    print("PASS")
}
do {
    if CommandLine.arguments.contains("--session-command") {
        print(try SSHCommandBuilder.sessionCommand(
            SSHProfile(name: "Local", host: "127.0.0.1", port: 1, key: "/tmp/a'b")))
    } else {
        try test()
    }
} catch {
    print("Test failed", type(of: error))
    exit(1)
}
