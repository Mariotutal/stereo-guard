import AppKit
import Foundation
import UserNotifications

final class NoticeCenter {
    private var lastQuality = ""
    private var lastHealth = ""
    private var authorized = false
    private var hud: NSPanel?

    func start() {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        requestAuthorization()
    }

    func observe(report: [String: Any]) {
        guard report["notifications"] as? Bool ?? true else { return }
        let quality = report["quality"] as? String ?? ""
        let health = report["health"] as? String ?? ""
        if lastQuality == "stereo", quality == "callMode" {
            post(title: "Playback dropped to Call",
                 body: "Bluetooth sound may stay thin until the headset microphone is unused.")
        }
        if health.contains("Preferred microphone restored"), lastHealth != health {
            post(title: "Microphone restored",
                 body: "Stereo Guard put the preferred microphone back.")
        }
        if !quality.isEmpty { lastQuality = quality }
        if !health.isEmpty { lastHealth = health }
    }

    private func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] granted, error in
            DispatchQueue.main.async {
                self?.authorized = granted
                if let error {
                    NSLog("Stereo Guard could not use Notification Center: \(error.localizedDescription)")
                }
            }
        }
    }

    private func post(title: String, body: String) {
        if authorized {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(request)
            return
        }
        showHUD(title: title, body: body)
    }

    private func showHUD(title: String, body: String) {
        hud?.orderOut(nil)
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 84),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        let box = NSVisualEffectView(frame: panel.contentView!.bounds)
        box.autoresizingMask = [.width, .height]
        box.material = .hudWindow
        box.state = .active
        box.wantsLayer = true
        box.layer?.cornerRadius = 12
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .boldSystemFont(ofSize: 13)
        titleLabel.frame = NSRect(x: 16, y: 46, width: 328, height: 20)
        let bodyLabel = NSTextField(wrappingLabelWithString: body)
        bodyLabel.frame = NSRect(x: 16, y: 12, width: 328, height: 32)
        box.addSubview(titleLabel)
        box.addSubview(bodyLabel)
        panel.contentView = box
        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: frame.maxX - 380, y: frame.maxY - 104))
        }
        panel.orderFrontRegardless()
        hud = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self, weak panel] in
            panel?.orderOut(nil)
            if self?.hud === panel { self?.hud = nil }
        }
    }
}
