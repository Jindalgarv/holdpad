import Foundation
import HoldPadCore

/// Asks macOS what is playing, in any app.
///
/// Since macOS 15.4 only Apple's own programs can read this, so short scripts run in Apple's
/// osascript. If that ever stops working, the answer is simply nil and the pad shows nothing.
enum NowPlayingReader {
    /// Give up after this many seconds.
    private static let timeLimit = 3.0

    /// Calls back on the main thread.
    static func read(_ finish: @escaping @MainActor (NowPlaying?) -> Void) {
        run(trackScript) { data in finish(NowPlaying.read(data)) }
    }

    /// Looks up the cover separately, because it can be slow or missing. Calls back on the main thread.
    static func readArtwork(for track: NowPlaying, _ finish: @escaping @MainActor (Data?) -> Void) {
        struct Answer: Decodable {
            var title: String?
            /// Arrives as base64 text, which JSONDecoder turns back into data.
            var image: Data?
        }
        run(artworkScript) { data in
            let answer = try? JSONDecoder().decode(Answer.self, from: data)
            // The track may have changed since its title was read.
            let title = answer?.title?.trimmingCharacters(in: .whitespacesAndNewlines)
            finish(title == track.title ? answer?.image : nil)
        }
    }

    private static func run(_ script: String, _ finish: @escaping @MainActor (Data) -> Void) {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", script]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return
        }
        DispatchQueue.global().async {
            // Read while the script runs: a cover is bigger than a pipe can hold.
            let data = output.fileHandleForReading.readDataToEndOfFile()
            DispatchQueue.main.async {
                MainActor.assumeIsolated { finish(data) }
            }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeLimit) {
            if process.isRunning { process.terminate() }
        }
    }

    // MARK: Scripts

    private static let trackScript = """
    function run() {
        try {
            const framework = $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/');
            framework.load;
            const info = $.NSClassFromString('MRNowPlayingRequest').localNowPlayingItem.nowPlayingInfo;
            const read = key => ObjC.unwrap(info.valueForKey('kMRMediaRemoteNowPlayingInfo' + key));
            return JSON.stringify({
                title: String(read('Title') || ''),
                artist: String(read('Artist') || ''),
                rate: Number(read('PlaybackRate') || 0)
            });
        } catch (error) {
            return '{}';
        }
    }
    """

    /// Some apps attach the cover to the track. Others only hand it over when asked, which needs a callback.
    /// JavaScript can't pass that callback to a private framework directly, so NSPredicate, which also
    /// takes one, turns it into a form that works.
    private static let artworkScript = """
    function run() {
        try {
            ObjC.import('Foundation');
            ObjC.bindFunction('objc_msgSend', ['void', ['id', 'selector', 'id', 'id']]);
            const framework = $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/');
            framework.load;
            const missing = value => {
                try { return value === undefined || value === null || value.isNil(); } catch (error) { return false; }
            };
            const Request = $.NSClassFromString('MRNowPlayingRequest');
            const info = Request.localNowPlayingItem.nowPlayingInfo;
            const title = String(ObjC.unwrap(info.valueForKey('kMRMediaRemoteNowPlayingInfoTitle')) || '');
            let image = info.objectForKey('kMRMediaRemoteNowPlayingInfoArtworkData');

            if (missing(image)) {
                const request = Request.alloc.initWithPlayerPath(Request.localNowPlayingPlayerPath);
                const selector = $.NSSelectorFromString('requestNowPlayingItemArtworkWithCompletion:');
                if (request.respondsToSelector(selector)) {
                    let isDone = false;
                    let artwork = null;
                    const callback = ObjC.block(['void', ['id', 'id']], (result, problem) => {
                        artwork = result;
                        isDone = true;
                    });
                    const holder = $.NSPredicate.predicateWithBlock(callback);
                    $.objc_msgSend(request, selector, holder.valueForKey('block'), null);
                    const deadline = $.NSDate.dateWithTimeIntervalSinceNow(2);
                    while (!isDone && Number(deadline.timeIntervalSinceNow) > 0) {
                        $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(0.02));
                    }
                    if (!missing(artwork)) {
                        const hasData = artwork.respondsToSelector($.NSSelectorFromString('imageData'));
                        image = hasData ? artwork.imageData : artwork;
                    }
                }
            }
            if (missing(image)) { return '{}'; }
            return JSON.stringify({ title: title, image: ObjC.unwrap(image.base64EncodedStringWithOptions(0)) });
        } catch (error) {
            return '{}';
        }
    }
    """
}
