import Foundation
import TVServices

final class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent() async -> (any TVTopShelfContent)? {
        guard let song = await Self.currentSong(), !Task.isCancelled else { return nil }
        // The Home Screen cannot read files inside the extension's private container.
        let banner = autoreleasepool { Banner.render(song) }
        guard let url = URL(string:"data:image/jpeg;base64," + banner.jpeg.base64EncodedString()) else { return nil }
        let item = TVTopShelfCarouselItem(identifier:banner.id)
        item.title = song.title
        item.contextTitle = [song.artist,song.device,"随声"].filter { !$0.isEmpty }.joined(separator:" · ")
        item.expirationDate = song.expires
        item.setImageURL(url,for:.screenScale1x)
        item.setImageURL(url,for:.screenScale2x)
        item.displayAction = TVTopShelfAction(url:URL(string:"suisheng-direct://player")!)
        return TVTopShelfCarouselContent(style:.actions,items:[item])
    }

    @MainActor private static func currentSong() async -> ShelfSong? {
        let cached = ShelfSong.cached()
        if let cached, cached.cover != nil, Date().timeIntervalSince(cached.recorded) < 6 { return cached }
        let house = House()
        house.begin()
        defer { house.end() }
        var live: ShelfSong?
        let start = ProcessInfo.processInfo.systemUptime
        while !Task.isCancelled && ProcessInfo.processInfo.systemUptime - start < 3.4 {
            if let (playback,data) = house.snapshot(), let song = ShelfSong(playback,data) {
                live = song
                if data != nil && ProcessInfo.processInfo.systemUptime - start > 0.55 { return song }
            }
            try? await Task.sleep(for:.milliseconds(80))
        }
        if Task.isCancelled { return nil }
        if let live { return live }
        if house.devices.contains(where: { $0.status == "已暂停" }) { return nil }
        return cached
    }
}
