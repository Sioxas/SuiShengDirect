import Foundation

enum Diagnostics {
    static var cache:URL { FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0] }
    private static let lock=NSLock()
    private static var log=[String]()
    private static let enabled: Bool = {
        #if os(tvOS)
        if ProcessInfo.processInfo.arguments.contains("--diagnostics") { return true }
        try? FileManager.default.removeItem(at: cache.appendingPathComponent("diagnostics.txt"))
        return false
        #else
        return true
        #endif
    }()
    static func note(_ message:String) {
        guard enabled else {return}
        lock.lock()
        defer {lock.unlock()}
        let line=Date().formatted(date:.omitted,time:.standard)+"  "+message
        print(line)
        #if os(tvOS)
        log.append(line)
        if log.count>150 {log.removeFirst()}
        try? log.joined(separator:"\n").write(to:cache.appendingPathComponent("diagnostics.txt"),atomically:true,encoding:.utf8)
        #endif
    }
    static func pair(_ host:String, input:@escaping () throws ->String) throws {
        let tv=try Wire(host)
        let result=try tv.setupPair(pin:input)
        guard let record=result.1 else {throw Failure("配对没有返回身份")}
        let verify=try Wire(host)
        _=try verify.verify(record)
        try record.store()
        note("TV verified · "+host)
    }
}
