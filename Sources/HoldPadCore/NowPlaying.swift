import Foundation

/// The song or video that is playing, or that was paused.
public struct NowPlaying: Equatable, Sendable {
    public let title: String
    /// The artist, or whatever the app gives in its place. Often missing for videos.
    public let artist: String?
    public let isPlaying: Bool

    /// Reads the helper script's output. Returns nil when there is no track or it can't be read.
    public static func read(_ data: Data) -> NowPlaying? {
        struct Answer: Decodable {
            var title: String?
            var artist: String?
            var rate: Double?
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data),
              let title = clean(answer.title) else { return nil }
        return NowPlaying(title: title, artist: clean(answer.artist), isPlaying: (answer.rate ?? 0) > 0)
    }

    private static func clean(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}
