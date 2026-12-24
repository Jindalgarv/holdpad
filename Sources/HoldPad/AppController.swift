import AppKit
import HoldPadCore
import ServiceManagement

/// Connects everything: key and touches go into the session, and its events come back out as actions.
@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = SettingsStore()
    private let taps = InputTaps()
    private let overlay = OverlayController()
    private lazy var shapesWindow = ShapesWindow(store: store)

    private let keyWindow = KeyWindow()

    private var session = PadSession()
    private var sliderLevel: Double?
    private var statusItem: NSStatusItem?
    private var accessTimer: Timer?
    private var trackpads: Int32 = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        store.load()
        makeMenus()

        taps.holdKey = store.settings.holdKey
        keyWindow.onVisibleChanged = { [weak self] isVisible in self?.taps.isPaused = isVisible }
        keyWindow.onChoose = { [weak self] key in self?.useHoldKey(key) }
        taps.willReadKeys = { [weak self] in self?.checkSettings() }
        taps.onHoldChanged = { [weak self] isHeld in self?.holdChanged(isHeld) }
        TrackpadReader.onFrame = { [weak self] touches, device in self?.touched(touches, device: device) }
        trackpads = TrackpadReader.start()

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(macWoke), name: NSWorkspace.didWakeNotification, object: nil)
        startWhenAllowed()
    }

    // MARK: Held key and touches

    /// Picks up edits to the settings file just before the held key matters.
    private func checkSettings() {
        store.reloadIfChanged()
        taps.holdKey = store.settings.holdKey
    }

    private func holdChanged(_ isHeld: Bool) {
        if isHeld {
            session.keyDown(layout: store.settings.layout)
            overlay.prepare(for: store.settings)
            overlay.show(after: 0.2)
        } else {
            handle(session.keyUp())
            overlay.hide()
        }
    }

    private func touched(_ touches: [PadTouch], device: Int) {
        handle(session.update(touches, device: device, at: ProcessInfo.processInfo.systemUptime))
        overlay.moveFinger(to: session.holdsPointer ? touches.first?.point : nil)
    }

    private func handle(_ events: [PadEvent]) {
        taps.setPointerHeld(session.holdsPointer)
        taps.setClicksBlocked(session.blocksClicks)
        for event in events { handle(event) }
    }

    private func handle(_ event: PadEvent) {
        let settings = store.settings
        switch event {
        case .sliderBegan(let edge):
            let control = edge == .left ? settings.leftEdge : settings.rightEdge
            sliderLevel = SystemLevel.read(control)
            overlay.showSlider(edge, control: control, level: sliderLevel)

        case .sliderMoved(let edge, let change):
            guard let level = sliderLevel else { return }
            let control = edge == .left ? settings.leftEdge : settings.rightEdge
            let newLevel = min(max(level + change, 0), 1)
            sliderLevel = newLevel
            if Int(level * 10) != Int(newLevel * 10) { Haptics.tick() }
            SystemLevel.write(control, newLevel)
            overlay.showSlider(edge, control: control, level: newLevel)

        case .sliderEnded:
            sliderLevel = nil
            overlay.endSlider()

        case .buttonHighlighted(let index):
            overlay.highlight(index)
            if index != nil { Haptics.tick() }

        case .buttonPressed(let index):
            overlay.highlight(nil)
            guard settings.buttons.indices.contains(index) else { return }
            run(settings.buttons[index].action, title: settings.buttons[index].title)

        case .strokeChanged(let points):
            overlay.showStroke(points)

        case .strokeEnded(let points):
            overlay.showStroke(points)
            finishStroke(points)

        case .cancelled:
            overlay.clear()
        }
    }

    private func finishStroke(_ points: [PadPoint]) {
        if shapesWindow.wantsStrokes {
            let answer = shapesWindow.receive(points)
            overlay.showResult(answer.text, succeeded: answer.accepted)
            if answer.accepted { Haptics.confirm() }
            return
        }
        guard let sample = ShapeSample(stroke: points),
              let shape = ShapeMatcher.match(sample, among: store.settings.shapes) else {
            overlay.showResult("No match", succeeded: false)
            return
        }
        run(shape.action, title: shape.name)
    }

    private func run(_ action: PadAction, title: String) {
        do {
            try ActionRunner.run(action)
            Haptics.confirm()
            if action.type == .media {
                // Show the new track instead of the button's name, once the player has switched.
                overlay.clear()
                overlay.updateTrack(after: 0.7)
            } else {
                overlay.showResult(title, succeeded: true)
            }
        } catch {
            overlay.showResult((error as? ActionProblem)?.message ?? "That didn’t work", succeeded: false)
        }
    }

    // MARK: Accessibility access

    private var isAllowed: Bool { AXIsProcessTrusted() }

    private func startWhenAllowed() {
        if isAllowed, taps.start() { return }
        askForAccess()
        accessTimer?.invalidate()
        accessTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.retryStart() }
        }
    }

    private func retryStart() {
        guard isAllowed, taps.start() else { return }
        accessTimer?.invalidate()
        accessTimer = nil
    }

    @objc private func askForAccess() {
        // The text behind kAXTrustedCheckOptionPrompt: show the system's own request.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    @objc private func macWoke() {
        // Trackpads take a moment to come back after sleep.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            MainActor.assumeIsolated { self?.reconnectTrackpad() }
        }
    }

    // MARK: Menus

    private func makeMenus() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let image = NSImage(systemSymbolName: "rectangle.and.hand.point.up.left", accessibilityDescription: "HoldPad") {
            item.button?.image = image
        } else {
            item.button?.title = "HP"
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        // A menu bar app shows no main menu, but without one ⌘C, ⌘V and ⌘W do nothing in its windows.
        let mainMenu = NSMenu()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        mainMenu.addItem(editItem)
        NSApplication.shared.mainMenu = mainMenu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        checkSettings()
        menu.removeAllItems()

        if !isAllowed {
            add("Allow Accessibility Access…", #selector(askForAccess), to: menu)
        } else if trackpads < 0 {
            addNote("This version of macOS isn’t supported yet", to: menu)
        } else if trackpads == 0 {
            addNote("No trackpad found", to: menu)
        } else {
            addNote("Hold \(store.settings.holdKey.label) to use the pad", to: menu)
        }
        if let problem = store.problem {
            addNote("Settings not loaded: \(problem)", to: menu)
        }

        menu.addItem(.separator())
        addHoldKeyMenu(to: menu)
        add("Shapes…", #selector(openShapes), to: menu)
        let pad = add("Show Pad on Screen", #selector(toggleOverlay), to: menu)
        pad.state = store.settings.showOverlay ? .on : .off
        let playing = add("Show What’s Playing", #selector(toggleNowPlaying), to: menu)
        playing.state = store.settings.showNowPlaying ? .on : .off
        menu.addItem(.separator())
        add("Open Settings File", #selector(openSettingsFile), to: menu)
        let login = add("Open at Login", #selector(toggleLogin), to: menu)
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        add("Reconnect Trackpad", #selector(reconnectTrackpad), to: menu)

        menu.addItem(.separator())
        add("Quit HoldPad", #selector(quit), key: "q", to: menu)
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, key: String = "", to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    private func addNote(_ title: String, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    private func addHoldKeyMenu(to menu: NSMenu) {
        let current = store.settings.holdKey
        let choices = NSMenu()
        for modifier in ModifierKey.allCases {
            let item = add(modifier.label, #selector(pickHoldKey(_:)), to: choices)
            item.representedObject = modifier.rawValue
            item.state = current == .modifier(modifier) ? .on : .off
        }
        choices.addItem(.separator())
        if case .typing = current {
            let item = add(current.label, #selector(pickHoldKey(_:)), to: choices)
            item.representedObject = current.name
            item.state = .on
        }
        add("Other Key…", #selector(openKeyWindow), to: choices)

        let item = NSMenuItem(title: "Hold Key: \(current.label)", action: nil, keyEquivalent: "")
        item.submenu = choices
        menu.addItem(item)
    }

    @objc private func pickHoldKey(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let key = HoldKey(name: name) else { return }
        useHoldKey(key)
    }

    @objc private func openKeyWindow() {
        keyWindow.show()
    }

    private func useHoldKey(_ key: HoldKey) {
        change { $0.holdKey = key }
        // If saving failed, this is still the old key.
        taps.holdKey = store.settings.holdKey
    }

    @objc private func openShapes() {
        shapesWindow.show()
    }

    @objc private func toggleOverlay() {
        change { $0.showOverlay.toggle() }
    }

    @objc private func toggleNowPlaying() {
        change { $0.showNowPlaying.toggle() }
    }

    private func change(_ edit: (inout PadSettings) -> Void) {
        do {
            try store.update(edit)
        } catch {
            let alert = NSAlert()
            alert.messageText = "HoldPad couldn’t save that"
            alert.informativeText = (error as? SettingsProblem)?.message ?? error.localizedDescription
            alert.runModal()
        }
    }

    @objc private func openSettingsFile() {
        NSWorkspace.shared.open(SettingsStore.file)
    }

    @objc private func reconnectTrackpad() {
        trackpads = TrackpadReader.start()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "HoldPad couldn’t change Open at Login"
            alert.informativeText = "Move HoldPad to the Applications folder and try again. macOS said: \(error.localizedDescription)"
            alert.runModal()
        }
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }
}
