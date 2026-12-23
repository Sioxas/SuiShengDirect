import Foundation

@main struct SourceChecks {
    static func main() {
        let tv = "com.apple.TVAirPlay"
        let pod = "com.apple.tvairplayd"
        let soda = "com.soda.music"
        let qq = "com.tencent.QQMusic"
        var seen = PlaybackSources()
        for receiver in [tv, pod] {
            seen.update(PB(PB.encode([(2,receiver)])))
            precondition(seen.source(for:receiver) == nil)
            seen.update(PB(PB.encode([(2,receiver),(7,"汽水音乐"),(8,soda)])),replace:true)
            precondition(seen.source(for:receiver) == PlaybackSource(name:"汽水音乐",icon:"SodaMusic"))
            seen.update(PB(PB.encode([(2,qq),(7,"QQ音乐")])),replace:true)
            precondition(seen.source(for:receiver)?.icon == "SodaMusic")
            seen.update(PB(PB.encode([(2,receiver),(8,receiver),(8,qq)])),replace:true)
            seen.update(PB(PB.encode([(2,receiver)])))
            precondition(seen.source(for:receiver) == PlaybackSource(name:"QQ音乐",icon:"QQMusic"))
            seen.update(PB(PB.encode([(2,receiver)])),replace:true)
            precondition(seen.source(for:receiver) == nil)
        }
        precondition(seen.source(for:qq)?.icon == "QQMusic")
        precondition(seen.source(for:soda)?.icon == "SodaMusic")
        precondition(PlaybackSource.resolve(bundle:tv,display:"其他播放器")?.name == "其他播放器")
        for (ids,names,icon) in PlaybackSource.catalog {
            for id in ids {
                precondition(PlaybackSource.resolve(bundle:id)?.icon == icon)
                precondition(PlaybackSource.resolve(bundle:pod,hierarchy:[id])?.icon == icon)
                precondition(PlaybackSource.resolve(bundle:tv,hierarchy:[id])?.icon == icon)
            }
            for name in names {
                precondition(PlaybackSource.resolve(bundle:tv,display:name)?.icon == icon)
            }
        }
        precondition(PlaybackSource.resolve(bundle:tv,hierarchy:["example.music"],display:"示例")?.lookupID == "example.music")
        print(PlaybackSource.catalog.count, "sources passed")
        print("Source identification and switching checks passed")
    }
}
