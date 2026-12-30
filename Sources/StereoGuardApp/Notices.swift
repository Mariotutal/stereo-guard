import AppKit
import StereoGuardCore
import UserNotifications

/// Shows notices. `NoticeTracker` decides what is worth one.
@MainActor
final class NoticeCenter: NSObject, UNUserNotificationCenterDelegate {
    private var tracker = NoticeTracker()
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
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
            Task { @MainActor in self?.authorized = granted }
        }
    }

    func observe(_ report: StatusReport) {
        for notice in tracker.observe(report, now: Date()) {
            post(title: notice.title, body: notice.body, actions: notice.offersCallActions)
        }
        if let next = tracker.nextCheck { StatusModel.shared.refresh(at: next) }
    }

    /// Always on screen, because it answers something the user just did.
    func showProblem(_ message: String) {
        showHUD(title: "Stereo Guard could not complete that action", body: message, actions: false, seconds: 8)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        Task { @MainActor in
            switch action {
            case "PAUSE": CommandCenter.shared.perform(.pause(minutes: nil))
            case "USE_HEADSET": CommandCenter.shared.perform(.useHeadset)
            default: break
            }
        }
        completionHandler()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    private func post(title: String, body: String, actions: Bool) {
        guard authorized else {
            showHUD(title: title, body: body, actions: actions, seconds: actions ? 8 : 4)
            return
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if actions { content.categoryIdentifier = "CALL" }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    private func showHUD(title: String, body: String, actions: Bool, seconds: Double) {
        hud?.orderOut(nil)
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .boldSystemFont(ofSize: 13)
        let bodyLabel = NSTextField(wrappingLabelWithString: body)
        bodyLabel.preferredMaxLayoutWidth = 348
        let content = NSStackView(views: [titleLabel, bodyLabel])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 6
        content.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
        if actions {
            let buttons = NSStackView(views: [
                NSButton(title: "Pause", target: self, action: #selector(pauseFromNotice)),
                NSButton(title: "Use Headset", target: self, action: #selector(headsetFromNotice)),
                NSButton(title: "Keep Protecting", target: self, action: #selector(dismissNotice)),
            ])
            content.addArrangedSubview(buttons)
        }
        content.translatesAutoresizingMaskIntoConstraints = false
        let box = NSVisualEffectView()
        box.material = .hudWindow
        box.state = .active
        box.wantsLayer = true
        box.layer?.cornerRadius = 12
        box.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            content.topAnchor.constraint(equalTo: box.topAnchor),
            content.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            box.widthAnchor.constraint(equalToConstant: 380),
        ])
        // The height follows the text, so long advice is never cut off.
        let size = NSSize(width: 380, height: max(60, box.fittingSize.height))
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.contentView = box
        if let frame = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: frame.maxX - size.width - 20, y: frame.maxY - size.height - 20))
        }
        panel.orderFrontRegardless()
        hud = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self, weak panel] in
            panel?.orderOut(nil)
            if self?.hud === panel { self?.hud = nil }
        }
    }

    @objc private func pauseFromNotice() { dismissNotice(); CommandCenter.shared.perform(.pause(minutes: nil)) }
    @objc private func headsetFromNotice() { dismissNotice(); CommandCenter.shared.perform(.useHeadset) }
    @objc private func dismissNotice() { hud?.orderOut(nil) }
}
