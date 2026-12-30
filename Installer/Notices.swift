import AppKit
import Foundation
import UserNotifications

final class NoticeCenter: NSObject, UNUserNotificationCenterDelegate {
    private var lastQuality = ""
    private var lastHealth = ""
    private var lastLingering = false
    private var lastBatteryNotice = 101
    private var authorized = false
    private var hud: NSPanel?

    func start() {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let pause = UNNotificationAction(identifier: "PAUSE", title: "Pause", options: [])
        let headset = UNNotificationAction(identifier: "USE_HEADSET", title: "Use Headset Microphone", options: [])
        let keep = UNNotificationAction(identifier: "KEEP", title: "Keep Protecting", options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "CALL", actions: [pause, headset, keep], intentIdentifiers: [])
        ])
        requestAuthorization()
    }

    func observe(report: [String: Any]) {
        guard report["notifications"] as? Bool ?? true else { return }
        let quality = report["quality"] as? String ?? ""
        let health = report["health"] as? String ?? ""
        let lingering = report["lingeringCall"] as? Bool ?? false
        let cause = report["callCause"] as? String ?? ""
        let advice = report["callAdvice"] as? String ?? ""
        if lastQuality == "stereo", quality == "callMode" {
            post(title: "Playback dropped to Call",
                 body: cause.isEmpty ? "Bluetooth sound may stay thin until the headset microphone is unused." : "\(cause) \(advice)",
                 actions: true)
        }
        if lingering, !lastLingering {
            post(title: "Call mode is still on",
                 body: advice.isEmpty ? "An app may have opened the headset microphone by name." : advice,
                 actions: true)
        }
        if health.contains("Preferred microphone restored"), lastHealth != health {
            post(title: "Microphone restored",
                 body: "Stereo Guard put the preferred microphone back.",
                 actions: false)
        }
        let battery = report["batteryPercent"] as? Int ?? -1
        if battery >= 0, battery <= 20, lastBatteryNotice > 20 {
            post(title: "Headset battery is low",
                 body: "The current headset is at \(battery)%.",
                 actions: false)
            lastBatteryNotice = battery
        }
        if battery > 25 { lastBatteryNotice = battery }
        if !quality.isEmpty { lastQuality = quality }
        if !health.isEmpty { lastHealth = health }
        lastLingering = lingering
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async {
            switch response.actionIdentifier {
            case "PAUSE": MenuDelegate.shared?.performPause()
            case "USE_HEADSET": MenuDelegate.shared?.performUseHeadset()
            default: break
            }
            completionHandler()
        }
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

    private func post(title: String, body: String, actions: Bool) {
        if authorized {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            if actions { content.categoryIdentifier = "CALL" }
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(request)
            return
        }
        showHUD(title: title, body: body, actions: actions)
    }

    private func showHUD(title: String, body: String, actions: Bool) {
        hud?.orderOut(nil)
        let height: CGFloat = actions ? 128 : 84
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: height),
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
        titleLabel.frame = NSRect(x: 16, y: height - 28, width: 348, height: 20)
        let bodyLabel = NSTextField(wrappingLabelWithString: body)
        bodyLabel.frame = NSRect(x: 16, y: actions ? 48 : 12, width: 348, height: actions ? 48 : 32)
        box.addSubview(titleLabel)
        box.addSubview(bodyLabel)
        if actions {
            let pause = NSButton(title: "Pause", target: self, action: #selector(pauseFromNotice))
            pause.frame = NSRect(x: 16, y: 12, width: 80, height: 28)
            let headset = NSButton(title: "Use Headset", target: self, action: #selector(headsetFromNotice))
            headset.frame = NSRect(x: 102, y: 12, width: 120, height: 28)
            let keep = NSButton(title: "Keep Protecting", target: self, action: #selector(keepFromNotice))
            keep.frame = NSRect(x: 228, y: 12, width: 136, height: 28)
            box.addSubview(pause)
            box.addSubview(headset)
            box.addSubview(keep)
        }
        panel.contentView = box
        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: frame.maxX - 400, y: frame.maxY - height - 20))
        }
        panel.orderFrontRegardless()
        hud = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + (actions ? 8 : 4)) { [weak self, weak panel] in
            panel?.orderOut(nil)
            if self?.hud === panel { self?.hud = nil }
        }
    }

    @objc private func pauseFromNotice() {
        hud?.orderOut(nil)
        MenuDelegate.shared?.performPause()
    }
    @objc private func headsetFromNotice() {
        hud?.orderOut(nil)
        MenuDelegate.shared?.performUseHeadset()
    }
    @objc private func keepFromNotice() {
        hud?.orderOut(nil)
    }
}
