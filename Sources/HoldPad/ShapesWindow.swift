import AppKit
import HoldPadCore
import SwiftUI

/// The window that lists shapes and teaches new ones.
@MainActor
final class ShapesWindow {
    private let store: SettingsStore
    private let model: ShapesModel
    private var window: NSWindow?

    init(store: SettingsStore) {
        self.store = store
        model = ShapesModel(store: store)
    }

    /// True while the window is waiting for a drawing. Drawings then teach instead of running actions.
    var wantsStrokes: Bool { window?.isVisible == true && model.isDrawing }

    /// Returns what to show on the pad.
    func receive(_ points: [PadPoint]) -> (text: String, accepted: Bool) {
        let before = model.samples.count
        model.receive(points)
        let count = model.samples.count
        guard count > before else { return ("Try again", false) }
        return ("\(count) of \(ShapeTeacher.drawingsNeeded)", true)
    }

    func show() {
        store.reloadIfChanged()
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(
                rootView: ShapesView(model: model, store: store)))
            window.title = "HoldPad Shapes"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

@MainActor
final class ShapesModel: ObservableObject {
    @Published var name = ""
    @Published var kind = PadAction.Kind.keys
    @Published var value = ""
    @Published private(set) var teacher: ShapeTeacher?
    @Published private(set) var note: String?
    // Kept here because @State needs the full Xcode to build on newer SDKs.
    @Published var shapeToDelete: PadShape?
    @Published var isConfirmingDelete = false

    private let store: SettingsStore

    init(store: SettingsStore) {
        self.store = store
    }

    var samples: [ShapeSample] { teacher?.samples ?? [] }
    var isDrawing: Bool { teacher.map { !$0.isFinished } ?? false }

    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// What still has to happen before the shape can be saved, or nil if it's ready.
    var missing: String? {
        if cleanName.isEmpty { return "Give the shape a name." }
        if store.settings.shapes.contains(where: { $0.name.lowercased() == cleanName.lowercased() }) {
            return "There’s already a shape called “\(cleanName)”."
        }
        if let problem = PadAction(kind, value).problem { return problem }
        if teacher?.isFinished != true { return "Draw the shape \(ShapeTeacher.drawingsNeeded) times." }
        return nil
    }

    func startDrawing() {
        teacher = ShapeTeacher(otherShapes: store.settings.shapes)
        note = nil
    }

    func receive(_ points: [PadPoint]) {
        guard var current = teacher else { return }
        switch current.add(points) {
        case .accepted, .finished: note = nil
        case .different: note = "That one looked different from the first. Try it again."
        case .clashes(let other): note = "That’s too close to “\(other)”. Try a different shape."
        case .unreadable: note = "That was too short to read. Try a bigger one."
        }
        teacher = current
    }

    func save() {
        guard missing == nil, let samples = teacher?.samples else { return }
        let shape = PadShape(name: cleanName, action: PadAction(kind, value), samples: samples)
        do {
            try store.update { $0.shapes.append(shape) }
            name = ""
            value = kind == .media ? MediaCommand.playPause.rawValue : ""
            teacher = nil
            note = nil
        } catch {
            note = (error as? SettingsProblem)?.message ?? "The settings file can’t be saved."
        }
    }

    func delete(_ shape: PadShape) {
        do {
            try store.update { settings in settings.shapes.removeAll { $0.name == shape.name } }
            note = nil
        } catch {
            note = (error as? SettingsProblem)?.message ?? "The settings file can’t be saved."
        }
    }
}

struct ShapesView: View {
    @ObservedObject var model: ShapesModel
    @ObservedObject var store: SettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            shapeList
            Divider()
            newShape
        }
        .padding(24)
        .frame(width: 480)
        .alert("Delete this shape?", isPresented: $model.isConfirmingDelete, presenting: model.shapeToDelete) { shape in
            Button("Delete", role: .destructive) { model.delete(shape) }
            Button("Cancel", role: .cancel) {}
        } message: { shape in
            Text("“\(shape.name)” and its drawings will be removed.")
        }
    }

    private var shapeList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your shapes").font(.headline)
            if store.settings.shapes.isEmpty {
                Text("None yet. Add one below.").foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(store.settings.shapes, id: \.name) { shape in
                        HStack(spacing: 12) {
                            ShapePicture(sample: shape.samples.first)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(shape.name)
                                Text(shape.action.summary).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Button {
                                model.shapeToDelete = shape
                                model.isConfirmingDelete = true
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .help("Delete \(shape.name)")
                            .accessibilityLabel("Delete \(shape.name)")
                        }
                    }
                }
            }
            .frame(height: min(CGFloat(store.settings.shapes.count) * 58, 232))
        }
    }

    private var newShape: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New shape").font(.headline)
            TextField("Name", text: $model.name)
            Picker("When drawn", selection: $model.kind) {
                Text("Press a keyboard shortcut").tag(PadAction.Kind.keys)
                Text("Open an app, file or website").tag(PadAction.Kind.open)
                Text("Run an Apple Shortcut").tag(PadAction.Kind.shortcut)
                Text("Control media").tag(PadAction.Kind.media)
            }
            .onChange(of: model.kind) {
                model.value = model.kind == .media ? MediaCommand.playPause.rawValue : ""
            }
            if model.kind == .media {
                Picker("Command", selection: $model.value) {
                    Text("Play or pause").tag(MediaCommand.playPause.rawValue)
                    Text("Next track").tag(MediaCommand.next.rawValue)
                    Text("Previous track").tag(MediaCommand.previous.rawValue)
                    Text("Mute").tag(MediaCommand.mute.rawValue)
                }
            } else {
                TextField(example, text: $model.value)
            }

            HStack(spacing: 10) {
                ForEach(0..<ShapeTeacher.drawingsNeeded, id: \.self) { index in
                    ShapePicture(
                        sample: index < model.samples.count ? model.samples[index] : nil,
                        isNext: model.isDrawing && index == model.samples.count,
                        number: index + 1)
                }
                Spacer()
                Button(model.teacher == nil ? "Draw It" : "Start Again") { model.startDrawing() }
            }
            Text(hint)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Save Shape") { model.save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.missing != nil)
            }
        }
    }

    private var example: String {
        switch model.kind {
        case .keys: return "Shortcut, such as cmd+shift+4"
        case .open: return "Safari, ~/Downloads or https://example.com"
        case .shortcut: return "The shortcut’s name in the Shortcuts app"
        case .media: return ""
        }
    }

    private var hint: String {
        if let note = model.note { return note }
        if model.isDrawing {
            let next = model.samples.count + 1
            return "Hold \(store.settings.holdKey.label) and draw it in the middle of the trackpad (\(next) of \(ShapeTeacher.drawingsNeeded))."
        }
        return model.missing ?? "Ready to save."
    }
}

/// A small picture of one drawing, or an empty frame.
struct ShapePicture: View {
    let sample: ShapeSample?
    /// Marks the frame that the next drawing will fill.
    var isNext = false
    var number: Int?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.pad)
            if let sample {
                StrokeLine(points: sample.points)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            } else if let number {
                Text("\(number)").foregroundStyle(isNext ? Theme.accent : Theme.quiet)
            }
            if isNext {
                RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2)
            }
        }
        .frame(width: 80, height: 50)
    }
}
