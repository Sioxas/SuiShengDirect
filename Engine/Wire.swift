import Foundation
import Darwin
import CryptoKit

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}
extension Data {
    init(_ text: String) { self = Data(text.utf8) }
    static func bytes<T:FixedWidthInteger>(_ v:T) -> Data { Swift.withUnsafeBytes(of:v) { Data($0) } }
    func num<T:FixedWidthInteger>(_ t:T.Type, at i:Int = 0) -> T {
        withUnsafeBytes { $0.loadUnaligned(fromByteOffset:i, as:t) }
    }
    func derive(_ salt:String, _ info:String) -> SymmetricKey {
        HKDF<SHA512>.deriveKey(inputKeyMaterial:SymmetricKey(data:self),salt:Data(salt),info:Data(info),outputByteCount:32)
    }
}
func uuid() -> String { UUID().uuidString }
typealias Dict = [String:Any]
func plist(_ value:Dict) throws -> Data {
    try PropertyListSerialization.data(fromPropertyList:value,format:.binary,options:0)
}
func unpack(_ data:Data) throws -> Dict {
    guard let obj = try PropertyListSerialization.propertyList(from:data, options:[], format:nil) as? Dict else {throw Failure("无效响应")}
    return obj
}

final class Wire {
    let fd:Int32
    let host:String
    var local = ""
    private var buf = Data()
    private var enc:SymmetricKey?, dec:SymmetricKey?
    private var sendID:UInt64 = 0, recvID:UInt64 = 0
    private var seq = 0
    private let instance = String(UInt64.random(in: 1...UInt64.max),radix:16).uppercased()
    private let token = UInt32.random(in:1...UInt32.max)
    init(_ host:String, _ port:Int=7000) throws {
        self.host=host
        guard let port=UInt16(exactly:port), port>0 else { throw Failure("端口无效") }
        fd=socket(AF_INET,SOCK_STREAM,0)
        guard fd>=0 else {throw Failure("套接字失败")}
        var opt:Int32=1
        setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&opt,4)
        setsockopt(fd,IPPROTO_TCP,TCP_NODELAY,&opt,4)
        var timeout = timeval(tv_sec:6,tv_usec:0)
        for key in [SO_SNDTIMEO, SO_RCVTIMEO] {setsockopt(fd,SOL_SOCKET,key,&timeout,socklen_t(MemoryLayout<timeval>.size))}
        var addr=sockaddr_in()
        addr.sin_len=UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family=sa_family_t(AF_INET)
        addr.sin_port=port.bigEndian
        guard inet_pton(AF_INET,host,&addr.sin_addr)==1 else {throw Failure("地址无效")}
        let flags=fcntl(fd,F_GETFL)
        _=fcntl(fd,F_SETFL,flags|O_NONBLOCK)
        let status=withUnsafePointer(to:&addr){ $0.withMemoryRebound(to:sockaddr.self,capacity:1){Darwin.connect(fd,$0,socklen_t(MemoryLayout<sockaddr_in>.size))}}
        if status != 0 {
            guard errno==EINPROGRESS else {throw Failure("连接失败 \(errno)")}
            var p=pollfd(fd:fd,events:Int16(POLLOUT),revents:0)
            var reason:Int32=0, size:socklen_t=4
            guard poll(&p,1,4000)>0 else {throw Failure("连接超时")}
            guard getsockopt(fd,SOL_SOCKET,SO_ERROR,&reason,&size)==0,reason==0 else {throw Failure("连接失败 \(reason)")}
        }
        _=fcntl(fd,F_SETFL,flags)
        var size=socklen_t(MemoryLayout<sockaddr_in>.size)
        _=withUnsafeMutablePointer(to:&addr){$0.withMemoryRebound(to:sockaddr.self,capacity:1){getsockname(fd,$0,&size)}}
        local=String(cString:inet_ntoa(addr.sin_addr))
    }
    deinit { if fd>=0 { Darwin.close(fd) } }
    func protect(_ secret:Data,_ kind:String,_ salt:String?=nil, reverse:Bool=false){
        let prefix=kind+"-"
        let s=salt ?? prefix+"Salt"
        let w=secret.derive(s,prefix+(kind=="DataStream" ? "Output":"Write")+"-Encryption-Key"),r=secret.derive(s,prefix+(kind=="DataStream" ? "Input":"Read")+"-Encryption-Key")
        enc=reverse ? r:w
        dec=reverse ? w:r
    }
    func ready(_ ms:Int32) -> Bool {
        if !buf.isEmpty {return true}
        var p=pollfd(fd:fd,events:Int16(POLLIN),revents:0)
        return poll(&p,1,ms)>0
    }
    private func rawRead(_ n:Int) throws -> Data {
        var data=Data(count:n)
        try data.withUnsafeMutableBytes { (bytes:UnsafeMutableRawBufferPointer) in
            var offset=0
            while offset<n {
                let r=recv(fd,bytes.baseAddress!.advanced(by:offset),n-offset,0)
                if r<0 && errno==EINTR {continue}
                guard r>0 else {throw Failure(r==0 ? "通道关闭":"读取超时 \(errno)")}
                offset+=r
            }
        }
        return data
    }
    private func fill() throws {
        if let key=dec {
            let head=try rawRead(2), n=Int(head.num(UInt16.self).littleEndian)
            let sealed=try rawRead(n+16)
            let nonce=Data(repeating:0,count:4)+Data.bytes(recvID.littleEndian)
            let box=try ChaChaPoly.SealedBox(combined:nonce+sealed)
            buf.append(try ChaChaPoly.open(box,using:key,authenticating:head))
            recvID+=1
        } else {
            var bytes=[UInt8](repeating:0,count:8192)
            let n=recv(fd,&bytes,8192,0)
            guard n>0 else {throw Failure("通道无响应 \(errno)")}
            buf.append(contentsOf:bytes.prefix(n))
        }
    }
    func read(_ n:Int) throws ->Data {
        guard (0...12_000_000).contains(n) else {throw Failure("数据过大")}
        while buf.count<n {try fill()}
        let slice=Data(buf.prefix(n))
        buf.removeFirst(n)
        return slice
    }
    func send(_ data:Data) throws {
        var out=Data()
        if let key=enc {
            for start in stride(from:0,to:data.count,by:1024){
                let part=data.dropFirst(start).prefix(1024)
                let head=Data.bytes(UInt16(part.count).littleEndian)
                let nonce=try ChaChaPoly.Nonce(data:Data(repeating:0,count:4)+Data.bytes(sendID.littleEndian))
                let box=try ChaChaPoly.seal(part,using:key,nonce:nonce,authenticating:head)
                out.append(head);out.append(box.ciphertext);out.append(box.tag)
                sendID+=1
            }
        } else { out=data }
        try out.withUnsafeBytes { bytes in
            var offset=0
            while offset<bytes.count {
                let n=Darwin.send(fd,bytes.baseAddress!.advanced(by:offset),bytes.count-offset,0)
                guard n>0 else {throw Failure("发送失败 \(errno)")}
                offset+=n
            }
        }
    }
    func receive() throws -> (String,[String:String],Data) {
        let sep=Data("\r\n\r\n")
        while buf.range(of:sep)==nil {
            guard buf.count<65536 else {throw Failure("响应头过大")}
            try fill()
        }
        let header=try read(buf.range(of:sep)!.upperBound-buf.startIndex)
        let lines=String(decoding:header,as:UTF8.self).components(separatedBy:"\r\n")
        var headers=[String:String]()
        for line in lines.dropFirst(){
            let parts=line.split(separator:":",maxSplits:1)
            if parts.count==2 {headers[parts[0].lowercased()]=parts[1].trimmingCharacters(in:.whitespaces)}
        }
        return (lines[0],headers,try read(Int(headers["content-length"] ?? "0") ?? 0))
    }
    func request(_ method:String,_ path:String="",body:Data=Data(),hkp:Int?=nil,stream:Int?=nil) throws ->Data {
        seq+=1
        let url=path.isEmpty ? "rtsp://\(local)/\(token)" : path
        let proto=hkp==nil ? "RTSP/1.0":"HTTP/1.1"
        var fields=["\(method) \(url) \(proto)","User-Agent: AirPlay/320.20","Content-Length: \(body.count)"]
        if let num=hkp {
            fields += ["Connection: keep-alive","X-Apple-HKP: \(num)","Content-Type: application/octet-stream"]
        } else {
            fields += ["CSeq: \(seq)","DACP-ID: \(instance)","Active-Remote: \(token)","Client-Instance: \(instance)"]
            if !body.isEmpty {fields.append("Content-Type: application/x-apple-binary-plist")}
        }
        if let id=stream {fields.append("X-Apple-StreamID: \(id)")}
        try send(Data(fields.joined(separator:"\r\n")+"\r\n\r\n")+body)
        let (line,_,reply)=try receive()
        let code=line.split(separator:" ").dropFirst().first ?? ""
        guard code=="200" else {throw Failure("\(method) \(path) \(code)")}
        return reply
    }
}
