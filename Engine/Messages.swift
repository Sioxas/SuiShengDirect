import Foundation

// Small wire codec for the read-only subset of Media Remote messages.
// Field numbers correspond to pyatv 0.18.0's MRP .proto definitions.
func varint(_ value:UInt64)->Data {
    var x=value, data=Data()
    while x>=128 {data.append(UInt8(x&127)|128); x>>=7}
    data.append(UInt8(x))
    return data
}
private func takeInt(_ bytes:inout Data) throws -> UInt64 {
    var n:UInt64=0
    for offset in stride(from:0,to:64,by:7){
        guard let b=bytes.first else {throw Failure("缺少消息长度")}
        bytes.removeFirst()
        n |= UInt64(b&127)<<offset
        if b<128{return n}
    }
    throw Failure("无效的变长整数")
}
struct PB {
    // NowPlayingClient.bundleIdentifierHierarchys can have multiple entries.
    private(set) var field8Strings = [String]()
    var blob=[Int:Data](), numbers=[Int:UInt64]()
    init(_ data:Data=Data()){
        var bytes=data
        do {
            while !bytes.isEmpty {
                let tag=try takeInt(&bytes)
                let key=Int(tag>>3)
                guard key>0 else {return}
                switch tag&7 {
                case 0: numbers[key]=try takeInt(&bytes)
                case 1:
                    guard bytes.count>=8 else{return}
                    numbers[key]=bytes.num(UInt64.self).littleEndian
                    bytes.removeFirst(8)
                case 2:
                    let n=try takeInt(&bytes)
                    guard n<=bytes.count else{return}
                    if key == 8, n > 0, n <= 512, field8Strings.count < 32,
                       let value = String(data:bytes.prefix(Int(n)),encoding:.utf8) {
                        field8Strings.append(value)
                    }
                    if blob[key]==nil {blob[key]=Data(bytes.prefix(Int(n)))}
                    bytes.removeFirst(Int(n))
                case 5:
                    guard bytes.count>=4 else{return}
                    numbers[key]=UInt64(bytes.num(UInt32.self).littleEndian)
                    bytes.removeFirst(4)
                default:return
                }
            }
        } catch {return}
    }
    func d(_ key:Int)->Data {blob[key] ?? Data()}
    func s(_ key:Int)->String {String(decoding:d(key),as:UTF8.self)}
    func i(_ key:Int)->Int {Int(truncatingIfNeeded:numbers[key] ?? 0)}
    func f(_ key:Int)->Double {Double(bitPattern:numbers[key] ?? 0)}
    func child(_ key:Int)->PB {PB(d(key))}
    static func frames(_ data:Data) throws ->[PB] {
        var buf=data, result=[PB]()
        while !buf.isEmpty {
            if buf.first==8 {result.append(PB(buf));break}
            let n=try takeInt(&buf)
            guard n>0,n<=buf.count,result.count<512 else {throw Failure("MRP 消息长度错误")}
            result.append(PB(Data(buf.prefix(Int(n)))))
            buf.removeFirst(Int(n))
        }
        return result
    }
    static func encode(_ pairs:[(Int,Any)])->Data {
        var result=Data()
        for (n,v) in pairs {
            let tag=UInt64(n<<3)
            switch v {
            case let number as Int:
                result.append(varint(tag)); result.append(varint(UInt64(truncatingIfNeeded:number)))
            case let number as Double:
                result.append(varint(tag|1)); result.append(Data.bytes(number.bitPattern.littleEndian))
            default:
                let bytes=(v as? Data) ?? Data(v as? String ?? "")
                result.append(varint(tag|2));result.append(varint(UInt64(bytes.count)));result.append(bytes)
            }
        }
        return result
    }
}
struct MRPRequest {
    let type:Int, field:Int, body:Data
    let id=uuid()
    var data:Data {
        let message=PB.encode([(1,type),(2,id),(4,0),(field,body),(85,uuid())])
        return varint(UInt64(message.count))+message
    }
    static func hello(_ client:String)->Self {
        let fields:[(Int,Any)]=[(1,client),(2,"SuiSheng Direct"),(3,"Apple TV"),(4,"23J580"),
          (5,"local.airlyrics.direct"),(6,"1.0"),(7,1),(8,108),(9,1),(10,1),(13,1),(14,1),(15,1),(17,2),(21,4),(22,1)]
        return Self(type:15,field:20,body:PB.encode(fields))
    }
    static var state:Self {Self(type:38,field:42,body:PB.encode([(1,2)]))}
    static var updates:Self {Self(type:16,field:21,body:PB.encode([(1,1),(2,1),(3,0),(4,0),(5,0)]))}
    static func cover(_ path:Data,_ location:Int)->Self {
        var fields:[(Int,Any)]=[(1,location),(2,1),(3,1),(4,800.0),(5,800.0),(13,1)]
        if !path.isEmpty {fields.append((14,path))}
        return Self(type:32,field:37,body:PB.encode(fields))
    }
}
