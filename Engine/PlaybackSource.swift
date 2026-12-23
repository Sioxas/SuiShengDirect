import Foundation

struct PlaybackSource: Decodable, Equatable {
    let name: String
    let icon: String?

    var lookupID: String? = nil

    static let catalog: [([String], [String], String)] = [
        (["com.netease.cloudmusic"], ["网易云音乐", "网易云", "網易雲音樂", "NetEase Cloud Music"], "Netease"),
        (["com.kugou.kugou1002"], ["酷狗音乐", "酷狗", "酷狗音樂", "Kugou Music"], "Kugou"),
        (["com.apple.Music", "com.apple.TVMusic"], ["Apple Music"], "AppleMusic"),
        (["com.spotify.client"], ["Spotify"], "Spotify"),
        (["com.soda.music"], ["汽水音乐", "汽水音樂"], "SodaMusic"),
        (["com.tencent.QQMusic"], ["QQ音乐", "QQ音樂", "QQMusic"], "QQMusic"),
        (["com.yeelion.kwplayer"], ["酷我音乐", "酷我", "酷我音樂"], "Kuwo"),
        (["com.migu.migumobilemusic"], ["咪咕音乐", "咪咕音樂"], "Migu"),
        (["com.baidu.TingIPhone"], ["千千音乐", "千千音樂"], "Qianqian"),
        (["com.wenyu.bodian"], ["波点音乐", "波點音樂"], "Bodian"),
        (["com.kugou.kgyouth"], ["酷狗概念版"], "KugouYouth"),
        (["com.google.ios.youtubemusic"], ["YouTube Music", "YT Music"], "YouTubeMusic"),
        (["com.aspiro.TIDAL"], ["TIDAL"], "Tidal"),
        (["com.deezer.Deezer"], ["Deezer"], "Deezer"),
        (["com.soundcloud.TouchApp"], ["SoundCloud"], "SoundCloud"),
        (["com.pandora"], ["Pandora"], "Pandora"),
        (["com.amazon.mp3.AmazonCloudPlayer"], ["Amazon Music"], "AmazonMusic"),
        (["com.qobuz.music"], ["Qobuz"], "Qobuz"),
        (["tv.plex.labs.plexamp"], ["Plexamp"], "Plexamp"),
        (["com.bandcamp.iosapp"], ["Bandcamp"], "Bandcamp"),
        (["tw.com.skysoft.iPhone"], ["KKBOX"], "KKBOX"),
        (["com.tencent.joox"], ["JOOX", "JOOX音樂"], "Joox"),
        (["com.apple.podcasts"], ["Apple Podcasts", "Apple 播客"], "ApplePodcasts"),
        (["com.gemd.iting"], ["喜马拉雅", "喜馬拉雅"], "Ximalaya"),
        (["app.podcast.cosmos"], ["小宇宙"], "Xiaoyuzhou")
    ]
    private static func normalize(_ s: String) -> String {
        s.lowercased().filter { !$0.isWhitespace }
    }
    private static let byID = Dictionary(uniqueKeysWithValues: catalog.flatMap { ids, names, icon in
        ids.map { ($0.lowercased(), Self(name:names[0],icon:icon)) }
    })
    private static let byName = Dictionary(uniqueKeysWithValues: catalog.flatMap { _, names, icon in
        names.map { (normalize($0), Self(name:names[0],icon:icon)) }
    })
    static func resolve(bundle: String, hierarchy: [String] = [], parent: String = "", display: String = "") -> Self? {
        let ids = hierarchy + [parent, bundle]
        for id in ids {
            if let source = byID[id.lowercased()] { return source }
        }
        let name = display.trimmingCharacters(in:.whitespacesAndNewlines)
        let key = normalize(name)
        if let source = byName[key] { return source }
        guard !["","airplay","隔空播放","defaultplayer","tvairplay","tvairplayd"].contains(key) else { return nil }
        let lookup = ids.first { $0.contains(".") && !$0.lowercased().hasPrefix("com.apple.") && $0.count < 180 }
        return Self(name:String(name.prefix(64)),icon:nil,lookupID:lookup)
    }
}

// MRP sends updates for background clients too. Keep each receiver's identities
// separate and only expose the one bound to the current playback client.
struct PlaybackSources {
    private var clients = [String:PlaybackSource]()

    func source(for bundle: String) -> PlaybackSource? {
        clients[bundle] ?? PlaybackSource.resolve(bundle:bundle)
    }

    mutating func update(_ client: PB, fallback: String = "", replace: Bool = false) {
        let bundle = client.s(2)
        guard !bundle.isEmpty else { return }
        let reported = client.s(7)
        let app = PlaybackSource.resolve(bundle:bundle, hierarchy:client.field8Strings, parent:client.s(3),
                                         display:reported.isEmpty ? fallback : reported)
        if !replace, app?.icon == nil, clients[bundle]?.icon != nil { return }
        if !replace, app?.lookupID == nil, clients[bundle]?.lookupID != nil { return }
        if replace || app != nil { clients[bundle] = app }
    }
}
