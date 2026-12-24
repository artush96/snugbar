import Foundation
import ZonePadCore

/// The position of whatever is playing, in any app that shows up in macOS's Now Playing.
///
/// Since macOS 15.4 only Apple's own programs may read it, so a short script in `osascript` does that. Any app may
/// still ask for a jump. Both are private parts of macOS, so either may stop working: then the slider does nothing.
enum NowPlaying {
    private typealias SetElapsedTime = @convention(c) (Double) -> Void

    private static let tool = URL(filePath: "/usr/bin/osascript")
    private static let timeout = Duration.seconds(2)

    /// Reads times only, never what is playing.
    private static let script = """
        ObjC.import('Foundation');
        function run() {
          $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
          const request = $.NSClassFromString('MRNowPlayingRequest');
          const info = request.localNowPlayingItem.nowPlayingInfo;
          const read = (key) => info.valueForKey('kMRMediaRemoteNowPlayingInfo' + key);
          const age = request.localIsPlaying ? -read('Timestamp').timeIntervalSinceNow : 0;
          const rate = Number(read('PlaybackRate').js ?? 1);
          return JSON.stringify({
            position: Number(read('ElapsedTime').js) + age * rate, duration: Number(read('Duration').js)
          });
        }
        """

    private static let setElapsedTime: SetElapsedTime? = {
        let path = "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote"
        guard let handle = dlopen(path, RTLD_NOW), let symbol = dlsym(handle, "MRMediaRemoteSetElapsedTime")
        else { return nil }
        return unsafeBitCast(symbol, to: SetElapsedTime.self)
    }()

    /// Nil when nothing plays or it has no length.
    static func read() async -> MediaTime? {
        guard let text = await CommandTool.run(tool, ["-l", "JavaScript", "-e", script], timeout: timeout)
        else { return nil }
        return parse(text)
    }

    static func parse(_ text: String) -> MediaTime? {
        struct Answer: Decodable { let position, duration: Double }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: Data(text.utf8)) else { return nil }
        return MediaTime(position: answer.position, duration: answer.duration)
    }

    static func jump(to time: MediaTime) {
        setElapsedTime?(time.position)
    }
}
