import UIKit
import TVServices
import Security
import ImageIO

struct ShelfSong: Codable {
    let title: String
    let artist: String
    let device: String
    let cover: Data?
    let recorded: Date
    let expires: Date

    init?(_ playback: Playback, _ image: Data?) {
        guard let title = playback.title, !title.isEmpty, playback.status == "Playing" else { return nil }
        self.title = title
        artist = playback.artist ?? ""
        device = playback.device ?? ""
        recorded = Date()
        let left = (playback.duration ?? 0) - (playback.position ?? 0)
        expires = recorded.addingTimeInterval(left > 0 ? min(900,left+1) : 55)
        cover = image
    }
    static func thumbnail(_ data: Data, size: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData,nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceCreateThumbnailWithTransform:true,
                kCGImageSourceThumbnailMaxPixelSize:size] as CFDictionary) else { return nil }
        return UIImage(cgImage:cg)
    }
    // A single short-lived, device-local snapshot. No access to the network is
    // needed when the user goes straight from the player to the Home Screen.
    private static var query: [String:Any] {
        [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:"local.airlyrics.direct.shelf",
         kSecAttrAccount as String:"latest"]
    }
    static func cached() -> Self? {
        var q = query
        q[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&value) == errSecSuccess,
              let data = value as? Data, let result = try? PropertyListDecoder().decode(Self.self,from:data),
              result.expires > Date(), Date().timeIntervalSince(result.recorded) < 60 else { return nil }
        return result
    }
    static func publish(_ playback: Playback, art: Data?) {
        guard let song = Self(playback,art.flatMap { thumbnail($0,size:400)?.jpegData(compressionQuality:0.72) }),
              let bytes = try? PropertyListEncoder().encode(song) else {
            if SecItemDelete(query as CFDictionary) == errSecSuccess { TVTopShelfContentProvider.topShelfContentDidChange() }
            return
        }
        let attrs: [String:Any] = [kSecValueData as String:bytes,
            kSecAttrAccessible as String:kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(query as CFDictionary,attrs as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(query.merging(attrs){$1} as CFDictionary,nil) }
        Diagnostics.note("Top Shelf snapshot · \(status) · \(bytes.count) bytes")
        TVTopShelfContentProvider.topShelfContentDidChange()
    }
}
