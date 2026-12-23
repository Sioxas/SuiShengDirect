# 随声·直连

这是安装在「电视」上的独立 tvOS 应用（构建 6），应用标识为 `local.airlyrics.direct`。打开应用后，在同一局域网的 iPad 或 iPhone 上照常用 AirPlay 选输出设备。选中电视上的封面或时钟并按遥控器确认键，可以看连接状态、重新连接或发起本机配对。

## 主屏歌曲预览

将随声放在主屏第一排，焦点停在应用图标上即可查看全屏预览。真机截图 显示于冬然的《其实都没有》。验证时仅运行了主屏扩展，未启动主应用或恢复 Mac mini 服务。

系统向 [Top Shelf 扩展](Shelf/ContentProvider.swift) 请求内容时，扩展复用电视的配对身份，并按需发现音箱、读取播放信息、[绘制横幅](Shelf/Banner.swift)。JPEG 通过内嵌图片 URL 直接交给系统。主应用会在曲目、封面或播放设备变化时通知系统更新，退出到主屏时也会同步最近一次播放信息。主应用和扩展通过本机钥匙串共享最近一份曲目信息及缩略图，最多采用 60 秒内且未到预计结束时间的快照。没有播放数据时回到默认品牌图。

主屏由 tvOS 调度刷新，扩展不会持续在后台监听，因此停在主屏时换歌可能延迟。相关接口见 [Apple TVTopShelfContentProvider](https://developer.apple.com/documentation/tvservices/tvtopshelfcontentprovider) 和 [topShelfContentDidChange()](https://developer.apple.com/documentation/tvservices/tvtopshelfcontentprovider/topshelfcontentdidchange%28%29)。

## 自动发现和同步歌词

日常播放无需开启 Mac。安装和重新签名仍需使用 Xcode。

[Discovery.swift](TV/Discovery.swift) 通过 Bonjour 浏览 `_airplay._tcp`，按型号识别 HomePod、按厂商识别 KEF。按设备标识区分同型号音箱，显示名称来自服务广播。使用广播提供的 IPv4 地址和端口，每 30 秒重新解析，地址变化后只重连发生变化的设备。未发现音箱会自动重试。音箱需与电视在可互通 Bonjour 的局域网。当前版本未支持纯 IPv6 音箱。

默认开启在线匹配。按遥控器确认键进入封面或时钟的设置面板，可查看当前歌词来源，或关闭「在线匹配简体歌词」。仅针对正在显示的歌曲向网易云音乐搜索歌名和主歌手，未取到同步歌词时向酷狗音乐发送歌名、主歌手和时长。按歌名、歌手和时长校验版本。两个来源都不可用时保留投放端提供的实时歌词。没有带时间轴的匹配结果时，无法预览后续歌词。在线接口和曲库可用性会变化。

[歌词解析](Engine/Lyrics.swift) 和 [加载逻辑](TV/LyricLoader.swift) 在电视本机运行。在线和实时歌词都会转为简体，时间轴支持毫秒、同句多个时间戳和全局偏移。换歌时取消旧请求，已匹配的时间轴保留在内存中。

### 2026 年 12 月 17 日升级验证

- 移除桥接后，连续三次冷启动均发现卧室及 KEF 并连上电视本机。未人为更改路由器的 DHCP 租约。
- 《游京》真机截图 和 《春如旧》真机截图 分别对应网易云音乐的 52 行和 44 行同步歌词。两台音箱组合播放时，电视随换歌更新封面和歌词。
- Mac 上使用相同 Swift 代码分别测试网易云和酷狗，《书里说》《花蛊》《如果我们在余生相遇·双鱼座》《择日飞仙》均有同步歌词。[检查程序](Tests/LyricsChecks.swift) 可在工程目录内执行，默认会向两家服务查询这四首歌。

```sh
swiftc Engine/Lyrics.swift Tests/LyricsChecks.swift -o /tmp/SuiShengLyricsChecks
/tmp/SuiShengLyricsChecks
```

## 首版独立应用的真机记录

使用 iPad Air 3 的汽水音乐，依次切换 AirPlay 输出。每次单选均在同一次应用运行内完成，切换后没有重新启动随声。进度为电视收到的多个样本，截图是其中一个时刻。三种输出都读到了当前歌词、曲目、歌手、封面及进度。

| 输出 | 曲目 | 进度样本 | 封面 |
| --- | --- | --- | --- |
| 电视 | 书里说 · 鱼儿七 | 2:07 → 2:20 | 600 × 600 |
| 卧室 HomePod | 花蛊 · 一只白羊 | 0:02 → 1:25 | 600 × 600 |
| KEF LSX II | 如果我们在余生相遇·双鱼座 · 是二哈ya, RE-D | 0:02 → 0:17 | 800 × 800 |

更新安装后重新启动，Apple TV 本机沿用钥匙串身份，HomePod 与 KEF 两路同时报告同一首歌，均到达 1:22。关闭诊断模式再启动后，组合画面 显示「卧室 + KEF」和 1:34。配对首次使用了临时开发输入通道，已移除。新增的遥控器配对界面已通过编译，未清除现有配对来重测该界面。

## 播放信息来自哪里

- [House.swift](TV/House.swift) 并行连接电视本机和发现的各个接收端。电视通过回环地址访问自己。
- [Session.swift](Engine/Session.swift) 为电视和 HomePod 建立 AirPlay 2 专用 MRP 数据流。KEF 使用 AirPlay 2 MRP Relay，电视经音箱与 iPad 上的播放器交换播放信息。此路径依赖发送端支持中继。这里没有单独测试旧式裸 TCP MRP。
- [Listener.swift](Engine/Listener.swift) 追踪活跃播放器，按曲目请求封面，并根据时间戳推进进度。优先显示最近开始播放的一路。分组需要两台设备都报告播放，且分组、曲目和进度相符。
- [Pairing.swift](Engine/Pairing.swift) 将电视配对身份保存在这台 Apple TV 的钥匙串中。外部音箱使用临时会话。普通启动不记录播放日志。开发时添加启动参数 `--diagnostics` 才会在本机缓存最近 150 行诊断信息，包括曲名。再次正常启动并建立连接后会清除该缓存。

## 适用范围

- 本次验证的是应用在前台显示 AirPlay 音乐。进入后台会断开，回到前台会重新连接。主屏预览由独立扩展在系统请求时短暂连接。QQ 音乐本次未实测。
- [Xcode 工程](SuiShengDirect.xcodeproj) 包含 Swift 源码、界面资源和 [BigInt 5.7.0](Vendor/LICENSE.md)。选择原签名团队和目标 Apple TV 构建安装即可，不需要运行 Python 桥接。当前开发签名于北京时间 2026 年 12 月 24 日 23:02 到期，届时需要用 Xcode 重新签名安装。

## 播放来源

播放页底部居中标注当前播放器。优先使用当前客户端关联的应用标识，缺失时用显示名称匹配。下列图标来自对应 App Store 商品页，打包在应用内，离线也能显示。

[网易云音乐](https://apps.apple.com/cn/app/%E7%BD%91%E6%98%93%E4%BA%91%E9%9F%B3%E4%B9%90-%E6%95%B0%E4%BA%BF%E9%9F%B3%E4%B9%90%E7%95%85%E5%90%AC/id590338362) · [酷狗音乐](https://apps.apple.com/cn/app/%E9%85%B7%E7%8B%97%E9%9F%B3%E4%B9%90-%E5%B0%B1%E6%98%AF%E6%AD%8C%E5%A4%9A/id472208016) · [Apple Music](https://apps.apple.com/us/app/apple-music/id1108187390) · [Spotify](https://apps.apple.com/us/app/spotify-music-and-podcasts/id324684580) · [汽水音乐](https://apps.apple.com/cn/app/%E6%B1%BD%E6%B0%B4%E9%9F%B3%E4%B9%90-%E9%9A%8F%E6%97%B6%E5%90%AC%E5%A5%BD%E6%AD%8C/id1605585211) · [QQ音乐](https://apps.apple.com/cn/app/qq%E9%9F%B3%E4%B9%90-%E5%90%AC%E6%88%91%E6%83%B3%E5%90%AC/id414603431) · [酷我音乐](https://apps.apple.com/cn/app/%E9%85%B7%E6%88%91%E9%9F%B3%E4%B9%90-%E5%A5%BD%E9%9F%B3%E8%B4%A8%E7%94%A8%E9%85%B7%E6%88%91/id588673713) · [咪咕音乐](https://apps.apple.com/cn/app/%E5%92%AA%E5%92%95%E9%9F%B3%E4%B9%90-%E7%95%85%E5%90%AC%E9%9F%B3%E4%B9%90-%E6%8D%A2%E5%BD%A9%E9%93%83/id725215315) · [千千音乐](https://apps.apple.com/cn/app/%E5%8D%83%E5%8D%83%E9%9F%B3%E4%B9%90-%E5%90%AC%E8%A7%81%E4%BD%A0%E7%9A%84%E4%B8%96%E7%95%8C/id468623917) · [波点音乐](https://apps.apple.com/cn/app/%E6%B3%A2%E7%82%B9%E9%9F%B3%E4%B9%90/id1541981555) · [酷狗概念版](https://apps.apple.com/cn/app/%E9%85%B7%E7%8B%97%E6%A6%82%E5%BF%B5%E7%89%88-%E9%85%B7%E7%8B%97%E9%9F%B3%E4%B9%90%E7%95%85%E5%90%AC%E8%BF%87%E4%BA%BF%E6%AD%8C%E6%9B%B2/id1480205582) · [YouTube Music](https://apps.apple.com/us/app/youtube-music/id1017492454) · [TIDAL](https://apps.apple.com/us/app/tidal-music-hifi-sound/id913943275) · [Deezer](https://apps.apple.com/us/app/deezer-music-player-podcast/id292738169) · [SoundCloud](https://apps.apple.com/us/app/soundcloud-discover-new-music/id336353151) · [Pandora](https://apps.apple.com/us/app/pandora-music-podcasts/id284035177) · [Amazon Music](https://apps.apple.com/us/app/amazon-music-songs-podcasts/id510855668) · [Qobuz](https://apps.apple.com/us/app/qobuz-music-editorial/id946429340) · [Plexamp](https://apps.apple.com/hk/app/plexamp/id1500797510) · [Bandcamp](https://apps.apple.com/hk/app/bandcamp/id706408639) · [KKBOX](https://apps.apple.com/hk/app/kkbox-%E9%9F%B3%E6%A8%82-podcast/id300915900) · [JOOX](https://apps.apple.com/hk/app/joox%E9%9F%B3%E6%A8%82-ai%E8%81%BD%E6%AD%8C%E8%AD%98%E6%9B%B2%E6%92%AD%E6%94%BE%E5%99%A8/id914406371) · [Apple Podcasts](https://apps.apple.com/hk/app/apple-podcast/id525463029) · [喜马拉雅](https://apps.apple.com/cn/app/%E5%96%9C%E9%A9%AC%E6%8B%89%E9%9B%85-%E5%90%AC%E4%B9%A6%E7%A4%BE%E5%8C%BA-%E7%94%B5%E5%8F%B0%E6%9C%89%E5%A3%B0%E5%B0%8F%E8%AF%B4%E7%9B%B8%E5%A3%B0%E8%AF%84%E4%B9%A6/id876336838) · [小宇宙](https://apps.apple.com/cn/app/%E5%B0%8F%E5%AE%87%E5%AE%99-%E4%B8%80%E8%B5%B7%E5%90%AC%E6%92%AD%E5%AE%A2/id1488894313)

其他播放器默认显示名称与音符。在设置中开启「在线查找其他应用图标」后，随声仅用未知应用的 Bundle ID 向 Apple 查询中美区 App Store 图标，不发送歌曲或歌词。查不到时保留音符。播放来源不参与歌词匹配。
