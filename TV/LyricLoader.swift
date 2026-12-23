import Foundation

/// Called by the main-run-loop playback snapshot. Network requests are made
/// only for the visible track and never for the current line of a live feed.
@MainActor
final class LyricLoader {
    private var song: Lyrics.Track?
    private var current: Lyrics.Sheet?
    private var task: Task<Void,Never>?
    private var cache: [Lyrics.Track: Lyrics.Sheet] = [:]
    private var retryAfter = Date.distantPast
    private var serial = 0

    func reset() {
        guard song != nil else { return }
        serial += 1
        task?.cancel()
        task = nil
        song = nil
        current = nil
        retryAfter = .distantPast
    }

    func apply(to playback: inout Playback, online: Bool) {
        guard online, let title = playback.title, let artist = playback.artist,
              !title.isEmpty, !artist.isEmpty, let duration = playback.duration, duration > 0 else {
            reset()
            return
        }
        let key = Lyrics.Track(title:title, artist:artist, duration:Int(duration.rounded()))
        if key != song {
            reset()
            song = key
            current = cache[key]
        }
        if let current {
            playback.lines = current.lines
            playback.lyricSource = current.source
            return
        }
        if task == nil && Date() >= retryAfter {
            let token = serial
            task = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(550)) } catch { return }
                let sheet = await Lyrics.lookup(key)
                guard let self, !Task.isCancelled, serial == token, song == key else { return }
                task = nil
                if let sheet {
                    if cache.count >= 20, let oldest = cache.keys.first { cache[oldest] = nil }
                    cache[key] = sheet
                    current = sheet
                    Diagnostics.note("同步歌词 · \(sheet.source) · \(sheet.lines.count) 行")
                } else {
                    retryAfter = Date().addingTimeInterval(90)
                    Diagnostics.note("未匹配同步歌词，保留投放端歌词")
                }
            }
        }
        if playback.lines.isEmpty && task != nil { playback.lyricSource = "正在匹配歌词" }
    }
}
