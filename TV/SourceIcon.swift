import SwiftUI

struct SourceIcon: View {
    let origin: PlaybackSource
    let side: CGFloat
    let online: Bool
    @State private var remote: UIImage?
    private static let cache = NSCache<NSString, UIImage>()
    private static let session = URLSession(configuration:.ephemeral)

    var body: some View {
        Group {
            if let icon = origin.icon {
                Image(icon).resizable()
            } else if online, let remote {
                Image(uiImage:remote).resizable()
            } else {
                Image(systemName:"music.note").font(.system(size:side * 0.68,weight:.medium))
            }
        }
        .frame(width:side,height:side)
        .clipShape(RoundedRectangle(cornerRadius:side * 0.23,style:.continuous))
        .accessibilityHidden(true)
        .task(id:online ? origin.lookupID : nil) {
            remote = nil
            guard online, origin.icon == nil, let id = origin.lookupID else { return }
            if let image = Self.cache.object(forKey:id as NSString) { remote = image; return }
            guard let image = await Self.lookup(id), !Task.isCancelled else { return }
            Self.cache.countLimit = 40
            Self.cache.setObject(image,forKey:id as NSString)
            remote = image
        }
    }

    private static func lookup(_ id:String) async -> UIImage? {
        struct ResultSet: Decodable {
            struct App: Decodable { let bundleId:String; let artworkUrl100:URL }
            let results:[App]
        }
        for country in ["cn","us"] {
            var parts = URLComponents(string:"https://itunes.apple.com/lookup")!
            parts.queryItems = [URLQueryItem(name:"bundleId",value:id),URLQueryItem(name:"country",value:country)]
            guard !Task.isCancelled, let url = parts.url,
                  let (data,_) = try? await session.data(for:URLRequest(url:url,timeoutInterval:4)),
                  let result = try? JSONDecoder().decode(ResultSet.self,from:data),
                  let artwork = result.results.first(where:{$0.bundleId == id})?.artworkUrl100,
                  artwork.scheme == "https", artwork.host?.hasSuffix(".mzstatic.com") == true,
                  let (bytes,_) = try? await session.data(for:URLRequest(url:artwork,timeoutInterval:4)),
                  let image = UIImage(data:bytes) else { continue }
            return image
        }
        return nil
    }
}
