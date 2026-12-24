import AppKit
import HoldPadCore
import SwiftUI

/// What the middle of the on-screen pad is showing.
enum OverlayCentre: Equatable {
    /// The current track, or a reminder of the shapes.
    case resting
    /// A slider is moving. The level is nil when it can't be changed.
    case level(SliderControl, Double?)
    case drawing
    case result(String, succeeded: Bool)
}

@MainActor
final class OverlayModel: ObservableObject {
    @Published var buttons: [PadButton] = []
    @Published var shapes: [PadShape] = []
    @Published var highlighted: Int?
    @Published var leftControl = SliderControl.off
    @Published var rightControl = SliderControl.off
    @Published var leftLevel: Double?
    @Published var rightLevel: Double?
    @Published var activeEdge: PadEdge?
    @Published var stroke: [PadPoint] = []
    @Published var finger: PadPoint?
    @Published var centre = OverlayCentre.resting
    @Published var track: NowPlaying?
    @Published var artwork: NSImage?
}

/// A small picture of the pad near the bottom of the screen. It never takes clicks or focus.
@MainActor
final class OverlayController {
    private static let fade = 0.14

    private let model = OverlayModel()
    private var panel: NSPanel?
    private var pending: DispatchWorkItem?
    private var settling: DispatchWorkItem?
    private var isShown = false
    private var isEnabled = true
    private var showsTrack = true
    private var trackRequest = 0
    /// The last cover, kept so the same track shows it at once next time.
    private var lastArtwork: (title: String, artist: String?, image: NSImage)?

    func prepare(for settings: PadSettings) {
        isEnabled = settings.showOverlay
        showsTrack = settings.showNowPlaying
        trackRequest += 1
        model.track = nil
        model.buttons = settings.buttons
        model.shapes = settings.shapes
        model.leftControl = settings.leftEdge
        model.rightControl = settings.rightEdge
        model.leftLevel = SystemLevel.read(settings.leftEdge)
        model.rightLevel = SystemLevel.read(settings.rightEdge)
        clear()
    }

    // MARK: Showing and hiding

    /// Waits a moment, so using the key to type a symbol doesn't flash the pad.
    func show(after delay: Double) {
        pending = later(delay, replacing: pending) { [weak self] in self?.show() }
    }

    /// Leaves a result on screen long enough to read.
    func hide() {
        model.finger = nil
        let delay: Double
        switch model.centre {
        case .result: delay = 0.8
        case .level: delay = 0.3
        case .resting, .drawing: delay = 0
        }
        settling?.cancel()
        pending = later(delay, replacing: pending) { [weak self] in self?.fadeOut() }
    }

    private func show() {
        pending?.cancel()
        guard isEnabled, !isShown else { return }
        isShown = true
        let panel = self.panel ?? makePanel()
        self.panel = panel

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: area.midX - OverlayView.size.width / 2, y: area.minY + 48))
        }
        if !panel.isVisible { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        setAlpha(1, of: panel)
        updateTrack()
    }

    private func fadeOut() {
        guard isShown, let panel else { return }
        isShown = false
        setAlpha(0, of: panel)
        pending = later(OverlayController.fade + 0.03, replacing: pending) { [weak self] in
            self?.panel?.orderOut(nil)
        }
    }

    private func setAlpha(_ alpha: CGFloat, of panel: NSPanel) {
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = OverlayController.fade
        panel.animator().alphaValue = alpha
        NSAnimationContext.endGrouping()
    }

    // MARK: What to show

    func moveFinger(to point: PadPoint?) {
        guard isShown, isEnabled, model.finger != point else { return }
        model.finger = point
    }

    func showSlider(_ edge: PadEdge, control: SliderControl, level: Double?) {
        clear()
        if edge == .left { model.leftLevel = level } else { model.rightLevel = level }
        model.activeEdge = edge
        model.centre = .level(control, level)
        show()
    }

    func endSlider() {
        model.activeEdge = nil
        settle(after: 0.6)
    }

    func highlight(_ index: Int?) {
        clear()
        model.highlighted = index
        show()
    }

    func showStroke(_ points: [PadPoint]) {
        settling?.cancel()
        model.highlighted = nil
        model.centre = .drawing
        model.stroke = points
        show()
    }

    func showResult(_ text: String, succeeded: Bool) {
        model.centre = .result(text, succeeded: succeeded)
        settle(after: 1.2)
        show()
    }

    func clear() {
        settling?.cancel()
        model.highlighted = nil
        model.activeEdge = nil
        model.stroke = []
        model.centre = .resting
    }

    /// Goes back to resting, unless something else happens first.
    private func settle(after delay: Double) {
        settling = later(delay, replacing: settling) { [weak self] in self?.clear() }
    }

    /// Looks up what's playing. A newer request replaces an older one that is still on its way.
    func updateTrack(after delay: Double = 0) {
        guard isEnabled, showsTrack else { return }
        trackRequest += 1
        let request = trackRequest
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.trackRequest == request, self.isShown else { return }
                NowPlayingReader.read { [weak self] track in
                    guard let self, self.trackRequest == request else { return }
                    self.showTrack(track, request: request)
                }
            }
        }
    }

    private func showTrack(_ track: NowPlaying?, request: Int) {
        if let last = lastArtwork, last.title == track?.title, last.artist == track?.artist {
            model.artwork = last.image
            model.track = track
            return
        }
        model.artwork = nil
        model.track = track
        guard let track else { return }
        NowPlayingReader.readArtwork(for: track) { [weak self] data in
            guard let self, self.trackRequest == request, let data, let image = NSImage(data: data) else { return }
            self.lastArtwork = (track.title, track.artist, image)
            self.model.artwork = image
        }
    }

    private func later(
        _ delay: Double, replacing old: DispatchWorkItem?, _ work: @escaping @MainActor () -> Void
    ) -> DispatchWorkItem {
        old?.cancel()
        let item = DispatchWorkItem { MainActor.assumeIsolated { work() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        return item
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: OverlayView.size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: OverlayView(model: model))
        return panel
    }
}

/// Small taps felt through the trackpad. Trackpads without haptics ignore them.
@MainActor
enum Haptics {
    static func tick() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    static func confirm() {
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }
}

/// Amber always means "your finger is doing this". Everything at rest is grey or white.
enum Theme {
    static let pad = Color(red: 0.09, green: 0.10, blue: 0.12)
    static let key = Color.white.opacity(0.08)
    static let line = Color.white.opacity(0.14)
    static let level = Color.white.opacity(0.42)
    static let text = Color.white.opacity(0.92)
    static let quiet = Color.white.opacity(0.64)
    static let accent = Color(red: 1.0, green: 0.70, blue: 0.14)
}

/// Drawn to the same proportions as the real zones, so it works as a map for the finger.
struct OverlayView: View {
    static let size = CGSize(width: 400, height: 250)

    @ObservedObject var model: OverlayModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var stripHeight: CGFloat {
        model.buttons.isEmpty ? 0 : OverlayView.size.height * PadLayout.stripHeight
    }

    private var edgeWidth: CGFloat { OverlayView.size.width * PadLayout.edgeWidth }

    private var motion: Animation? { reduceMotion ? nil : .easeOut(duration: 0.12) }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                if !model.buttons.isEmpty { buttonStrip }
                HStack(spacing: 0) {
                    if model.leftControl != .off {
                        slider(model.leftControl, level: model.leftLevel, isActive: model.activeEdge == .left)
                    }
                    centre.frame(maxWidth: .infinity, maxHeight: .infinity)
                    if model.rightControl != .off {
                        slider(model.rightControl, level: model.rightLevel, isActive: model.activeEdge == .right)
                    }
                }
            }
            StrokeLine(points: model.stroke)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .opacity(model.centre == .drawing ? 1 : 0.18)
            fingerDot
        }
        .frame(width: OverlayView.size.width, height: OverlayView.size.height)
        .background(Theme.pad.opacity(0.96))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }

    // MARK: Middle

    @ViewBuilder
    private var centre: some View {
        switch model.centre {
        case .resting:
            if let track = model.track { nowPlaying(track) } else { shapeReminder }
        case .level(let control, let level):
            levelReadout(control, level)
        case .drawing:
            Color.clear
        case .result(let text, let succeeded):
            VStack(spacing: 8) {
                Image(systemName: succeeded ? "checkmark.circle.fill" : "questionmark.circle")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(succeeded ? Theme.accent : Theme.quiet)
                Text(text)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private func levelReadout(_ control: SliderControl, _ level: Double?) -> some View {
        let name = control == .volume ? "Volume" : "Brightness"
        if let level {
            VStack(spacing: 0) {
                Text("\(Int((level * 100).rounded()))%")
                    .font(.system(size: 46, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Theme.text)
                Text(name).font(.system(size: 14)).foregroundStyle(Theme.quiet)
            }
        } else {
            Text("\(name) can’t be changed on this device")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
    }

    private func nowPlaying(_ track: NowPlaying) -> some View {
        HStack(spacing: 14) {
            if let artwork = model.artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 92, height: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .opacity(track.isPlaying ? 1 : 0.55)
            }
            trackText(track, isBesideArtwork: model.artwork != nil)
        }
        .padding(.horizontal, 14)
        .animation(motion, value: model.artwork != nil)
    }

    private func trackText(_ track: NowPlaying, isBesideArtwork: Bool) -> some View {
        VStack(alignment: isBesideArtwork ? .leading : .center, spacing: 5) {
            Text(track.title)
                .font(.system(size: isBesideArtwork ? 17 : 19, weight: .semibold))
                .foregroundStyle(track.isPlaying ? Theme.text : Theme.quiet)
                .lineLimit(isBesideArtwork ? 3 : 2)
            if let artist = track.artist {
                Text(artist)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.quiet)
                    .lineLimit(1)
            }
            if !track.isPlaying {
                Label("Paused", systemImage: "pause.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.quiet)
                    .padding(.top, 2)
            }
        }
        .multilineTextAlignment(isBesideArtwork ? .leading : .center)
    }

    /// With nothing playing, the space reminds you which shapes you can draw.
    @ViewBuilder
    private var shapeReminder: some View {
        if model.shapes.isEmpty {
            Text("Add shapes from the menu bar")
                .font(.system(size: 14))
                .foregroundStyle(Theme.quiet)
        } else {
            HStack(alignment: .top, spacing: 14) {
                ForEach(Array(model.shapes.prefix(4)), id: \.name) { shape in
                    VStack(spacing: 6) {
                        StrokeLine(points: shape.samples.first?.points ?? [])
                            .stroke(Theme.quiet, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                            .frame(width: 64, height: 40)
                        Text(shape.name)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.quiet)
                            .lineLimit(1)
                    }
                    .frame(width: 66)
                }
            }
        }
    }

    // MARK: Edges

    private var buttonStrip: some View {
        HStack(spacing: 6) {
            ForEach(Array(model.buttons.enumerated()), id: \.offset) { index, button in
                let isActive = model.highlighted == index
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isActive ? Theme.accent : Theme.key)
                    label(for: button).foregroundStyle(isActive ? Theme.pad : Theme.text)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(EdgeInsets(top: 8, leading: 8, bottom: 2, trailing: 8))
        .frame(height: stripHeight)
        .animation(motion, value: model.highlighted)
    }

    @ViewBuilder
    private func label(for button: PadButton) -> some View {
        if let symbol = button.symbol, NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium))
        } else {
            Text(button.title).font(.system(size: 13, weight: .medium)).lineLimit(1).padding(.horizontal, 6)
        }
    }

    private func slider(_ control: SliderControl, level: Double?, isActive: Bool) -> some View {
        VStack(spacing: 8) {
            GeometryReader { space in
                ZStack(alignment: .bottom) {
                    Theme.key
                    (isActive ? Theme.accent : Theme.level)
                        .frame(height: space.size.height * CGFloat(level ?? 0))
                }
                .clipShape(Capsule())
            }
            .frame(width: isActive ? 20 : 12)
            Image(systemName: symbol(for: control, level: level))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isActive ? Theme.accent : Theme.quiet)
                .frame(height: 16)
        }
        .padding(.vertical, 12)
        .frame(width: edgeWidth)
        .animation(motion, value: isActive)
    }

    private func symbol(for control: SliderControl, level: Double?) -> String {
        guard control == .volume else { return "sun.max.fill" }
        return level == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill"
    }

    /// Shows where the finger is, so you can find a zone without looking at your hand.
    @ViewBuilder
    private var fingerDot: some View {
        if let finger = model.finger {
            Circle()
                .fill(Color.white.opacity(0.28))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5))
                .frame(width: 22, height: 22)
                .position(
                    x: OverlayView.size.width * CGFloat(finger.x),
                    y: OverlayView.size.height * CGFloat(1 - finger.y))
        }
    }
}

/// A finger's path, scaled from trackpad positions to the space available.
struct StrokeLine: Shape {
    let points: [PadPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (index, point) in points.enumerated() {
            let place = CGPoint(
                x: rect.minX + rect.width * CGFloat(point.x),
                y: rect.maxY - rect.height * CGFloat(point.y))
            if index == 0 { path.move(to: place) } else { path.addLine(to: place) }
        }
        return path
    }
}
