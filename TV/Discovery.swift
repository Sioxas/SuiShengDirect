import Foundation
import Darwin
import Network

/// Main run loop owns Bonjour objects. The worker opens sockets only after
/// model, address and port have all been resolved from the same service.
final class Discovery: NSObject, NetServiceDelegate {
    struct Device {
        let endpoint: Endpoint
        let name: String
        let group: String?
        let playing: Bool?
    }
    private var browser: NWBrowser?
    private var records = [String: [String: String]]()
    private var services = [String: NetService]()
    private var devices = [String: Device]()
    private var retries = [String: DispatchWorkItem]()
    private var watchdog: DispatchWorkItem?
    private let changed: ([Device]) -> Void

    init(changed: @escaping ([Device]) -> Void) { self.changed = changed }
    func start() {
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: "_airplay._tcp", domain: "local."), using: .tcp)
        browser = b
        b.browseResultsChangedHandler = { [weak self, weak b] results, _ in
            guard let self, let b, self.browser === b else { return }
            self.refreshRecords(results)
        }
        b.stateUpdateHandler = { [weak self, weak b] state in
            guard let self, let b, self.browser === b else { return }
            if case .failed(let error) = state {
                Diagnostics.note("Bonjour 搜索失败 \(error)")
                self.restartIfNeeded(b, after: 4, force: true)
            }
        }
        b.start(queue: .main)
        restartIfNeeded(b, after: 10)
    }
    private func restartIfNeeded(_ b: NWBrowser, after delay: Double, force: Bool = false) {
        watchdog?.cancel()
        let check = DispatchWorkItem { [weak self, weak b] in
            guard let self, let b, self.browser === b else { return }
            if force || !self.devices.values.contains(where: { $0.endpoint.id != "tv" }) {
                Diagnostics.note("Bonjour 正在重新发现音箱")
                self.stop()
                self.changed([])
                self.start()
            }
        }
        watchdog = check
        DispatchQueue.main.asyncAfter(deadline:.now()+delay, execute:check)
    }
    func stop() {
        watchdog?.cancel()
        browser?.cancel()
        browser = nil
        for key in Array(services.keys) { releaseService(key) }
        records.removeAll()
        devices.removeAll()
    }
    private func releaseService(_ key: String) {
        retries.removeValue(forKey:key)?.cancel()
        let old = services.removeValue(forKey:key)
        old?.delegate = nil
        old?.stop()
    }
    private func refreshRecords(_ results: Set<NWBrowser.Result>) {
        var next = [String: [String:String]]()
        for result in results {
            guard case let .service(name,_,_,_) = result.endpoint,
                  case let .bonjour(txt) = result.metadata else { continue }
            let fields = txt.dictionary
            let model = (fields["model"] ?? "").lowercased()
            if model.hasPrefix("audioaccessory") || model.hasPrefix("homepod") ||
                model.hasPrefix("appletv") || fields["manufacturer"]?.lowercased() == "kef" {
                next[name] = fields
            }
        }
        for key in records.keys where next[key] == nil {
            releaseService(key)
            devices[key] = nil
        }
        records = next
        for key in records.keys {
            if let service = services[key] { update(service) }
            else { resolve(key) }
        }
        changed(Array(devices.values))
    }
    private func resolve(_ name: String) {
        releaseService(name)
        let service = NetService(domain:"local.",type:"_airplay._tcp.",name:name)
        services[name] = service
        service.delegate = self
        service.resolve(withTimeout:6)
        refresh(service,after:8)
    }
    // Fresh resolution picks up DHCP changes even when the TXT data stays constant.
    private func refresh(_ service: NetService, after delay: Double) {
        retries[service.name]?.cancel()
        let item = DispatchWorkItem { [weak self, weak service] in
            guard let self, let service, self.services[service.name] === service else { return }
            self.resolve(service.name)
        }
        retries[service.name] = item
        DispatchQueue.main.asyncAfter(deadline:.now()+delay, execute:item)
    }
    func netService(_ sender: NetService, didNotResolve errorDict: [String:NSNumber]) {
        guard services[sender.name] === sender else { return }
        Diagnostics.note("Bonjour 地址解析失败 \(errorDict)")
        refresh(sender, after: 4)
    }
    func netServiceDidResolveAddress(_ sender: NetService) {
        guard services[sender.name] === sender else { return }
        update(sender)
        changed(Array(devices.values))
        refresh(sender, after: sender.addresses?.compactMap(Self.address).first == nil ? 3 : 30)
    }
    private func update(_ service: NetService) {
        guard let fields = records[service.name], service.port > 0,
              let ip = service.addresses?.compactMap(Self.address).first else { return }
        let model = (fields["model"] ?? "").lowercased()
        let uid = fields["deviceid"] ?? fields["pi"] ?? service.name
        let id: String
        if model.hasPrefix("audioaccessory") || model.hasPrefix("homepod") {
            id = "homepod:" + uid
        } else if fields["manufacturer"]?.lowercased() == "kef" {
            id = "kef:" + uid
        } else if model.hasPrefix("appletv"), Self.localAddresses().contains(ip) {
            id = "tv"
        } else { return }
        let flags = fields["flags"].flatMap { UInt64($0.lowercased().replacingOccurrences(of: "0x", with: ""), radix: 16) }
        let target = Endpoint(id, id == "tv" ? "127.0.0.1" : ip, service.port)
        devices[service.name] = Device(endpoint: target, name: service.name, group: fields["gid"],
                                      playing: target.relay ? flags.map { ($0 & 0x800) != 0 } : nil)
    }
    private static func address(_ data: Data) -> String? {
        guard data.count >= MemoryLayout<sockaddr_in>.size else { return nil }
        var address = data.withUnsafeBytes { $0.loadUnaligned(as: sockaddr_in.self) }
        guard address.sin_family == AF_INET else { return nil }
        var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &address.sin_addr, &text, socklen_t(text.count)) != nil else { return nil }
        return String(cString: text)
    }
    private static func localAddresses() -> Set<String> {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        var result = Set<String>()
        var item = first
        while let entry = item?.pointee {
            if let addr = entry.ifa_addr, addr.pointee.sa_family == AF_INET,
               let ip = address(Data(bytes: addr, count: MemoryLayout<sockaddr_in>.size)) { result.insert(ip) }
            item = entry.ifa_next
        }
        return result
    }
}
