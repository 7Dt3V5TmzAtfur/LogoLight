import Foundation
import LogoLightCore

/// The repository's root: this file is three directories down.
private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

/// The JSON object in a file of the repository, or `nil` with why on the console.
private func jsonObject(at path: String) -> [String: Any]? {
    guard let data = try? Data(contentsOf: root.appendingPathComponent(path)),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        print("    (couldn't read \(path) as a JSON object)")
        return nil
    }
    return object
}

/// Runs `program` with these arguments and that environment, and returns its exit status, standard
/// output and standard error. `input`, when it's given, is written to its standard input.
private func run(_ program: String, _ arguments: [String], environment: [String: String], input: String? = nil) -> (status: Int32, output: String, error: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: program)
    process.arguments = arguments
    process.environment = environment
    let output = Pipe(), error = Pipe()
    process.standardOutput = output
    process.standardError = error
    let stdIn = input.map { _ in Pipe() }
    if let stdIn { process.standardInput = stdIn }
    let ended = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in ended.signal() }
    do { try process.run() } catch { return (-1, "", "\(error)") }
    if let input, let stdIn {
        stdIn.fileHandleForWriting.write(Data(input.utf8))
        try? stdIn.fileHandleForWriting.close()
    }
    let out = output.fileHandleForReading.readDataToEndOfFile()
    let err = error.fileHandleForReading.readDataToEndOfFile()
    ended.wait()
    return (process.terminationStatus, String(decoding: out, as: UTF8.self), String(decoding: err, as: UTF8.self))
}

/// A directory holding a LogoLight that only writes what it was called with to the file `CAPTURE`
/// names, as the real one is called with `--signal`.
private struct StandInApp {
    let directory: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("logolight-plugin-tests-\(getpid())")
        let binary = directory.appendingPathComponent("LogoLight.app/Contents/MacOS/LogoLight")
        try FileManager.default.createDirectory(at: binary.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\nprintf '%s\\n' \"$*\" > \"$CAPTURE\"\n".write(to: binary, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
    }

    /// Calls the launcher with these arguments, and returns what the stand-in was called with.
    /// `input`, when it's given, is what Claude Code would put on the hook's standard input.
    @MainActor
    func launcher(_ arguments: [String], app: String, input: String? = nil) -> (status: Int32, calledWith: String, output: String, error: String) {
        let capture = directory.appendingPathComponent("capture.txt")
        try? FileManager.default.removeItem(at: capture)
        let result = run("/bin/sh", arguments, environment: ["LOGOLIGHT_APP": app, "CAPTURE": capture.path], input: input)
        let called = (try? String(contentsOf: capture, encoding: .utf8)) ?? ""
        return (result.status, called.trimmingCharacters(in: .whitespacesAndNewlines), result.output, result.error)
    }

    func remove() { try? FileManager.default.removeItem(at: directory) }
}

/// What a plugin's hooks send: the event, its matcher, and the signal's name.
private typealias Hook = (event: String, matcher: String?, signal: String)

/// The hooks in a ZCode `hooks.json`, each checked to be one runnable call of the launcher.
@MainActor
private func zcodeHooks(_ t: TestHarness, path: String) -> [Hook] {
    guard let file = jsonObject(at: path), let events = file["hooks"] as? [String: Any] else {
        t.expect(false, "\(path) has no hooks object")
        return []
    }
    var hooks: [Hook] = []
    for (event, groups) in events {
        guard let groups = groups as? [[String: Any]] else {
            t.expect(false, "\(event) isn't a list of groups")
            continue
        }
        t.expect(groups.count == 1, "\(event) has \(groups.count) groups")
        for group in groups {
            let calls = group["hooks"] as? [[String: Any]] ?? []
            t.expect(calls.count == 1, "\(event) has \(calls.count) hooks")
            for call in calls {
                // Through sh, so the file needn't be executable wherever ZCode copies the plugin to.
                t.expectEqual(call["type"] as? String, "process")
                t.expectEqual(call["command"] as? String, "/bin/sh")
                t.expectEqual((call["timeoutMs"] as? Int) ?? 0, 2000)
                let args = call["args"] as? [String] ?? []
                t.expect(args.first == "${CLAUDE_PLUGIN_ROOT}/logolight-agent", "\(event): \(args)")
                t.expect(Array(args.suffix(4)) == ["--agent", "zcode", "--session", "${CLAUDE_SESSION_ID}"], "\(event): \(args)")
                if args.count == 6, let signal = args.dropFirst().first { hooks.append((event, group["matcher"] as? String, signal)) }
            }
        }
    }
    return hooks
}

/// The hooks in a Claude Code `hooks.json`, each checked to be one runnable call of the launcher.
@MainActor
private func claudeHooks(_ t: TestHarness, path: String) -> [Hook] {
    guard let file = jsonObject(at: path), let events = file["hooks"] as? [String: Any] else {
        t.expect(false, "\(path) has no hooks object")
        return []
    }
    var hooks: [Hook] = []
    for (event, groups) in events {
        guard let groups = groups as? [[String: Any]] else {
            t.expect(false, "\(event) isn't a list of groups")
            continue
        }
        t.expect(groups.count == 1, "\(event) has \(groups.count) groups")
        for group in groups {
            let calls = group["hooks"] as? [[String: Any]] ?? []
            t.expect(calls.count == 1, "\(event) has \(calls.count) hooks")
            for call in calls {
                // Through sh, so the file needn't be executable wherever Claude Code copies the plugin to.
                t.expectEqual(call["type"] as? String, "command")
                t.expectEqual(call["command"] as? String, "/bin/sh")
                t.expectEqual((call["timeout"] as? Int) ?? 0, 2)
                let args = call["args"] as? [String] ?? []
                t.expect(args.first == "${CLAUDE_PLUGIN_ROOT}/logolight-agent", "\(event): \(args)")
                // Claude Code puts the session in the event's JSON on the hook's input, so the hooks don't name it.
                t.expect(Array(args.suffix(2)) == ["--agent", "claude"], "\(event): \(args)")
                if args.count == 4, let signal = args.dropFirst().first { hooks.append((event, group["matcher"] as? String, signal)) }
            }
        }
    }
    return hooks
}

/// The marketing version `scripts/build-app.sh` builds unless `VERSION` is set.
private func appVersion() -> String? {
    guard let script = try? String(contentsOf: root.appendingPathComponent("scripts/build-app.sh"), encoding: .utf8) else { return nil }
    guard let range = script.range(of: #"VERSION="\$\{VERSION:-[0-9.]+\}""#, options: .regularExpression) else { return nil }
    return String(String(script[range]).dropFirst("VERSION=\"${VERSION:-".count).dropLast(2))
}

@MainActor
func pluginTests(_ t: TestHarness) async {
    print("\nPlugins for AI agents")

    let manifest = jsonObject(at: "plugins/zcode/logolight/.zcode-plugin/plugin.json")
    let plugin = "plugins/zcode/logolight"
    let claude = "plugins/claude/logolight"
    let claudeManifest = jsonObject(at: "\(claude)/.claude-plugin/plugin.json")

    t.test("the ZCode plugin is laid out as ZCode wants") {
        guard let manifest else { return t.expect(false, "no manifest") }
        // A plugin is known by its name, which has to be its directory's.
        t.expectEqual(manifest["name"] as? String, "logolight")
        let directory = root.appendingPathComponent(plugin)
        t.expect(FileManager.default.fileExists(atPath: directory.path), "the plugin's directory is named after it")
        t.expectEqual(directory.lastPathComponent, manifest["name"] as? String)
        t.expectEqual((manifest["version"] as? String)?.isEmpty, false)
        t.expectEqual(((manifest["author"] as? [String: Any])?["name"] as? String)?.isEmpty, false)
        // ZCode loads a plugin's hooks/hooks.json by itself. The manifest only names a hooks file
        // elsewhere: naming this one again is a warning in ZCode ("Duplicate plugin hooks file ignored").
        t.expect(manifest["hooks"] == nil, "the manifest names the hooks file again")
        t.expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("hooks/hooks.json").path))
    }

    t.test("ZCode's hooks send the signals the README's table says, each by one call of the launcher") {
        let hooks = zcodeHooks(t, path: "\(plugin)/hooks/hooks.json").sorted { $0.event < $1.event }
        t.expectEqual(hooks.map(\.event), ["PermissionRequest", "PostToolUse", "PostToolUseFailure", "PreToolUse", "Stop", "UserPromptSubmit"])
        t.expectEqual(hooks.map(\.signal), ["waiting", "working", "working", "waiting", "done", "working"])
        t.expectEqual(hooks.first { $0.event == "PreToolUse" }?.matcher, "^(AskUserQuestion|ExitPlanMode)$")
        t.expect(hooks.filter { $0.event != "PreToolUse" }.allSatisfy { $0.matcher == nil })
        // Every name sent is one LogoLight knows.
        t.expect(hooks.allSatisfy { AgentSignal(named: $0.signal) != nil })
    }

    t.test("the local marketplace lists the plugin with the app's version") {
        guard let market = jsonObject(at: "plugins/zcode/marketplace.json"),
              let plugins = market["plugins"] as? [[String: Any]], let entry = plugins.first else {
            return t.expect(false, "no marketplace entry")
        }
        t.expectEqual(plugins.count, 1)
        t.expectEqual((market["name"] as? String)?.isEmpty, false)
        t.expectEqual(entry["name"] as? String, manifest?["name"] as? String)
        t.expectEqual(entry["source"] as? String, "./logolight")
        t.expectEqual(entry["category"] as? String, "utilities")
        // ZCode offers an update when the version rises: the plugins move with each release.
        let version = appVersion()
        t.expectEqual(entry["version"] as? String, version)
        t.expectEqual(manifest?["version"] as? String, version)
        t.expectEqual((jsonObject(at: "plugins/pi/package.json")?["version"] as? String), version)
    }

    t.test("the pi package points at its extension") {
        guard let package = jsonObject(at: "plugins/pi/package.json"),
              let pi = package["pi"] as? [String: Any], let extensions = pi["extensions"] as? [String] else {
            return t.expect(false, "no pi.extensions")
        }
        t.expectEqual(extensions, ["./extensions/logolight.ts"])
        t.expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("plugins/pi/extensions/logolight.ts").path))
    }

    t.test("the Claude plugin is laid out as Claude Code wants") {
        guard let claudeManifest else { return t.expect(false, "no manifest") }
        t.expectEqual(claudeManifest["name"] as? String, "logolight")
        let directory = root.appendingPathComponent(claude)
        t.expectEqual(directory.lastPathComponent, claudeManifest["name"] as? String)
        t.expectEqual((claudeManifest["version"] as? String)?.isEmpty, false)
        t.expectEqual(((claudeManifest["author"] as? [String: Any])?["name"] as? String)?.isEmpty, false)
        // Claude Code loads a plugin's hooks/hooks.json by itself.
        t.expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("hooks/hooks.json").path))
    }

    t.test("Claude Code's hooks send the signals the README's table says, each by one call of the launcher") {
        let hooks = claudeHooks(t, path: "\(claude)/hooks/hooks.json").sorted { $0.event < $1.event }
        t.expectEqual(hooks.map(\.event), ["Interrupt", "Notification", "PermissionRequest", "PostToolUse", "PostToolUseFailure", "PreToolUse", "SessionEnd", "Stop", "UserPromptSubmit"])
        t.expectEqual(hooks.map(\.signal), ["done", "waiting", "waiting", "working", "working", "waiting", "gone", "done", "working"])
        t.expectEqual(hooks.first { $0.event == "PreToolUse" }?.matcher, "AskUserQuestion|ExitPlanMode")
        t.expectEqual(hooks.first { $0.event == "Notification" }?.matcher,
                      "permission_prompt|elicitation_dialog|elicitation_url_dialog|agent_needs_input")
        t.expect(hooks.filter { $0.event != "PreToolUse" && $0.event != "Notification" }.allSatisfy { $0.matcher == nil })
        // Every name sent is one LogoLight knows.
        t.expect(hooks.allSatisfy { AgentSignal(named: $0.signal) != nil })
    }

    t.test("the Claude marketplace lists the plugin with the app's version") {
        guard let market = jsonObject(at: "plugins/claude/.claude-plugin/marketplace.json"),
              let plugins = market["plugins"] as? [[String: Any]], let entry = plugins.first else {
            return t.expect(false, "no marketplace entry")
        }
        t.expectEqual(plugins.count, 1)
        t.expectEqual((market["name"] as? String)?.isEmpty, false)
        t.expectEqual(((market["owner"] as? [String: Any])?["name"] as? String)?.isEmpty, false)
        t.expectEqual(entry["name"] as? String, "logolight")
        t.expectEqual(entry["source"] as? String, "./logolight")
        // The plugins move with each release.
        let version = appVersion()
        t.expectEqual(entry["version"] as? String, version)
        t.expectEqual(claudeManifest?["version"] as? String, version)
    }

    t.test("the launcher hands its arguments on to LogoLight, wherever LOGOLIGHT_APP says it is") {
        let standIn = try StandInApp()
        defer { standIn.remove() }
        let launcher = root.appendingPathComponent("\(plugin)/logolight-agent").path
        let called = standIn.launcher([launcher, "working", "--agent", "zcode", "--session", "sess_1"], app: standIn.directory.appendingPathComponent("LogoLight.app").path)
        t.expectEqual(called.status, 0)
        t.expectEqual(called.calledWith, "--signal working --agent zcode --session sess_1")
        t.expect(called.output + called.error == "", "nothing to spoil an agent's output")
        // A path with spaces, and a session that names itself.
        let spaced = standIn.directory.appendingPathComponent("My Apps/LogoLight.app").path
        try FileManager.default.createDirectory(at: URL(fileURLWithPath: spaced + "/Contents/MacOS"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: standIn.directory.appendingPathComponent("LogoLight.app/Contents/MacOS/LogoLight"),
                                         to: URL(fileURLWithPath: spaced + "/Contents/MacOS/LogoLight"))
        let gone = standIn.launcher([launcher, "gone", "--agent", "pi"], app: spaced)
        t.expectEqual(gone.calledWith, "--signal gone --agent pi")
    }

    t.test("the launcher is quiet and exits with 0 where LogoLight isn't, and can be run as it is") {
        let standIn = try StandInApp()
        defer { standIn.remove() }
        let launcher = root.appendingPathComponent("\(plugin)/logolight-agent").path
        let missing = standIn.launcher([launcher, "done"], app: standIn.directory.appendingPathComponent("Elsewhere.app").path)
        t.expect(missing.status == 0, "an agent's hook mustn't fail for it")
        t.expect(missing.calledWith == "", "nothing was called")
        // Standard error isn't a terminal here, as it isn't under a hook.
        t.expectEqual(missing.output + missing.error, "")
        t.expect(FileManager.default.isExecutableFile(atPath: launcher))
    }

    t.test("the Claude launcher takes the session from the hook's JSON on its input") {
        let standIn = try StandInApp()
        defer { standIn.remove() }
        let launcher = root.appendingPathComponent("\(claude)/logolight-agent").path
        let app = standIn.directory.appendingPathComponent("LogoLight.app").path
        let stop = #"{"session_id":"sess_abc","transcript_path":"/Users/x/.claude/projects/p/1.jsonl","cwd":"/Users/x","hook_event_name":"Stop"}"#
        let done = standIn.launcher([launcher, "done", "--agent", "claude"], app: app, input: stop)
        t.expectEqual(done.status, 0)
        t.expectEqual(done.calledWith, "--signal done --agent claude --session sess_abc")
        // A session named by the arguments wins, as by hand in a terminal.
        let named = standIn.launcher([launcher, "waiting", "--agent", "claude", "--session", "hand"], app: app, input: stop)
        t.expectEqual(named.calledWith, "--signal waiting --agent claude --session hand")
        // An event without a session, where LogoLight isn't: nothing is called, and nothing is said.
        let ended = standIn.launcher([launcher, "gone", "--agent", "claude"],
                                     app: standIn.directory.appendingPathComponent("Elsewhere.app").path,
                                     input: #"{"hook_event_name":"SessionEnd","reason":"other"}"#)
        t.expectEqual(ended.status, 0)
        t.expect(ended.calledWith == "", "nothing was called")
        t.expectEqual(ended.output + ended.error, "")
        t.expect(FileManager.default.isExecutableFile(atPath: launcher))
    }
}
