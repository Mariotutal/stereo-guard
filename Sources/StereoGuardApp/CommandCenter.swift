import Foundation
import StereoGuardCore
import StereoGuardSystem

/// The one path from every control surface to the helper: menu, Settings,
/// shortcuts, notices, URLs, AppleScript, and App Intents.
@MainActor
final class CommandCenter {
    static let shared = CommandCenter()

    /// The last failure from a click or shortcut, shown in the menu until something succeeds.
    private(set) var lastProblem: String?
    var onProblem: ((String) -> Void)?
    private var tail: Task<Void, Never>?

    /// For automation: waits for the result and throws the helper's own error.
    @discardableResult
    func run(_ command: Command) async throws -> String {
        try checkVersion(for: command)
        // One at a time, in the order requested.
        let previous = tail
        let work = Task { () throws -> String in
            await previous?.value
            return try await HelperClient.run(command)
        }
        tail = Task { _ = try? await work.value }
        defer { StatusModel.shared.refresh() }
        return try await work.value
    }

    /// For clicks and shortcuts: never blocks, and reports a failure on screen.
    func perform(_ command: Command, then: (() -> Void)? = nil) {
        Task {
            do {
                try await run(command)
                lastProblem = nil
            } catch {
                lastProblem = error.localizedDescription
                onProblem?(error.localizedDescription)
            }
            then?()
        }
    }

    private func checkVersion(for command: Command) throws {
        guard !command.worksAcrossVersions,
              let health = try? Storage.read(Health.self, from: InstallationPaths().health),
              health.isProcessAlive, health.helperVersion != ProductVersion.current else { return }
        throw GuardError("The running helper is a different version. Choose Update Helper in the Stereo Guard menu first.")
    }
}

/// Runs the helper bundled in this app, so the app and the commands it sends
/// are always the same version.
private enum HelperClient {
    static func run(_ command: Command) async throws -> String {
        guard let helper = Bundle.main.resourceURL?.appendingPathComponent("micguard"),
              FileManager.default.isExecutableFile(atPath: helper.path) else {
            throw GuardError("Stereo Guard.app is incomplete. Install it again.")
        }
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result {
                    let result = try Subprocess.run(helper, command.arguments, timeout: command.timeout)
                    guard result.status == 0 else { throw GuardError(message(from: result)) }
                    return result.outputText.trimmingCharacters(in: .whitespacesAndNewlines)
                })
            }
        }
    }

    private static func message(from result: SubprocessResult) -> String {
        var text = result.errorText.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("micguard: ") { text.removeFirst("micguard: ".count) }
        return text.isEmpty ? "The helper did not finish that change." : text
    }
}
