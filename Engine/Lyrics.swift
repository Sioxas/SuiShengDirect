import Foundation

struct Lyric: Decodable, Equatable {
    let time: Double
    let text: String
}

enum Lyrics {
    struct Sheet {
        let source: String
        let lines: [Lyric]
    }
    struct Track: Hashable {
        let title: String
        let artist: String
        let duration: Int
        private var singers: [String] {
            Lyrics.singers(artist)
        }
        var queryArtist: String { singers.first ?? artist }
        func matches(_ name: String, _ artists: [String], _ milliseconds: Int) -> Bool {
            guard key(title) == key(name), !key(name).isEmpty else { return false }
            let gap = abs(Double(milliseconds)/1000 - Double(duration))
            guard duration > 0, gap <= min(6, max(3, Double(duration)*0.02)) else { return false }
            let names = Set(artists.flatMap(Lyrics.singers).map(key).filter { !$0.isEmpty })
            return !names.isDisjoint(with: singers.map(key))
        }
    }

    static func simplified(_ text: String) -> String {
        text.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? text
    }
    private static func singers(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: ",，、/;；&"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    private static func key(_ text: String) -> String {
        simplified(text).lowercased().filter { $0.isLetter || $0.isNumber }
    }
    private static let stamp = try! NSRegularExpression(pattern: #"\[(\d{1,3}):([0-5]?\d)(?:[.:](\d{1,3}))?\]"#)
    private static let offset = try! NSRegularExpression(pattern: #"(?i)\[offset:\s*([+-]?\d+)\]"#)
    private static let credits = try! NSRegularExpression(pattern: #"^(作[词曲]|词曲|编曲|词|曲|制作人|录音|监制|混音|母带|和声|出品|发行|原唱|作词人|作曲人|企划|统筹|吉他|策划|贝斯|封面|录音师|混音师|母带工程师)\s*[:：]"#)
    static func parse(_ raw: String, duration: Int) -> [Lyric] {
        guard raw.utf8.count < 256000 else { return [] }
        let lrc = simplified(raw) as NSString
        let match = offset.firstMatch(in: lrc as String, range:NSRange(location:0,length:lrc.length))
        let correction = match.flatMap { Double(lrc.substring(with:$0.range(at:1))) } ?? 0
        var entries = [Int:String]()
        for value in (lrc as String).split(whereSeparator: \.isNewline) {
            let row = String(value) as NSString
            let stamps = stamp.matches(in: row as String, range:NSRange(location:0,length:row.length))
            guard let last = stamps.last else { continue }
            let text = row.substring(from:NSMaxRange(last.range)).trimmingCharacters(in:.whitespaces)
            guard !text.isEmpty, text.count < 500,
                  credits.firstMatch(in:text, range:NSRange(text.startIndex...,in:text)) == nil else { continue }
            for stamp in stamps {
                func field(_ n: Int) -> String {
                    let range = stamp.range(at:n)
                    return range.location == NSNotFound ? "" : row.substring(with:range)
                }
                guard let min = Int(field(1)), let sec = Int(field(2)) else { continue }
                let fraction = Int((field(3)+"000").prefix(3)) ?? 0
                let ms = Double((min * 60 + sec) * 1000 + fraction) - correction
                if ms >= -1000 && ms < Double(duration)*1000 {
                    let time = max(0,Int(ms))
                    if entries[time] == nil { entries[time] = text }
                }
            }
        }
        return entries.sorted { $0.key < $1.key }.map { Lyric(time:Double($0.key)/1000, text:$0.value) }
    }

    private static let session = URLSession(configuration: .ephemeral)
    private static func get<T: Decodable>(_ endpoint: String, _ params: [String:String]) async throws -> T {
        try Task.checkCancellation()
        var parts = URLComponents(string:endpoint)!
        parts.queryItems = params.map { URLQueryItem(name:$0.key, value:$0.value) }
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of:"+", with:"%2B")
        guard let url = parts.url else { throw URLError(.badURL) }
        var req = URLRequest(url:url, timeoutInterval:5)
        req.setValue("SuiSheng/0.2 (tvOS)", forHTTPHeaderField:"User-Agent")
        let (data, response) = try await session.data(for:req)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 2_000_000 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from:data)
    }
    static func netease(_ track: Track) async throws -> Sheet? {
        struct Results: Decodable {
            struct Song: Decodable {
                struct Artist: Decodable { let name: String }
                let id: Int64
                let name: String
                let duration: Int
                let artists: [Artist]
            }
            struct Page: Decodable { let songs: [Song] }
            let result: Page
        }
        struct Response: Decodable {
            struct LRC: Decodable { let lyric: String }
            let lrc: LRC?
        }
        let query = simplified(track.title + " " + track.queryArtist)
        let page: Results = try await get("https://music.163.com/api/search/get/web",
                                          ["s":query,"type":"1","limit":"12","offset":"0"])
        let candidates = page.result.songs.filter { track.matches($0.name,$0.artists.map(\.name),$0.duration) }
        for song in candidates.prefix(2) {
            let result: Response = try await get("https://music.163.com/api/song/lyric",
                                                  ["id":String(song.id),"lv":"-1","kv":"-1","tv":"-1"])
            let lines = parse(result.lrc?.lyric ?? "", duration:track.duration)
            if lines.count >= 3 { return Sheet(source:"网易云音乐",lines:lines) }
        }
        return nil
    }
    static func kugou(_ track: Track) async throws -> Sheet? {
        struct Page: Decodable {
            struct Candidate: Decodable {
                let id, accesskey, singer, song: String
                let duration: Int
            }
            let candidates: [Candidate]
        }
        struct Response: Decodable { let content: String }
        let query = simplified(track.queryArtist+" - "+track.title)
        let page: Page = try await get("https://lyrics.kugou.com/search",
                                      ["keyword":query,"duration":String(track.duration*1000),"client":"pc","man":"yes","ver":"1"])
        let candidates = page.candidates.filter { track.matches($0.song,[$0.singer],$0.duration) }
        for item in candidates.prefix(2) {
            let result: Response = try await get("https://lyrics.kugou.com/download",
                ["id":item.id,"accesskey":item.accesskey,"fmt":"lrc","charset":"utf8","client":"pc","ver":"1"])
            guard let data = Data(base64Encoded:result.content), let raw = String(data:data,encoding:.utf8) else { continue }
            let lines = parse(raw,duration:track.duration)
            if lines.count >= 3 { return Sheet(source:"酷狗音乐",lines:lines) }
        }
        return nil
    }
    static func lookup(_ track: Track) async -> Sheet? {
        if let result = try? await netease(track) { return result }
        guard !Task.isCancelled else { return nil }
        return try? await kugou(track)
    }
}
