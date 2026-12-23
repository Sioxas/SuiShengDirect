import SwiftUI
import ImageIO


@main struct AirLyricsApp: App {
    var body: some Scene { WindowGroup { PlayerScreen() } }
}

struct PlayerScreen: View {
    @StateObject private var house=House()
    @State private var loader = LyricLoader()
    @AppStorage("lookupIcons") private var lookupIcons = false
    @AppStorage("onlineLyrics") private var onlineLyrics = true
    @AppStorage("keepAwake") private var keepAwake = true
    @State private var lyrics = LyricWindow()
    @State private var settings = false
    @State private var lastBannerKey: String?
    @State private var lastBannerArtwork: Data?
    @State private var lastBannerChange = Date.distantPast
    @State private var pairing = false
    @State private var playback = Playback(status: "等待播放")
    @State private var artwork: UIImage?
    @State private var backdrop: UIImage?
    @State private var artworkID: URL?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var hue = SIMD3<Float>(0.53, 0.77, 1)
    private var playing: Bool { playback.title != nil && playback.status == "Playing" }

    private var phrase: String? {
        guard let position = playback.position else { return playback.lines.first?.text }
        return playback.lines.last(where: { $0.time <= position })?.text
    }

    private func openSettings() {
        pairing = false
        settings = true
    }

    private func wallTime(_ date: Date) -> String {
        #if targetEnvironment(simulator)
        if let test = ProcessInfo.processInfo.environment["WALL_TIME"], test.count == 5 { return test }
        #endif
        let time = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", time.hour ?? 0, time.minute ?? 0)
    }

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let time = wallTime(tick.date)
            let light = Light(hour: Int(time.prefix(2)) ?? 0)
            ZStack {
                Color.black
                if playing {
                    CoverBackdrop(thumbnail: backdrop, artworkID: artworkID)
                } else {
                    Wallpaper(light: light).id(light)
                }
                Silk(tint: playing ? hue : light.color, intensity: playing ? 0.73 : light.power,
                     playing: playing, phrase: playing ? phrase : nil, position: playback.position,
                     spectrum: playback.spectrum)
                    .allowsHitTesting(false).accessibilityHidden(true)
                if playing {
                    player
                } else {
                    Button(action: openSettings) { WallClock(time: time, light: light) }
                        .buttonStyle(CoverButtonStyle())
                        .accessibilityLabel(Text(time + "，连接设置"))
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 2.8), value: light)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.9), value: playing)
            .ignoresSafeArea()
        }
        .ignoresSafeArea()
        .onChange(of: scenePhase == .active && keepAwake, initial: true) { _, enabled in
            UIApplication.shared.isIdleTimerDisabled = enabled
        }
        .onOpenURL { url in
            if url.scheme == "suisheng-direct" { settings = false }
        }
        .onChange(of:scenePhase) { _, phase in
            if phase == .background, playing, Date().timeIntervalSince(lastBannerChange) > 4 {
                ShelfSong.publish(playback,art:lastBannerArtwork)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $settings) {
            if pairing {
                LocalPairing(onSuccess: {
                    house.end()
                    house.begin()
                    settings = false
                }, onCancel: { pairing = false })
            } else {
                ScrollView {
                    VStack(alignment: .leading,spacing:20) {
                        Text("随声 · 直连").font(.title)
                        ForEach(playback.devices ?? house.devices){ d in
                            HStack {
                                Label(d.name,systemImage: Receiver.symbol(d.id))
                                Spacer()
                                Text(d.status).foregroundStyle(d.status=="播放中" ? Color.green:Color.secondary)
                            }
                        }
                        Toggle("在线匹配简体歌词", isOn:$onlineLyrics)
                        Text("优先在网易云音乐搜索，未匹配时使用酷狗音乐。关闭后只显示投放端的歌词。")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        if let source = playback.lyricSource {
                            Text("当前歌词 · " + source).font(.caption)
                        }
                        Toggle("在线查找其他应用图标",isOn:$lookupIcons)
                        Text("已内置常用播放器图标。开启后，仅将未收录应用的标识发给 Apple 查询图标。")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        Toggle("打开时保持屏幕常亮",isOn:$keepAwake)
                        Button(PairRecord.load() == nil ? "配对这台电视" : "重新配对这台电视"){ pairing = true }
                        Button("重新连接"){house.end();house.begin();settings=false}
                        Button("完成"){ settings=false }
                    }.frame(maxWidth:1000).padding()
                }
            }
        }
        .task(id:scenePhase == .background) {
            if scenePhase == .background {loader.reset();house.end();return}
            house.begin()
            while !Task.isCancelled {
                if let (snapshot,data)=house.snapshot(){
                    let key = snapshot.title.map { [$0,snapshot.artist ?? "",snapshot.device ?? "",snapshot.art ?? ""].joined(separator:"|") }
                    if key != lastBannerKey {
                        lastBannerKey = key
                        lastBannerArtwork = data
                        lastBannerChange = Date()
                        ShelfSong.publish(snapshot,art:data)
                    }
                    var next = snapshot
                    loader.apply(to:&next, online:onlineLyrics)
                    if next.art != playback.art {
                        if let data,let cover=UIImage(data:data),
                           let source=CGImageSourceCreateWithData(data as CFData,nil),
                           let tiny=CGImageSourceCreateThumbnailAtIndex(source,0,[
                               kCGImageSourceCreateThumbnailFromImageAlways:true,
                               kCGImageSourceCreateThumbnailWithTransform:true,
                               kCGImageSourceThumbnailMaxPixelSize:8
                           ] as CFDictionary) {
                            hue=tint(from:tiny)
                            artwork=cover
                            backdrop=UIImage(cgImage:tiny)
                            artworkID=URL(string:"cover://"+UUID().uuidString)
                            Diagnostics.note("Rendered · \(Int(cover.size.width)) × \(Int(cover.size.height))")
                        } else {
                            artwork=nil;backdrop=nil;artworkID=nil
                        }
                    }
                    lyrics.update(from:playback,to:next)
                    playback=next
                }
                try? await Task.sleep(for:.milliseconds(300))
            }
        }
    }

    // Use saturated colors from the thumbnail without reading the full cover per frame.
    private func tint(from cg: CGImage) -> SIMD3<Float> {
        let fallback = SIMD3<Float>(0.53, 0.77, 1)
        guard let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8,
                                      bytesPerRow: 32, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return fallback }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: 8, height: 8))
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return fallback }
        defer { withExtendedLifetime(context) {} }
        var sum = SIMD3<Float>.zero
        for i in stride(from: 0, to: 256, by: 4) {
            let rgb = SIMD3(Float(bytes[i]), Float(bytes[i+1]), Float(bytes[i+2])) / 255
            let chroma = rgb.max() - rgb.min()
            sum += rgb * (chroma * chroma + 0.01)
        }
        guard sum.max() > 0.01 else { return fallback }
        return (sum / sum.max()) * 0.82 + SIMD3(repeating: 0.18)
    }

    private var player: some View {
        GeometryReader { bounds in
            let w = bounds.size.width
            let h = bounds.size.height
            let side = min(w * 0.32, h * 0.57)
            VStack(alignment: .leading, spacing: 0) {
                Button(action: openSettings) {
                    Group {
                        if let artwork {
                            Image(uiImage: artwork).resizable().scaledToFill()
                        } else {
                            ZStack {
                                Color.white.opacity(0.08)
                                Image(systemName: "music.note").font(.largeTitle)
                            }
                        }
                    }
                    .frame(width: side, height: side)
                    .clipShape(RoundedRectangle(cornerRadius: side * 0.044))
                    .shadow(color: .black.opacity(0.3), radius: 20, y: 10)
                }
                .buttonStyle(CoverButtonStyle())
                .accessibilityLabel("连接设置")
                Text(playback.title ?? "等待播放")
                    .font(.system(size: h * 0.043, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.top, h * 0.025)
                HStack(alignment: .center, spacing: h * 0.012) {
                    Text([playback.artist, playback.album].compactMap { $0 }
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: h * 0.026))
                    Spacer(minLength: 0)
                    if let device = playback.device {
                        HStack(spacing: h * 0.007) {
                            Image(systemName: (playback.playingOn?.count ?? 0) > 1
                                  ? "airplayaudio" : Receiver.symbol(playback.deviceID))
                            Text(device)
                        }
                        .font(.system(size: h * 0.021, weight: .medium))
                        .fixedSize()
                    }
                }
                .foregroundStyle(.white.opacity(0.78))
                .lineLimit(1).padding(.top, h * 0.004)
                if let position = playback.position, let duration = playback.duration, duration > 0 {
                    let elapsed = min(max(position, 0), duration)
                    ProgressView(value: elapsed, total: duration)
                        .tint(.white).padding(.top, h * 0.016)
                    HStack {
                        Text(clock(elapsed))
                        Spacer()
                        Text("−" + clock(duration - elapsed))
                    }
                    .font(.system(size: h * 0.022)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.7)).padding(.top, h * 0.006)
                }
            }
            .frame(width: side, alignment: .leading)
            .offset(x: w * 0.091, y: h * 0.157)
            lyricPanel(height: h)
                .frame(width: w * 0.43, height: h * 0.7, alignment: .leading)
                .position(x: w * 0.712, y: h * 0.46)
            if let origin = playback.originApp {
                HStack(spacing:h * 0.010) {
                    SourceIcon(origin:origin,side:h * 0.041,online:lookupIcons)
                        .id(origin.lookupID ?? origin.icon ?? origin.name)
                    Text(origin.name)
                        .font(.system(size:h * 0.025, weight:.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .foregroundStyle(.white.opacity(0.92))
                .shadow(color:.black.opacity(0.56), radius:h * 0.005, y:2)
                .frame(maxWidth:w * 0.30)
                .position(x:w * 0.5, y:h * 0.936)
                .allowsHitTesting(false)
                .accessibilityElement(children:.combine)
                .accessibilityLabel("播放来源，" + origin.name)
            }
        }
    }

    private func clock(_ seconds: Double) -> String {
        let n = Int(seconds)
        return String(format: "%d:%02d", n / 60, n % 60)
    }

    @ViewBuilder private func lyricPanel(height: CGFloat) -> some View {
        if playback.title == nil {
            Text(playback.status).font(.title2)
        } else if playback.lines.isEmpty {
            Text(playback.lyricSource == "正在匹配歌词" ? "正在匹配歌词…" : "暂无同步歌词").font(.title2)
        } else if playback.position != nil {
            let step = height * 0.129
            ZStack(alignment: .leading) {
                ForEach(lyrics.rows) { row in
                    let delta = row.id - lyrics.active
                    // Lay out once at full size. Scaling preserves line breaks while moving.
                    Text(row.text)
                        .font(.system(size: height * 0.063, weight: .semibold))
                        .lineLimit(2).minimumScaleFactor(0.68)
                        .modifier(LyricLight(distance: abs(delta), hue: hue, height: height))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .scaleEffect(delta == 0 ? 1 : 2.0 / 3.0, anchor: .leading)
                        .offset(y: CGFloat(delta) * step)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.80, anchor: .leading))
                                .combined(with: .offset(y: step)),
                            removal: .opacity.combined(with: .offset(y: -step * 0.65))))
                }
            }
            .animation(reduceMotion ? nil : .timingCurve(0.30, 0.08, 0.23, 1, duration: 0.50),
                       value: lyrics.active)
            .id(lyrics.generation)
        } else {
            Text("播放端未提供进度").font(.headline)
            ScrollView { Text(playback.lines.map(\.text).joined(separator: "\n\n")) }
        }
    }
}

// Use occurrences rather than text or screen slots as identities. A preview
// keeps its ID when it becomes current, even after the live history fills up.
private struct LyricWindow {
    struct Row: Identifiable {
        let id: Int
        let text: String
    }

    private(set) var rows: [Row] = []
    private(set) var active = -1
    private(set) var generation = 0

    mutating func update(from old: Playback, to next: Playback) {
        let live = next.lyricSource == "投放端实时歌词"
        let jump = (next.position ?? 0) - (old.position ?? 0)
        let sharedRoom = old.playingOn?.contains(where: { next.playingOn?.contains($0) == true }) == true
        let reset = (old.deviceID != next.deviceID && !sharedRoom) ||
            old.title != next.title || old.artist != next.artist ||
            old.album != next.album || old.duration != next.duration ||
            old.lyricSource != next.lyricSource || jump < -1 || jump > 6
        if reset || next.position == nil || next.lines.isEmpty {
            if !rows.isEmpty { generation += 1 }
            rows = []
            active = -1
        }
        guard let position = next.position, let first = next.lines.first else { return }
        if live {
            if rows.first(where: { $0.id == active })?.text != first.text {
                active += 1
            }
            rows = rows.filter { $0.id >= active - 2 && $0.id < active }
            rows.append(Row(id: active, text: first.text))
            for (i, text) in (next.upcoming ?? []).prefix(2).enumerated() {
                rows.append(Row(id: active + 1 + i, text: text))
            }
        } else {
            let index = next.lines.lastIndex { $0.time <= position } ?? -1
            if index < active || index > active + 1 { generation += 1 }
            active = index
            rows = (max(0, index - 2)..<min(next.lines.count, index + 3)).map {
                Row(id: $0, text: next.lines[$0].text)
            }
        }
    }
}

private struct LyricLight: ViewModifier {
    let distance: Int
    let hue: SIMD3<Float>
    let height: CGFloat

    func body(content: Content) -> some View {
        let glow = Color(red: Double(hue.x), green: Double(hue.y), blue: Double(hue.z))
        let edge = height * 0.001
        content.foregroundStyle(.white)
            .background {
                if distance == 0 {
                    // Trace only the glyphs, including when the line wraps or scales.
                    ZStack {
                        content.offset(x: -edge, y: -edge)
                        content.offset(x: edge, y: -edge)
                        content.offset(x: -edge, y: edge)
                        content.offset(x: edge, y: edge)
                    }
                    .foregroundStyle(.black)
                    .compositingGroup()
                    .opacity(0.65)
                    .shadow(color: glow.opacity(0.95), radius: height * 0.005)
                    .shadow(color: glow.opacity(0.55), radius: height * 0.015)
                    .accessibilityHidden(true)
                    .transition(.opacity)
                }
            }
            .opacity(distance == 0 ? 1 : (distance == 1 ? 0.52 : 0.32))
    }
}

private struct CoverButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

private struct CoverBackdrop: View {
    let thumbnail: UIImage?
    let artworkID: URL?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { bounds in
            ZStack {
                Color(red: 0.065, green: 0.095, blue: 0.12)
                if let thumbnail {
                    TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduceMotion)) { frame in
                        let t = reduceMotion ? 0 : frame.date.timeIntervalSinceReferenceDate
                        Image(uiImage: thumbnail)
                            .resizable().interpolation(.high)
                            .frame(width: bounds.size.width * 1.65, height: bounds.size.height * 1.8)
                            .saturation(1.4)
                            .blur(radius: 58, opaque: true)
                            .rotationEffect(.degrees(9 * sin(t / 14)))
                            .offset(x: bounds.size.width * 0.17 * cos(t / 10),
                                    y: bounds.size.height * 0.20 * sin(t / 12))
                    }
                    .id(artworkID)
                    .transition(.opacity)
                }
                LinearGradient(colors: [.black.opacity(0.32), .black.opacity(0.56)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .frame(width: bounds.size.width, height: bounds.size.height)
            .clipped()
            .animation(reduceMotion ? nil : .easeInOut(duration: 1.2), value: artworkID)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
