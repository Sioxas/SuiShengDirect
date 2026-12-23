import Foundation

struct Receiver: Identifiable, Decodable {
    let id: String
    let name: String
    let status: String

    static func symbol(_ id: String?) -> String {
        switch id?.components(separatedBy: ":").first {
        case "homepod": return "homepod.fill"
        case "kef": return "hifispeaker.2.fill"
        default: return "appletv.fill"
        }
    }

    var description: String {
        switch status {
        case "Playing": return "播放中"
        case "Paused": return "已暂停"
        case "Connecting": return "连接中"
        case "Offline": return "离线"
        case "Loading", "Seeking": return "加载中"
        default: return status
        }
    }
}

struct Playback: Decodable {
    var status: String
    var lines: [Lyric] = []
    var title: String?
    var artist: String?
    var album: String?
    var art: String?
    var position: Double?
    var duration: Double?
    var lyricSource: String?
    var upcoming: [String]?
    var spectrum: [Int]?
    var deviceID: String?
    var device: String?
    var playingOn: [String]?
    var devices: [Receiver]?
    var originApp: PlaybackSource?
}

