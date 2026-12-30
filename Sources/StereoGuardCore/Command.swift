import Foundation

/// Every request the helper accepts. Terminal input is parsed into a Command,
/// and the menu app builds its requests from the same type, so the two cannot drift.
public enum Command: Equatable, Sendable {
    case help
    case version
    case install(stageRoot: String?, change: ConfigurationChange)
    case devices
    case configure(ConfigurationChange)
    case status(json: Bool)
    case pause(minutes: Double?)
    case pauseUntilApp(String)
    case togglePause
    case resume
    case listening
    case meeting
    case useHeadset
    case bluetooth
    case connect(BluetoothTarget)
    case disconnect(BluetoothTarget)
    case toggleConnection(BluetoothTarget)
    case reconnect
    case once
    case testInput
    case uninstall
    case run

    public static let helpText = """
    Stereo Guard — keep Bluetooth playback in stereo

      micguard install [--preferred-input-uid UID] [--stage-root PATH]
      micguard devices
      micguard configure [--preferred-input-uid UID]
                         [--add-fallback-input-uid UID] [--remove-fallback-input-uid UID]
                         [--add-allowed-input-uid UID] [--remove-allowed-input-uid UID]
                         [--add-blocked-input-uid UID] [--remove-blocked-input-uid UID]
                         [--block-bluetooth | --allow-bluetooth]
                         [--block-continuity | --allow-continuity]
                         [--lock-input-volume current|NUMBER | --unlock-input-volume]
                         [--notifications | --no-notifications]
      micguard status [--json]
      micguard pause [--minutes NUMBER | --until-app NAME]
      micguard resume
      micguard toggle-pause
      micguard listening
      micguard meeting
      micguard use-headset
      micguard bluetooth
      micguard connect (--name NAME | --id ID)
      micguard disconnect (--name NAME | --id ID)
      micguard toggle-connection (--name NAME | --id ID)
      micguard reconnect
      micguard once
      micguard test-input       Deliberately selects a Bluetooth headset mic
      micguard uninstall
      micguard version

    --fallback-input-uid, --allow-input-uid, and --blocked-input-uid replace the
    whole list; an empty value clears it.

    First install finds the built-in Mac microphone and blocks Bluetooth headset
    inputs. Device IDs are stored only locally. Run without sudo.
    """

    private static let replaceOptions = ["--fallback-input-uid", "--allow-input-uid", "--blocked-input-uid"]
    private static let editOptions = [
        "--add-fallback-input-uid", "--remove-fallback-input-uid", "--add-allowed-input-uid",
        "--remove-allowed-input-uid", "--add-blocked-input-uid", "--remove-blocked-input-uid",
    ]

    public static func parse(_ arguments: [String]) throws -> Command {
        let name = arguments.first ?? "help"
        var options = Options(Array(arguments.dropFirst()))
        let command: Command
        switch name {
        case "help", "--help": command = .help
        case "version", "--version": command = .version
        case "devices": command = .devices
        case "resume": command = .resume
        case "toggle-pause": command = .togglePause
        case "listening": command = .listening
        case "meeting": command = .meeting
        case "use-headset": command = .useHeadset
        case "bluetooth": command = .bluetooth
        case "reconnect": command = .reconnect
        case "once", "--once": command = .once
        case "test-input": command = .testInput
        case "uninstall": command = .uninstall
        case "run": command = .run
        case "status", "--status":
            try options.read(flags: ["--json"])
            command = .status(json: options.has("--json"))
        case "install":
            try options.read(values: ["--stage-root", "--preferred-input-uid"], lists: ["--blocked-input-uid"])
            command = .install(stageRoot: options.value("--stage-root"), change: ConfigurationChange {
                $0.preferred = options.value("--preferred-input-uid")
                $0.blocked = options.list("--blocked-input-uid")
            })
        case "configure":
            try options.read(values: ["--preferred-input-uid", "--lock-input-volume"], lists: replaceOptions + editOptions,
                             flags: ["--block-bluetooth", "--allow-bluetooth", "--block-continuity", "--allow-continuity",
                                     "--unlock-input-volume", "--notifications", "--no-notifications"])
            let change = try configurationChange(options)
            guard !change.isEmpty else { throw GuardError("Configure needs at least one option. Run 'micguard help'.") }
            command = .configure(change)
        case "pause":
            try options.read(values: ["--minutes", "--until-app"])
            command = try pauseCommand(options)
        case "connect", "disconnect", "toggle-connection":
            try options.read(values: ["--name", "--id"])
            let target = try bluetoothTarget(options, command: name)
            command = name == "connect" ? .connect(target) : name == "disconnect" ? .disconnect(target) : .toggleConnection(target)
        default:
            throw GuardError("Unknown command '\(name)'. Run 'micguard help'.")
        }
        try options.finish()
        return command
    }

    private static func pauseCommand(_ options: Options) throws -> Command {
        if let app = options.value("--until-app") {
            guard options.value("--minutes") == nil else { throw GuardError("Choose either --minutes or --until-app.") }
            guard !app.isEmpty else { throw GuardError("Pause requires a non-empty app name.") }
            return .pauseUntilApp(app)
        }
        guard let raw = options.value("--minutes") else { return .pause(minutes: nil) }
        guard let minutes = Double(raw), minutes.isFinite, minutes > 0, minutes <= 525600 else {
            throw GuardError("Minutes must be a positive number no greater than 525600.")
        }
        return .pause(minutes: minutes)
    }

    private static func bluetoothTarget(_ options: Options, command: String) throws -> BluetoothTarget {
        switch (options.value("--name") ?? "", options.value("--id") ?? "") {
        case ("", let id) where !id.isEmpty: return .id(id)
        case (let name, "") where !name.isEmpty: return .name(name)
        default: throw GuardError("Use '\(command)' with either --name or --id.")
        }
    }

    private static func configurationChange(_ options: Options) throws -> ConfigurationChange {
        func choice(_ on: String, _ off: String) throws -> Bool? {
            switch (options.has(on), options.has(off)) {
            case (true, true): throw GuardError("Choose either \(on) or \(off).")
            case (true, false): return true
            case (false, true): return false
            case (false, false): return nil
            }
        }
        var change = ConfigurationChange()
        change.preferred = options.value("--preferred-input-uid")
        if change.preferred == "" { throw GuardError("The preferred microphone UID cannot be empty.") }
        change.fallbacks = options.list("--fallback-input-uid")
        change.allowed = options.list("--allow-input-uid")
        change.blocked = options.list("--blocked-input-uid")
        change.addFallbacks = options.list("--add-fallback-input-uid") ?? []
        change.removeFallbacks = options.list("--remove-fallback-input-uid") ?? []
        change.addAllowed = options.list("--add-allowed-input-uid") ?? []
        change.removeAllowed = options.list("--remove-allowed-input-uid") ?? []
        change.addBlocked = options.list("--add-blocked-input-uid") ?? []
        change.removeBlocked = options.list("--remove-blocked-input-uid") ?? []
        change.blockBluetooth = try choice("--block-bluetooth", "--allow-bluetooth")
        change.blockContinuity = try choice("--block-continuity", "--allow-continuity")
        change.notifications = try choice("--notifications", "--no-notifications")
        if let raw = options.value("--lock-input-volume") {
            guard !options.has("--unlock-input-volume") else {
                throw GuardError("Choose either --lock-input-volume or --unlock-input-volume.")
            }
            if raw == "current" {
                change.volumeLock = .current
            } else if let level = Float(raw), level >= 0, level <= 1 {
                change.volumeLock = .level(level)
            } else {
                throw GuardError("Locked input volume must be 'current' or a number between 0 and 1.")
            }
        } else if options.has("--unlock-input-volume") {
            change.volumeLock = .off
        }
        return change
    }

    /// The command line for this command. `parse(arguments)` returns the same command.
    public var arguments: [String] {
        switch self {
        case .help: return ["help"]
        case .version: return ["version"]
        case .install(let root, let change):
            return ["install"] + (root.map { ["--stage-root", $0] } ?? []) + change.arguments
        case .devices: return ["devices"]
        case .configure(let change): return ["configure"] + change.arguments
        case .status(let json): return json ? ["status", "--json"] : ["status"]
        case .pause(let minutes): return ["pause"] + (minutes.map { ["--minutes", String($0)] } ?? [])
        case .pauseUntilApp(let app): return ["pause", "--until-app", app]
        case .togglePause: return ["toggle-pause"]
        case .resume: return ["resume"]
        case .listening: return ["listening"]
        case .meeting: return ["meeting"]
        case .useHeadset: return ["use-headset"]
        case .bluetooth: return ["bluetooth"]
        case .connect(let target): return ["connect"] + target.arguments
        case .disconnect(let target): return ["disconnect"] + target.arguments
        case .toggleConnection(let target): return ["toggle-connection"] + target.arguments
        case .reconnect: return ["reconnect"]
        case .once: return ["once"]
        case .testInput: return ["test-input"]
        case .uninstall: return ["uninstall"]
        case .run: return ["run"]
        }
    }

    /// How long the app waits. Install has no limit here because stopping it
    /// halfway would interrupt its own rollback.
    public var timeout: TimeInterval? {
        switch self {
        case .install, .uninstall: return nil
        case .connect, .disconnect, .toggleConnection, .reconnect: return 20
        default: return 10
        }
    }

    /// Commands that are safe when the app and the running helper differ in version.
    public var worksAcrossVersions: Bool {
        switch self {
        case .install, .uninstall, .connect, .disconnect, .toggleConnection, .reconnect, .bluetooth, .help, .version: return true
        default: return false
        }
    }
}

private extension BluetoothTarget {
    var arguments: [String] {
        switch self {
        case .name(let name): return ["--name", name]
        case .id(let id): return ["--id", id]
        }
    }
}

private extension ConfigurationChange {
    var arguments: [String] {
        var result: [String] = []
        func add(_ option: String, _ values: [String]) { for value in values { result += [option, value] } }
        func replace(_ option: String, _ values: [String]?) {
            guard let values else { return }
            add(option, values.isEmpty ? [""] : values)
        }
        func flag(_ value: Bool?, _ on: String, _ off: String) { if let value { result.append(value ? on : off) } }
        if let preferred { result += ["--preferred-input-uid", preferred] }
        replace("--fallback-input-uid", fallbacks)
        replace("--allow-input-uid", allowed)
        replace("--blocked-input-uid", blocked)
        add("--add-fallback-input-uid", addFallbacks)
        add("--remove-fallback-input-uid", removeFallbacks)
        add("--add-allowed-input-uid", addAllowed)
        add("--remove-allowed-input-uid", removeAllowed)
        add("--add-blocked-input-uid", addBlocked)
        add("--remove-blocked-input-uid", removeBlocked)
        flag(blockBluetooth, "--block-bluetooth", "--allow-bluetooth")
        flag(blockContinuity, "--block-continuity", "--allow-continuity")
        flag(notifications, "--notifications", "--no-notifications")
        switch volumeLock {
        case nil: break
        case .off: result.append("--unlock-input-volume")
        case .current: result += ["--lock-input-volume", "current"]
        case .level(let level): result += ["--lock-input-volume", String(level)]
        }
        return result
    }
}

/// Minimal option reader. Anything not declared by `read` is an error.
private struct Options {
    private var remaining: [String]
    private var values: [String: String] = [:]
    private var lists: [String: [String]] = [:]
    private var flags: Set<String> = []

    init(_ arguments: [String]) { remaining = arguments }

    mutating func read(values single: [String] = [], lists repeated: [String] = [], flags switches: [String] = []) throws {
        var index = 0
        while index < remaining.count {
            let key = remaining[index]
            if switches.contains(key) {
                guard flags.insert(key).inserted else { throw GuardError("Option '\(key)' was given twice.") }
                index += 1
                continue
            }
            guard single.contains(key) || repeated.contains(key) else { throw GuardError("Unknown option '\(key)'.") }
            guard index + 1 < remaining.count, !remaining[index + 1].hasPrefix("--") else {
                throw GuardError("Option '\(key)' needs a value.")
            }
            let value = remaining[index + 1]
            if repeated.contains(key) {
                lists[key, default: []].append(value)
            } else {
                guard values[key] == nil else { throw GuardError("Option '\(key)' was given twice.") }
                values[key] = value
            }
            index += 2
        }
        remaining = []
    }

    func finish() throws {
        if let extra = remaining.first { throw GuardError("Unknown option '\(extra)'.") }
    }

    func value(_ key: String) -> String? { values[key] }
    func has(_ key: String) -> Bool { flags.contains(key) }
    /// Nil when absent; an empty list when the only value is empty.
    func list(_ key: String) -> [String]? { lists[key].map { $0.filter { !$0.isEmpty } } }
}
