import Combine
import Foundation
import HoldPadCore

/// Loads and saves the settings file, and notices when someone has edited it.
@MainActor
final class SettingsStore: ObservableObject {
    static let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/holdpad/settings.json")

    @Published private(set) var settings = PadSettings()
    /// What's wrong with the file. Until it's fixed, the last good settings stay in use.
    @Published private(set) var problem: String?
    private var loadedVersion: Date?

    /// Reads the file, creating it on first launch.
    func load() {
        if !FileManager.default.fileExists(atPath: SettingsStore.file.path) {
            do {
                try write(settings)
            } catch {
                problem = "The file can’t be created."
            }
            return
        }
        loadedVersion = fileVersion()
        do {
            settings = try PadSettings.read(Data(contentsOf: SettingsStore.file))
            problem = nil
        } catch {
            problem = (error as? SettingsProblem)?.message ?? "The file can’t be opened."
        }
    }

    func reloadIfChanged() {
        if let version = fileVersion(), version != loadedVersion { load() }
    }

    /// Changes the settings and saves them. Never overwrites a file that has a mistake in it.
    func update(_ change: (inout PadSettings) -> Void) throws {
        reloadIfChanged()
        guard problem == nil else {
            throw SettingsProblem("Fix the settings file first, so nothing in it gets lost.")
        }
        var changed = settings
        change(&changed)
        try write(changed)
        settings = changed
    }

    private func write(_ settings: PadSettings) throws {
        // Follow a link, so people who keep their settings in a dotfiles folder don't lose it.
        let target = SettingsStore.file.resolvingSymlinksInPath()
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try settings.fileContents().write(to: target, options: .atomic)
        loadedVersion = fileVersion()
    }

    private func fileVersion() -> Date? {
        let path = SettingsStore.file.resolvingSymlinksInPath().path
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        return attributes?[.modificationDate] as? Date
    }
}
