import AppKit
import StereoGuardCore
import StereoGuardSystem

// Used by check-package.sh: proves the bundled helper runs and matches this app.
if CommandLine.arguments.contains("--smoke-test") {
    do {
        let helper = Bundle.main.resourceURL!.appendingPathComponent("micguard")
        let result = try Subprocess.run(helper, Command.version.arguments, timeout: 10)
        let version = result.outputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.status == 0, version == ProductVersion.current else {
            throw GuardError("Bundled helper is version '\(version)', expected \(ProductVersion.current).")
        }
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("Smoke test failed: \(error)\n".utf8))
        exit(1)
    }
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let controller = MenuController()
    application.delegate = controller
    withExtendedLifetime(controller) { application.run() }
}
