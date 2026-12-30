import AppKit
import Foundation

if CommandLine.arguments.contains("--smoke-test") {
    let helper = Bundle.main.resourceURL!.appendingPathComponent("micguard")
    let process = Process(); process.executableURL = helper; process.arguments = ["help"]
    do { try process.run(); process.waitUntilExit(); exit(process.terminationStatus) }
    catch { fputs("Bundled helper could not start: \(error)\n", stderr); exit(1) }
}

let application = NSApplication.shared
let delegate = MenuDelegate()
application.delegate = delegate
withExtendedLifetime(delegate) { application.run() }
