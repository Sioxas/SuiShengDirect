import Foundation

struct Sample {
    var status="连接中",title="",artist="",line="",app=""
    var duration=0.0,position=0.0,rate=0.0
    var received=Date()
    var image:Data?
    var originApp: PlaybackSource?
    var active:Bool {status=="播放中" && !title.isEmpty}
    var track:String { [app,title,artist,String(duration.rounded())].joined(separator:"|") }
    var elapsed:Double {
        let value=max(0,position+Date().timeIntervalSince(received)*rate)
        return duration>0 ? min(duration,value):value
    }
}

final class Listener {
    let endpoint:Endpoint
    let emit:(Sample)->Void
    let session:Session
    var sample=Sample(status:"待机")
    private var client="",player="",requestID="",requestKey="",lastLogged=""
    private var lastRequest=Date.distantPast
    private var origins = PlaybackSources()
    private var playing=false
    private var lastState=Date()
    private var location=0
    private var path=Data()
    private var loggedAt=Date.distantPast
    init(_ target:Endpoint,_ emit:@escaping (Sample)->Void) throws {
        self.endpoint=target
        self.emit=emit
        session=try Session(target)
    }
    func run(whileActive:()->Bool) throws {
        try session.start()
        emit(sample)
        while whileActive(){
            for message in try session.next(){
                try handle(message)
            }
            if sample.active {
                if sample.image==nil && Date().timeIntervalSince(lastRequest)>6 {try fetch()}
                if sample.duration>0 && sample.elapsed>=sample.duration && Date().timeIntervalSince(lastState)>10 {
                    throw Failure("等待换歌")
                }
            }
        }
    }
    private func fetch() throws {
        let req=MRPRequest.cover(path,location)
        requestID=req.id
        requestKey=sample.track
        lastRequest=Date()
        try session.send(req)
    }
    private func identify(_ info:PB, display:String = "", replace:Bool = false) {
        origins.update(info, fallback:display, replace:replace)
        guard !client.isEmpty, info.s(2) == client, sample.active else { return }
        let origin = origins.source(for:client)
        if sample.originApp != origin {
            sample.originApp = origin
            emit(sample)
        }
    }
    private func handle(_ msg:PB) throws {
        let kind=msg.i(1)
        if kind==46 {
            let info=msg.child(50).child(1)
            let next=info.s(2)
            identify(info)
            if client != next {
                client=next; player="";playing=false;sample=Sample(status:"待机");emit(sample)
                Diagnostics.note(endpoint.label+" client "+client)
            }
            return
        }
        if kind==55 || kind==104 {
            let info = kind==55 ? msg.child(59).child(1) : msg.child(86).child(1).child(2)
            identify(info, replace:kind==55)
            return
        }
        if kind==47 {
            let next=msg.child(51).child(1)
            if next.child(2).s(2)==client {player=next.child(3).s(1)}
            return
        }
        guard [4,56,57].contains(kind) else {return}
        let state=kind==4
        let x=msg.child(state ? 9 : (kind==56 ? 60:61))
        let incomingPath=x.child(state ? 9:2)
        let bundle=incomingPath.child(2).s(2), source=incomingPath.child(3).s(1)
        let queue=x.child(3),item=state ? queue.child(2):x.child(1)
        let md=item.child(2)
        let response = !requestID.isEmpty && msg.s(2)==requestID
        if response {
            guard requestKey==sample.track,sample.active else {return}
            identify(queue.child(5).child(2))
            let art=item.d(3)
            if !art.isEmpty, art.count<10_000_000 {
                sample.image=art;emit(sample)
                Diagnostics.note("\(endpoint.label) cover \(art.count) bytes")
            }
            return
        }
        guard !client.isEmpty,bundle==client,player.isEmpty || source.isEmpty || player==source else {return}
        if state {
            identify(incomingPath.child(2), display:x.s(5))
            identify(queue.child(5).child(2))
        }
        if state && x.i(6)>0 {
            playing=x.i(6)==1
            if !playing {
                sample.status=x.i(6)==2 ? "已暂停":"待机"
                sample.rate=0;emit(sample)
                return
            }
        }
        guard playing else {return}
        let raw=md.s(1),by=md.s(7)
        guard !raw.isEmpty || !by.isEmpty else {return}
        if md.i(64)==2 {sample=Sample(status:"视频");emit(sample);return}
        var title=raw,artist=by,line=""
        for delimiter in [" · "," — "] {
            if let r=by.range(of:delimiter,options:.backwards),r.lowerBound>by.startIndex,r.upperBound<by.endIndex {
                title=String(by[..<r.lowerBound]);artist=String(by[r.upperBound...]);line=Lyrics.simplified(raw)
                break
            }
        }
        guard !title.isEmpty else {return}
        var next=Sample(status:"播放中",title:title,artist:artist,line:line,app:client)
        next.originApp = origins.source(for:client)
        let duration=md.f(14)
        next.duration=duration.isFinite && duration>0 && duration<1e7 ? duration:0
        let same=next.track==sample.track
        if same {next.image=sample.image}
        let speed=Double(Float(bitPattern:UInt32(truncatingIfNeeded:md.i(39))))
        next.rate=speed>0 && speed<=4 ? speed:1
        let seconds=md.f(35),delta=Date.timeIntervalSinceReferenceDate-md.f(74)
        next.position=md.numbers[35] != nil && seconds.isFinite && seconds>=0 && seconds<1e7
          ? seconds+(delta>=0 && delta<300 ? delta*next.rate:0) : (same ? sample.elapsed:0)
        if state {path=x.d(9); location=max(0,queue.i(1))}
        lastState=Date()
        sample=next; emit(next)
        if lastLogged != next.track || Date().timeIntervalSince(loggedAt)>4 {
            loggedAt=Date();lastLogged=next.track
            Diagnostics.note("\(endpoint.label) playing \(next.title) · \(next.artist) \(Int(next.elapsed))/\(Int(next.duration)) lyric=\(line.count) art=\(next.image?.count ?? 0)")
        }
        if !same || (next.image==nil && Date().timeIntervalSince(lastRequest)>6) {try fetch()}
    }
}
