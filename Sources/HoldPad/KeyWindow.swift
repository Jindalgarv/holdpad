import AppKit
import HoldPadCore
import SwiftUI

/// The window that records a new hold key.
@MainActor
final class KeyWindow: NSObject, NSWindowDelegate {
    /// Called when the window opens and closes, so the current key can be paused.
    var onVisibleChanged: (Bool) -> Void = { _ in }
    var onChoose: (HoldKey) -> Void = { _ in }

    private let model = KeyModel()
    private var window: NSWindow?
    private var monitor: Any?

    func show() {
        model.key = nil
        model.note = nil
        if window == nil {
            let view = KeyView(
                model: model,
                cancel: { [weak self] in self?.window?.close() },
                choose: { [weak self] in self?.choose() })
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Choose a Hold Key"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
                let code = event.keyCode
                let isShortcut = event.type == .keyDown && event.modifierFlags.contains(.command)
                let isOurs = MainActor.assumeIsolated { self?.window?.isKeyWindow == true }
                guard isOurs, !isShortcut else { return event }
                MainActor.assumeIsolated { self?.model.record(code) }
                return nil
            }
        }
        onVisibleChanged(true)
        NSApplication.shared.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func choose() {
        guard let key = model.key else { return }
        window?.close()
        onChoose(key)
    }

    func windowWillClose(_ notification: Notification) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        onVisibleChanged(false)
    }
}

@MainActor
final class KeyModel: ObservableObject {
    @Published var key: HoldKey?
    @Published var note: String?

    func record(_ code: UInt16) {
        if let newKey = HoldKey(keyCode: code) {
            key = newKey
            if case .typing = newKey {
                note = "A quick tap still types this key. A long press opens the pad, so holding it no longer repeats it."
            } else {
                note = "The pad opens as soon as you hold this key."
            }
        } else {
            key = nil
            note = "macOS doesn’t report when Caps Lock is held. Choose another key."
        }
    }
}

struct KeyView: View {
    @ObservedObject var model: KeyModel
    let cancel: () -> Void
    let choose: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text("Press the key you want to hold").font(.headline)
            Text(model.key?.label ?? "…")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 200, height: 72)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.pad))
            Text(model.note ?? "For F1 to F12, hold fn as well.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(height: 50, alignment: .top)
            HStack {
                Button("Cancel", action: cancel)
                Spacer()
                Button("Use This Key", action: choose).disabled(model.key == nil)
            }
        }
        .padding(20)
        .frame(width: 340)
    }
}
