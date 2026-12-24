import AppKit
import HoldPadCore

/// Watches the held key, and keeps the pointer still and clicks away while a finger uses the pad.
///
/// There are up to three event taps. The key tap always runs but only sees modifier keys. The typing
/// tap exists only when the hold key is an ordinary key, because it sees every key press. The pointer
/// tap is switched on while the key is held, so normal pointer movement never passes through the app.
@MainActor
final class InputTaps {
    /// Called when a modifier key changes while the pad is off, before HoldPad looks at it.
    var willReadKeys: () -> Void = {}
    var onHoldChanged: (Bool) -> Void = { _ in }
    /// Set while the person is choosing a new key, so the old one doesn't open the pad.
    var isPaused = false {
        didSet { if isPaused { letGo() } }
    }
    var holdKey = HoldKey.modifier(.rightOption) {
        didSet {
            guard holdKey != oldValue else { return }
            letGo()
            updateTypingTap()
        }
    }

    /// How long after a gesture a tap-to-click can still arrive.
    private static let lateClick = 0.35

    private var keyTap: CFMachPort?
    private var pointerTap: CFMachPort?
    private var typingTap: CFMachPort?
    private var longPress = LongPress()
    private var keptPress: CGEvent?
    private var longPressTimer: Timer?
    private var isHeld = false
    private var releaseCheck: Timer?
    private var switchOff: DispatchWorkItem?

    private var anchor: CGPoint?
    private var isMovingBack = false
    private var blocksClicks = false
    private var clicksBlockedUntil = 0.0
    private var isSwallowingClick = false

    /// Fails until the app has Accessibility access.
    func start() -> Bool {
        if keyTap != nil { return true }
        guard let keys = makeTap([.flagsChanged], keyTapCallback) else { return false }
        guard let pointer = makeTap([.mouseMoved, .leftMouseDragged, .leftMouseDown, .leftMouseUp], pointerTapCallback) else {
            CFMachPortInvalidate(keys)
            return false
        }
        keyTap = keys
        pointerTap = pointer
        CGEvent.tapEnable(tap: keys, enable: true)
        CGEvent.tapEnable(tap: pointer, enable: false)
        updateTypingTap()
        return true
    }

    private func makeTap(_ types: [CGEventType], _ callback: @escaping CGEventTapCallBack) -> CFMachPort? {
        var mask = CGEventMask(0)
        for type in types { mask |= CGEventMask(1) << CGEventMask(type.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return nil }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        return tap
    }

    // MARK: Held key

    fileprivate func keyEvent(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let keyTap { CGEvent.tapEnable(tap: keyTap, enable: true) }
            return
        }
        // Skip the modifier keys that HoldPad itself presses for a shortcut.
        guard event.getIntegerValueField(.eventSourceUserData) != KeyPress.marker else { return }

        if !isHeld { willReadKeys() }
        guard !isPaused, case .modifier(let modifier) = holdKey else { return }
        let flags = event.flags.rawValue
        if isHeld {
            if flags & modifier.exactFlag == 0 { setHeld(false) }
        } else if modifier.isHeldAlone(in: flags) {
            setHeld(true)
        }
    }

    // MARK: Long press of an ordinary key

    private func updateTypingTap() {
        guard keyTap != nil else { return }
        if case .typing = holdKey {
            guard typingTap == nil, let tap = makeTap([.keyDown, .keyUp], typingTapCallback) else { return }
            typingTap = tap
            CGEvent.tapEnable(tap: tap, enable: true)
        } else if let tap = typingTap {
            CFMachPortInvalidate(tap)
            typingTap = nil
        }
    }

    /// Returns true when the event should go no further.
    fileprivate func typingEvent(_ type: CGEventType, _ event: CGEvent, _ proxy: CGEventTapProxy) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            letGo()
            if let typingTap { CGEvent.tapEnable(tap: typingTap, enable: true) }
            return false
        }
        guard !isPaused, case .typing(let code) = holdKey,
              event.getIntegerValueField(.eventSourceUserData) != KeyPress.marker else { return false }

        let isHoldKey = event.getIntegerValueField(.keyboardEventKeycode) == Int64(code)
        let answer: LongPress.Answer
        if type == .keyDown, isHoldKey {
            let modifiers: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]
            answer = longPress.keyDown(
                isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                hasModifiers: !event.flags.intersection(modifiers).isEmpty)
        } else if type == .keyDown {
            answer = longPress.otherKeyDown()
        } else {
            answer = isHoldKey ? longPress.keyUp() : .pass
        }

        switch answer {
        case .pass:
            return false
        case .swallow:
            return true
        case .keepBack:
            keepBack(event)
            return true
        case .typeThenPass:
            longPressTimer?.invalidate()
            // Events posted through the proxy arrive before the one being handled, so order is kept.
            keptPress?.tapPostEvent(proxy)
            keptPress = nil
            return false
        case .release:
            setHeld(false)
            return true
        case .releaseThenKeepBack:
            setHeld(false)
            keepBack(event)
            return true
        }
    }

    private func keepBack(_ event: CGEvent) {
        keptPress = event.copy()
        longPressTimer?.invalidate()
        let timer = Timer(timeInterval: LongPress.delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.longPressTimerEnded() }
        }
        RunLoop.main.add(timer, forMode: .common)
        longPressTimer = timer
    }

    private func longPressTimerEnded() {
        guard longPress.timerEnded() else { return }
        keptPress = nil
        setHeld(true)
    }

    /// Closes the pad and forgets any half-finished press.
    private func letGo() {
        longPressTimer?.invalidate()
        longPress = LongPress()
        keptPress = nil
        if isHeld { setHeld(false) }
    }

    private func setHeld(_ held: Bool) {
        isHeld = held
        releaseCheck?.invalidate()
        releaseCheck = nil
        switchOff?.cancel()

        if held {
            setPointerTap(on: true)
            // A password field can hide the key's release, which would leave the pad stuck on.
            releaseCheck = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkRelease() }
            }
        }
        onHoldChanged(held)
        if !held {
            // Stay on briefly to catch a late tap-to-click.
            let item = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated { self?.setPointerTap(on: false) }
            }
            switchOff = item
            DispatchQueue.main.asyncAfter(deadline: .now() + InputTaps.lateClick + 0.1, execute: item)
        }
    }

    private func checkRelease() {
        // Ordinary keys are kept from macOS while held, so it can't say whether they are down.
        // A missed release there is noticed at the next press.
        guard case .modifier(let modifier) = holdKey else { return }
        let keyIsDown = CGEventSource.keyState(.hidSystemState, key: CGKeyCode(modifier.keyCode))
        let flags = CGEventSource.flagsState(.hidSystemState).rawValue
        if isHeld, !keyIsDown, flags & modifier.generalFlag == 0 { setHeld(false) }
    }

    private func setPointerTap(on: Bool) {
        if !on { isSwallowingClick = false }
        if let pointerTap { CGEvent.tapEnable(tap: pointerTap, enable: on) }
    }

    // MARK: Pointer

    func setPointerHeld(_ held: Bool) {
        if held {
            if anchor == nil { anchor = CGEvent(source: nil)?.location }
        } else if let point = anchor {
            anchor = nil
            CGWarpMouseCursorPosition(point)
            // Moving the pointer makes macOS ignore the trackpad for a moment. This cancels that.
            CGAssociateMouseAndMouseCursorPosition(1)
        }
    }

    func setClicksBlocked(_ blocked: Bool) {
        if blocksClicks, !blocked {
            clicksBlockedUntil = ProcessInfo.processInfo.systemUptime + InputTaps.lateClick
        }
        blocksClicks = blocked
    }

    /// Returns true when the event should go no further.
    fileprivate func pointerEvent(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if type == .tapDisabledByTimeout, isHeld { setPointerTap(on: true) }
            return false

        case .mouseMoved, .leftMouseDragged:
            guard anchor != nil else { return false }
            movePointerBack()
            return true

        case .leftMouseDown:
            isSwallowingClick = blocksClicks || ProcessInfo.processInfo.systemUptime < clicksBlockedUntil
            if !isSwallowingClick { removeHoldKey(from: event) }
            return isSwallowingClick

        case .leftMouseUp:
            let swallow = isSwallowingClick
            isSwallowingClick = false
            if !swallow { removeHoldKey(from: event) }
            return swallow

        default:
            return false
        }
    }

    /// Puts the pointer back once per turn of the run loop. Calling the window server from
    /// inside the tap itself can stall both.
    private func movePointerBack() {
        guard !isMovingBack else { return }
        isMovingBack = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isMovingBack = false
                if let point = self.anchor { CGWarpMouseCursorPosition(point) }
            }
        }
    }

    /// Makes a click in the middle of the pad a plain click, not an ⌥-click.
    private func removeHoldKey(from event: CGEvent) {
        guard isHeld, case .modifier(let modifier) = holdKey else { return }
        event.flags = CGEventFlags(rawValue: event.flags.rawValue & ~(modifier.exactFlag | modifier.generalFlag))
    }
}

private func keyTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, context: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if let context {
        let taps = Unmanaged<InputTaps>.fromOpaque(context).takeUnretainedValue()
        // Both taps were added to the main run loop, so this is the main thread.
        MainActor.assumeIsolated { taps.keyEvent(type, event) }
    }
    return Unmanaged.passUnretained(event)
}

private func typingTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, context: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let context else { return Unmanaged.passUnretained(event) }
    let taps = Unmanaged<InputTaps>.fromOpaque(context).takeUnretainedValue()
    let shouldStop = MainActor.assumeIsolated { taps.typingEvent(type, event, proxy) }
    return shouldStop ? nil : Unmanaged.passUnretained(event)
}

private func pointerTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, context: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let context else { return Unmanaged.passUnretained(event) }
    let taps = Unmanaged<InputTaps>.fromOpaque(context).takeUnretainedValue()
    let shouldStop = MainActor.assumeIsolated { taps.pointerEvent(type, event) }
    return shouldStop ? nil : Unmanaged.passUnretained(event)
}
