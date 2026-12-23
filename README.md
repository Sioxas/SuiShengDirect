# 随声 · SuiSheng

**让 Apple TV 成为全屋音乐显示器。**

在 iPhone 或 iPad 上照常放歌，把声音投到 HomePod 或 KEF 音箱，电视上就能看到专辑封面和同步滚动的歌词。也可以直接投到 Apple TV。随声在电视上独立运行，无需常开的 Mac 或桥接服务。

[快速安装](#快速安装) · [设备兼容性](#设备兼容性) · [隐私与联网](#隐私与联网) · [开发与测试](#开发与测试)

![Apple TV 真机播放《书里说》，左侧是封面和进度，右侧高亮当前歌词](docs/images/player.png)

## 播放与待机

- **跟随播放设备**　切换 AirPlay 输出后，随声自动跟随。多个房间播放不同歌曲时，优先显示最近开始播放的一路。
- **同步歌词**　当前句高亮，换行时平滑滚动。匹配到完整时间轴后，可提前看到接下来两句。繁体歌词会转为简体。
- **封面配色与光影**　背景和丝带从封面取色。音乐停下后，画面切换为随一天中不同时段变化的壁纸和时钟。
- **播放来源**　屏幕底部居中显示播放器图标和名称，封面下方显示声音正在哪台设备播放。

| 光影丝带与时钟 · 效果演示 | 主屏歌曲预览 · 实际生成的横幅 |
| --- | --- |
| ![歌词滚动及丝带过渡到月夜时钟](docs/images/ribbon.gif) | ![主屏横幅中显示《其实都没有》的歌名、歌手和封面](docs/images/top-shelf.jpg) |

把随声放到 Apple TV 主屏第一排，选中图标即可查看全屏预览。tvOS 决定何时刷新预览，换歌后可能有延迟。需要持续跟随歌词时，请打开随声并保持在前台。

## 设备兼容性

工程最低部署版本为 **tvOS 17.0**。电视和音箱需要在能互通 Bonjour 的局域网中。外部音箱目前使用 IPv4。

| AirPlay 输出 | 实测情况 | 读取方式 |
| --- | --- | --- |
| Apple TV 4K（第二代） | 单独投放和组合播放 | 本机配对，通过回环地址读取 |
| HomePod | 单独投放和组合播放 | Bonjour 自动发现，直接订阅播放状态 |
| KEF LSX II | 单独投放和组合播放 | 通过音箱中继读取发送端信息，依赖发送端支持 |

汽水音乐和 QQ 音乐已在 iPad 多设备投放中验证来源识别。随声内置 25 款应用的图标与名称映射，包括网易云音乐、酷狗音乐、Apple Music 和 Spotify。**图标收录不代表每款应用都已完成投放和歌词实测。**

<details>
<summary>查看全部 25 款应用和图标来源</summary>

[网易云音乐](https://apps.apple.com/cn/app/%E7%BD%91%E6%98%93%E4%BA%91%E9%9F%B3%E4%B9%90-%E6%95%B0%E4%BA%BF%E9%9F%B3%E4%B9%90%E7%95%85%E5%90%AC/id590338362) · [酷狗音乐](https://apps.apple.com/cn/app/%E9%85%B7%E7%8B%97%E9%9F%B3%E4%B9%90-%E5%B0%B1%E6%98%AF%E6%AD%8C%E5%A4%9A/id472208016) · [Apple Music](https://apps.apple.com/us/app/apple-music/id1108187390) · [Spotify](https://apps.apple.com/us/app/spotify-music-and-podcasts/id324684580) · [汽水音乐](https://apps.apple.com/cn/app/%E6%B1%BD%E6%B0%B4%E9%9F%B3%E4%B9%90-%E9%9A%8F%E6%97%B6%E5%90%AC%E5%A5%BD%E6%AD%8C/id1605585211) · [QQ音乐](https://apps.apple.com/cn/app/qq%E9%9F%B3%E4%B9%90-%E5%90%AC%E6%88%91%E6%83%B3%E5%90%AC/id414603431) · [酷我音乐](https://apps.apple.com/cn/app/%E9%85%B7%E6%88%91%E9%9F%B3%E4%B9%90-%E5%A5%BD%E9%9F%B3%E8%B4%A8%E7%94%A8%E9%85%B7%E6%88%91/id588673713) · [咪咕音乐](https://apps.apple.com/cn/app/%E5%92%AA%E5%92%95%E9%9F%B3%E4%B9%90-%E7%95%85%E5%90%AC%E9%9F%B3%E4%B9%90-%E6%8D%A2%E5%BD%A9%E9%93%83/id725215315) · [千千音乐](https://apps.apple.com/cn/app/%E5%8D%83%E5%8D%83%E9%9F%B3%E4%B9%90-%E5%90%AC%E8%A7%81%E4%BD%A0%E7%9A%84%E4%B8%96%E7%95%8C/id468623917) · [波点音乐](https://apps.apple.com/cn/app/%E6%B3%A2%E7%82%B9%E9%9F%B3%E4%B9%90/id1541981555) · [酷狗概念版](https://apps.apple.com/cn/app/%E9%85%B7%E7%8B%97%E6%A6%82%E5%BF%B5%E7%89%88-%E9%85%B7%E7%8B%97%E9%9F%B3%E4%B9%90%E7%95%85%E5%90%AC%E8%BF%87%E4%BA%BF%E6%AD%8C%E6%9B%B2/id1480205582) · [YouTube Music](https://apps.apple.com/us/app/youtube-music/id1017492454) · [TIDAL](https://apps.apple.com/us/app/tidal-music-hifi-sound/id913943275) · [Deezer](https://apps.apple.com/us/app/deezer-music-player-podcast/id292738169) · [SoundCloud](https://apps.apple.com/us/app/soundcloud-discover-new-music/id336353151) · [Pandora](https://apps.apple.com/us/app/pandora-music-podcasts/id284035177) · [Amazon Music](https://apps.apple.com/us/app/amazon-music-songs-podcasts/id510855668) · [Qobuz](https://apps.apple.com/us/app/qobuz-music-editorial/id946429340) · [Plexamp](https://apps.apple.com/hk/app/plexamp/id1500797510) · [Bandcamp](https://apps.apple.com/hk/app/bandcamp/id706408639) · [KKBOX](https://apps.apple.com/hk/app/kkbox-%E9%9F%B3%E6%A8%82-podcast/id300915900) · [JOOX](https://apps.apple.com/hk/app/joox%E9%9F%B3%E6%A8%82-ai%E8%81%BD%E6%AD%8C%E8%AD%98%E6%9B%B2%E6%92%AD%E6%94%BE%E5%99%A8/id914406371) · [Apple Podcasts](https://apps.apple.com/hk/app/apple-podcast/id525463029) · [喜马拉雅](https://apps.apple.com/cn/app/%E5%96%9C%E9%A9%AC%E6%8B%89%E9%9B%85-%E5%90%AC%E4%B9%A6%E7%A4%BE%E5%8C%BA-%E7%94%B5%E5%8F%B0%E6%9C%89%E5%A3%B0%E5%B0%8F%E8%AF%B4%E7%9B%B8%E5%A3%B0%E8%AF%84%E4%B9%A6/id876336838) · [小宇宙](https://apps.apple.com/cn/app/%E5%B0%8F%E5%AE%87%E5%AE%99-%E4%B8%80%E8%B5%B7%E5%90%AC%E6%92%AD%E5%AE%A2/id1488894313)

</details>

## 快速安装

准备一台装有 Xcode 的 Mac、一台 Apple TV 和可用于开发签名的 Apple 账户。Mac 只在构建、安装和重新签名时需要。

### 1. 打开工程

```sh
git clone https://github.com/Sioxas/SuiShengDirect.git
cd SuiShengDirect
open SuiShengDirect.xcodeproj
```

### 2. 配置签名

在 Xcode 中分别选中 `SuiShengDirect` 和 `Shelf` 两个 Target，打开 **Signing & Capabilities**，启用自动签名，选择自己的同一个 Team。

如果原来的 Bundle ID 不可用，请换成自己的唯一标识。下面三处要一起修改，才能让主屏扩展读取主应用的配对记录。

| 位置 | 示例值 |
| --- | --- |
| 主应用 Bundle Identifier | `com.example.SuiSheng` |
| Shelf 扩展 Bundle Identifier | `com.example.SuiSheng.shelf` |
| [Shelf.entitlements](Shelf/Shelf.entitlements) 的 keychain-access-groups | `$(AppIdentifierPrefix)com.example.SuiSheng` |

### 3. 安装到电视

1. 在 Apple TV 的「设置 → 遥控器与设备 → 遥控器 App 与设备」打开配对页面。
2. 在 Xcode 的 **Window → Devices and Simulators** 中选择 Apple TV，按提示输入电视上的配对码。如系统提示开启开发者模式，按提示完成后再继续。
3. 选择 `SuiShengDirect` Scheme 和刚配对的 Apple TV，按 **⌘R** 运行。允许随声访问本地网络。

### 4. 第一次播放

在 iPhone 或 iPad 的控制中心选择 AirPlay 输出，开始播放。HomePod 和 KEF 会自动发现，无需填写 IP。

要读取**投到电视本机**的音乐，在随声中选中时钟或封面，按遥控器确认键，选择「配对这台电视 → 显示配对码」，输入电视显示的四位数字。这个步骤与 Xcode 的开发设备配对各自独立。

## 常见问题

| 现象 | 可以先检查什么 |
| --- | --- |
| 音箱没有出现 | 确认本地网络权限已开启、设备不在隔离的访客网络中，再进入随声设置点「重新连接」。 |
| 有封面，只有当前一句歌词 | 检查「在线匹配简体歌词」。未匹配到同一版本的时间轴时，随声只能显示投放端已发送的歌词。 |
| 主屏预览还停在上一首 | 确认应用在主屏第一排。进入播放页看实时状态，主屏扩展按系统调度更新。 |
| 之前装好的应用无法打开 | 检查开发签名是否到期。使用原 Team 和相同 Bundle ID 重新构建安装。 |

## 隐私与联网

- **播放信息**　通过局域网读取。电视配对身份保存在本机钥匙串中。主应用和主屏扩展共享一份近期播放快照，最多采用 60 秒内且未到预计结束时间的记录。
- **在线歌词默认开启**　先向网易云音乐查询歌名和主歌手，未命中时向酷狗音乐查询歌名、主歌手和时长。关闭后只使用投放端歌词。第三方接口和曲库可用性可能变化。
- **其他应用图标查询默认关闭**　内置图标可离线显示。开启后，随声会用未收录播放器的 Bundle ID 向 Apple 查询图标，不发送歌曲或歌词。
- **诊断日志默认关闭**　在 Xcode 启动参数中加入 `--diagnostics` 会在电视本地缓存最近 150 行日志，其中可能包含曲名。分享日志前请先检查内容。

## 开发与测试

```mermaid
flowchart LR
    TV[Apple TV 本机] -->|AirPlay 2 MRP| H[播放状态与设备选择]
    HP[HomePod] -->|AirPlay 2 MRP| H
    KEF[KEF LSX II] -->|MRP Relay| H
    H --> P[播放页]
    H --> S[Top Shelf 主屏扩展]
    L[在线歌词与实时歌词] --> P
```

[设备发现](TV/Discovery.swift) 负责找出接收端并更新地址。[会话](Engine/Session.swift) 和 [监听器](Engine/Listener.swift) 处理媒体消息，[House](TV/House.swift) 选择当前播放设备。主屏扩展按需发起短连接。播放来源识别与歌词匹配相互独立。

在仓库根目录运行下面的检查。第一组可离线执行，第二组会向两个歌词服务查询测试歌曲。

```sh
swiftc Engine/Wire.swift Engine/Messages.swift Engine/PlaybackSource.swift Tests/SourceChecks.swift -o /tmp/SuiShengSourceChecks
/tmp/SuiShengSourceChecks

swiftc Engine/Lyrics.swift Tests/LyricsChecks.swift -o /tmp/SuiShengLyricsChecks
/tmp/SuiShengLyricsChecks
```

## 后续方向

- 扩大不同 AirPlay 音箱和系统版本的兼容性测试。
- 支持纯 IPv6 局域网中的音箱发现与连接。
- 改进现场版、翻唱和同名歌曲的歌词匹配。

## 致谢与许可

工程包含 [BigInt](Vendor/LICENSE.md)，MRP 消息字段参考 [pyatv](https://github.com/postlund/pyatv)。第三方应用图标和唱片封面归各自权利人所有。

本仓库尚未为随声自身的代码指定开源许可证。第三方依赖的许可证仅适用于对应依赖。
