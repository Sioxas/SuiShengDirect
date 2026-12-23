import Foundation

struct Endpoint: Equatable {
    let id:String,host:String,port:Int
    var label:String { String(id.prefix { $0 != ":" }) }
    var relay:Bool { id.hasPrefix("kef:") }
    init(_ id:String,_ host:String,_ port:Int=7000){self.id=id;self.host=host;self.port=port}
}
final class Session {
    let endpoint:Endpoint
    let control:Wire
    private var events:Wire!
    private var stream:Wire?
    private var streamID:Int?
    private var seq=UInt64.random(in:0x100000000...0x1FFFFFFFF)
    private var lastBeat=ProcessInfo.processInfo.systemUptime
    var stage="连接"
    init(_ endpoint:Endpoint) throws {
        self.endpoint=endpoint
        control=try Wire(endpoint.host,endpoint.port)
    }
    func start() throws {
        stage="认证"
        let secret:Data
        var client=uuid()
        if endpoint.id=="tv" {
            guard let record=PairRecord.load() else {throw Failure("需要配对")}
            secret=try control.verify(record)
            client=String(decoding:record.id,as:UTF8.self)
        } else {secret=try control.setupPair().0}
        control.protect(secret,"Control")
        stage="事件连接"
        let deviceID="02:53:55:49:54:56"
        let config:Dict=["isRemoteControlOnly":true,"osName":"tvOS","sourceVersion":"550.10","timingProtocol":"None",
                         "model":"AppleTV11,1","deviceID":deviceID,"osVersion":"26.1","osBuildVersion":"23J580",
                         "macAddress":deviceID,"sessionUUID":uuid(),"name":"SuiSheng Direct"]
        let response=try unpack(control.request("SETUP",body:plist(config)))
        guard let port=response["eventPort"] as? Int else {throw Failure("事件端口缺失")}
        events=try Wire(endpoint.host,port)
        events.protect(secret,"Events",reverse:true)
        _=try control.request("RECORD")
        stage="媒体通道"
        let seed=Int64.random(in:1...Int64.max)
        var desc:Dict=["type":130,"controlType":endpoint.relay ? 1:2,"channelID":uuid(),"clientUUID":uuid(),
                      "clientTypeUUID":"1910A70F-DBC0-4242-AF95-115DB30604E1"]
        if !endpoint.relay {desc["seed"]=seed;desc["wantsDedicatedSocket"]=true}
        let setup=try unpack(control.request("SETUP",body:plist(["streams":[desc]])))
        guard let answer=(setup["streams"] as? [Dict])?.first else {throw Failure("没有媒体流")}
        if endpoint.relay {
            guard let id=answer["streamID"] as? Int else {throw Failure("没有中继流编号")}
            streamID=id
        } else {
            guard let port=answer["dataPort"] as? Int else {throw Failure("媒体端口缺失")}
            let channel=try Wire(endpoint.host,port)
            channel.protect(secret,"DataStream","DataStream-Salt"+String(seed))
            stream=channel
        }
        stage="播放器握手"
        try send(.hello(client))
        let deadline=Date().addingTimeInterval(8)
        while Date()<deadline {
            let batch=try next()
            if let hello=batch.first(where:{$0.i(1)==15}) {
                guard hello.i(4)==0 else {throw Failure("握手失败")}
                let name=hello.child(20).s(2)
                Diagnostics.note("\(endpoint.label) MRP connected · \(name)")
                try send(.state)
                try send(.updates)
                stage="订阅"
                return
            }
        }
        throw Failure("未收到播放器响应")
    }
    private func frame(_ payload:Data,_ sequence:UInt64,_ reply:Bool)->Data {
        var data=Data.bytes(UInt32(payload.count+32).bigEndian)
        data.append(Data(reply ? "rply":"sync"))
        data.append(Data(repeating:0,count:8))
        data.append(reply ? Data(repeating:0,count:4):Data("comm"))
        data.append(Data.bytes(sequence.bigEndian))
        data.append(Data(repeating:0,count:4))
        data.append(payload)
        return data
    }
    func send(_ req:MRPRequest) throws {
        let payload=try plist(["params":["data":req.data]])
        if let stream {
            try stream.send(frame(payload,seq,false))
            seq &+= 1
        } else if let streamID {
            _=try control.request("POST","/command",body:payload,stream:streamID)
        }
    }
    private func packets(_ data:Data) throws ->[PB] {
        guard !data.isEmpty,let obj=try? unpack(data),let params=obj["params"] as? Dict,let bytes=params["data"] as? Data else {return []}
        return try PB.frames(bytes)
    }
    func next() throws ->[PB] {
        let now=ProcessInfo.processInfo.systemUptime
        if now-lastBeat>=2 {
            _=try control.request("POST","/feedback")
            lastBeat=now
        }
        if events.ready(stream==nil ? 200:0) {
            let (line,headers,body)=try events.receive()
            let counter=headers["cseq"]?.filter(\.isNumber) ?? "0"
            try events.send(Data("RTSP/1.0 200 OK\r\nCSeq: \(counter)\r\nContent-Length: 0\r\nAudio-Latency: 0\r\n\r\n"))
            if stream==nil && line.contains("/command") {return try packets(body)}
        }
        if let stream,stream.ready(180) {
            let h=try stream.read(32)
            let size=Int(h.num(UInt32.self).bigEndian)
            let raw=try stream.read(size-32)
            if h.dropFirst(4).starts(with:Data("sync")) {
                try stream.send(frame(Data(),h.num(UInt64.self,at:20).bigEndian,true))
            }
            return try packets(raw)
        }
        return []
    }
}
