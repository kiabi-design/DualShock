import Foundation
import Darwin

/// Looks for a PS4 running Control4Free by asking every address of the phone's own /24 network
/// for http://<ip>:4264/api/status. That endpoint is the launcher API and answers 403 unless the
/// request carries `X-Control4Free-Launcher: 1` (docs/protocol.md).
enum Discovery {
    static let port = 4264

    private final class State {
        let lock = NSLock()
        var pending = 0
        var finished = false
        var session: URLSession?
        let completion: (String?) -> Void
        init(_ completion: @escaping (String?) -> Void) { self.completion = completion }

        func hit(_ host: String) {
            lock.lock(); defer { lock.unlock() }
            if finished { return }
            finished = true
            session?.invalidateAndCancel()
            DispatchQueue.main.async { self.completion(host) }
        }

        func miss() {
            lock.lock(); defer { lock.unlock() }
            pending -= 1
            if pending <= 0 && !finished {
                finished = true
                session?.invalidateAndCancel()
                DispatchQueue.main.async { self.completion(nil) }
            }
        }
    }

    /// (network address of the /24, the phone's own last octet) for Wi-Fi and hotspot interfaces.
    private static func localNetworks() -> [(base: UInt32, own: UInt32)] {
        var result: [(base: UInt32, own: UInt32)] = []
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let item = cursor {
            let ifa = item.pointee
            cursor = ifa.ifa_next
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let name = String(cString: ifa.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("bridge") else { continue }
            let flags = Int32(ifa.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            let sin = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
            let ip = UInt32(bigEndian: sin.sin_addr.s_addr)
            result.append((base: ip & 0xFFFF_FF00, own: ip & 0xFF))
        }
        return result
    }

    static func scan(completion: @escaping (String?) -> Void) {
        let networks = localNetworks()
        guard !networks.isEmpty else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 1.5
        config.timeoutIntervalForResource = 4
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: config)

        let state = State(completion)
        state.session = session

        var targets: [String] = []
        for net in networks {
            for last in UInt32(1)...UInt32(254) where last != net.own {
                let ip = net.base | last
                targets.append("\((ip >> 24) & 255).\((ip >> 16) & 255).\((ip >> 8) & 255).\(ip & 255)")
            }
        }
        state.pending = targets.count

        for ip in targets {
            guard let url = URL(string: "http://\(ip):\(port)/api/status") else { state.miss(); continue }
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 1.5)
            request.setValue("1", forHTTPHeaderField: "X-Control4Free-Launcher")
            session.dataTask(with: request) { data, response, error in
                if error == nil,
                   (response as? HTTPURLResponse)?.statusCode == 200,
                   let data = data,
                   let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                   (object["application"] as? String) == "Control4Free" {
                    state.hit("\(ip):\(port)")
                } else {
                    state.miss()
                }
            }.resume()
        }
    }
}
