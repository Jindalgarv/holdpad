import CTrackpad
import Foundation
import HoldPadCore

/// Receives finger positions from every trackpad and passes them on, on the main thread.
@MainActor
enum TrackpadReader {
    static var onFrame: ([PadTouch], Int) -> Void = { _, _ in }

    /// Starts or restarts listening. Returns how many trackpads there are,
    /// or -1 if this version of macOS doesn't offer them.
    static func start() -> Int32 {
        HPTrackpadStart(receiveFrame)
    }
}

/// Called by the private framework on its own thread.
private func receiveFrame(device: Int64, touches: UnsafePointer<HPTouch>, count: Int32) {
    let fingers = (0..<Int(count)).map { index -> PadTouch in
        let touch = touches[index]
        return PadTouch(id: Int(touch.identifier), point: PadPoint(x: Double(touch.x), y: Double(touch.y)))
    }
    DispatchQueue.main.async {
        MainActor.assumeIsolated { TrackpadReader.onFrame(fingers, Int(device)) }
    }
}
