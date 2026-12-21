import AppKit

// Run with swift scripts/tests/startup.swift "/Applications/Ghostty Plus.app".
let executable = URL(fileURLWithPath: CommandLine.arguments[1])
    .appendingPathComponent("Contents/MacOS/ghostty")
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: directory) }

func launch(_ arguments: [String]) throws -> Process {
    let process = Process()
    process.executableURL = executable
    process.arguments = ["--window-save-state=never", "--auto-update=off"] + arguments
    var environment = ProcessInfo.processInfo.environment
    environment["LLVM_PROFILE_FILE"] = directory.appendingPathComponent("test.profraw").path
    process.environment = environment
    process.standardError = FileHandle.nullDevice
    try process.run()
    return process
}

func checkStartup() throws -> Bool {
    let marker = directory.appendingPathComponent("local")
    let config = directory.appendingPathComponent("config")
    try "command = /usr/bin/touch \(marker.path)\n".write(to: config, atomically: true, encoding: .utf8)
    let process = try launch(["--config-file=\(config.path)"])
    defer {
        if process.isRunning {
            NSRunningApplication(processIdentifier: process.processIdentifier)?.terminate()
        }
        process.waitUntilExit()
    }
    for _ in 0..<60 {
        Thread.sleep(forTimeInterval: 0.2)
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
        if let window = windows?.first(where: {
            $0[kCGWindowOwnerPID as String] as? Int32 == process.processIdentifier
                && $0[kCGWindowLayer as String] as? Int == 0
        }), let bounds = window[kCGWindowBounds as String] as? [String: CGFloat],
           let width = bounds["Width"], let height = bounds["Height"] {
            print("Startup window", width, "×", height)
            // The former standalone server picker was only 420 points wide.
            guard width > 500 || (NSScreen.main?.visibleFrame.width ?? 0) <= 500 else { continue }
            Thread.sleep(forTimeInterval: 1)
            return process.isRunning && !FileManager.default.fileExists(atPath: marker.path)
        }
    }
    return false
}

let showedWorkspace = try checkStartup()
precondition(showedWorkspace, "Expected a visible window without a local command")
print("Startup without a local terminal PASS")
let marker = directory.appendingPathComponent("explicit")
let command = try launch(["--wait-after-command=false", "-e", "/bin/sh", "-c",
                          "sleep 2; touch \"$1\"", "probe", marker.path])
for _ in 0..<75 where command.isRunning { Thread.sleep(forTimeInterval: 0.2) }
if command.isRunning {
    NSRunningApplication(processIdentifier: command.processIdentifier)?.terminate()
    fatalError("App did not quit after closing the last terminal")
}
precondition(command.terminationStatus == 0 && FileManager.default.fileExists(atPath: marker.path))
print("Explicit command and last-window exit PASS")
