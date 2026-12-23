import SwiftUI


private final class Activity {
    private let lock=NSLock()
    private var running=true
    private var relay:Bool?
    func stop(){lock.lock();running=false;lock.unlock()}
    func update(_ value:Bool?){lock.lock();relay=value;lock.unlock()}
    var live:Bool {lock.lock();defer{lock.unlock()};return running}
    var available:Bool? {lock.lock();defer{lock.unlock()};return relay}
}

final class House:ObservableObject {
    private var ids: [String] { ["tv"] + names.keys.filter { $0 != "tv" }.sorted() }
    private var names = ["tv":"电视"]
    private var browser: Discovery?
    private var workers = [String:Activity]()
    private var targets = [String:Endpoint]()
    private var samples=[String:Sample]()
    private var starts=[String:Date]()
    private var groups=[String:String]()
    private var lastShown=""
    private var lastActive=Date.distantPast
    var devices:[Receiver] {
        ids.map{Receiver(id:$0,name:names[$0]!,status:samples[$0]?.status ?? "连接中")}
    }
    func begin(){
        guard browser == nil else { return }
        connect(Endpoint("tv","127.0.0.1"), available:nil)
        browser = Discovery { [weak self] devices in self?.sync(devices) }
        browser?.start()
    }
    private func sync(_ found: [Discovery.Device]) {
        let seen = Set(found.map { $0.endpoint.id })
        for id in Array(workers.keys) where id != "tv" && !seen.contains(id) {
            workers.removeValue(forKey:id)?.stop()
            targets[id] = nil
            names[id] = nil
            samples[id] = nil
            starts[id] = nil
        }
        groups.removeAll()
        for device in found {
            let target = device.endpoint
            let id = target.id
            names[id] = device.name
            groups[id] = device.group?.isEmpty == false ? device.group : nil
            if targets[id] != target {
                Diagnostics.note("Bonjour · \(device.name) · \(target.host):\(target.port)")
                connect(target, available:device.playing)
            } else {
                workers[id]?.update(device.playing)
            }
        }
    }
    private func connect(_ target:Endpoint, available:Bool?) {
        let id=target.id
        workers[id]?.stop()
        let live=Activity()
        live.update(available)
        workers[id]=live
        targets[id]=target
        samples[id]=nil
        let update:(Sample)->Void={ [weak self] sample in
            DispatchQueue.main.async {
                guard let self,self.workers[id]===live else{return}
                if sample.active && self.samples[id]?.active != true {self.starts[id]=Date()}
                self.samples[id]=sample
            }
        }
        DispatchQueue.global(qos:.userInitiated).async {
            #if !TOP_SHELF
            if target.relay {Thread.sleep(forTimeInterval:1.5)}
            #endif
            var backoff=2
            while live.live {
                if target.relay && live.available==false {
                    update(Sample(status:"待机"))
                    while live.live && live.available==false {Thread.sleep(forTimeInterval:0.4)}
                    backoff=2
                    continue
                }
                if id=="tv" && PairRecord.load()==nil {
                    update(Sample(status:"需配对"))
                    return
                }
                let t=Date()
                var session:Listener?
                do {
                    update(Sample())
                    session=try Listener(target,update)
                    try session?.run {live.live && (!target.relay || live.available != false)}
                } catch {
                    if !live.live {return}
                    Diagnostics.note("\(target.label) \(session?.session.stage ?? "TCP") · \(error)")
                    session=nil
                    update(Sample(status:"等待重连"))
                    if Date().timeIntervalSince(t)>15 {backoff=2}
                    for _ in 0..<backoff*4 {
                        if !live.live || (target.relay && live.available==false) {break}
                        Thread.sleep(forTimeInterval:0.25)
                    }
                    backoff=min(24,backoff*2)
                }
            }
        }
    }
    func end(){
        browser?.stop();browser=nil
        for worker in workers.values { worker.stop() }
        workers.removeAll();targets.removeAll();names=["tv":"电视"]
        samples.removeAll();starts.removeAll();groups.removeAll()
    }
    func snapshot()->(Playback,Data?)? {
        let active=ids.filter{samples[$0]?.active==true}
        guard let id=active.max(by:{ (starts[$0] ?? .distantPast)<(starts[$1] ?? .distantPast) }), let s=samples[id] else {
            if Date().timeIntervalSince(lastActive)<1.5 {return nil}
            lastShown=""
            return (Playback(status:"等待播放",devices:devices),nil)
        }
        lastActive=Date()
        let on=active.filter{ key in
            guard let other=samples[key] else{return false}
            return key==id || (groups[id] != nil && groups[key]==groups[id] && other.title==s.title && other.artist==s.artist && abs(s.elapsed-other.elapsed)<4)
        }
        let name=on.compactMap{names[$0]}.joined(separator:" + ")
        let artwork=s.image ?? on.compactMap{samples[$0]?.title==s.title ? samples[$0]?.image:nil}.first
        let origin = s.originApp ?? on.compactMap { samples[$0]?.originApp }.first
        let token=id+"|"+s.track+"|"+String(artwork?.count ?? 0)
        if lastShown != token {
            Diagnostics.note("UI \(name) · \(s.title) · art=\(artwork?.count ?? 0)")
            lastShown=token
        }
        return (Playback(status:"Playing",lines:s.line.isEmpty ? []:[Lyric(time:0,text:s.line)],
                         title:s.title,artist:s.artist,art:artwork==nil ? nil:token,position:s.elapsed,duration:s.duration,
                         lyricSource:s.line.isEmpty ? nil:"投放端实时歌词",deviceID:id,device:name,playingOn:on,devices:devices,originApp:origin),artwork)
    }
}
