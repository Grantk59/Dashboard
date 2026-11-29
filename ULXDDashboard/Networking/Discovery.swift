import Foundation
import Network

/// Finds ULX-D receivers by probing every host on the local subnet for TCP port 2202
/// and confirming it answers a ULX-D `GET DEVICE_ID`.
///
/// Shure's own discovery uses SLP multicast, which on iOS requires Apple's restricted
/// `com.apple.developer.networking.multicast` entitlement. A unicast TCP sweep needs only the
/// standard Local Network permission and finds the same receivers in a few seconds.
enum Discovery {
    struct Found: Hashable {
        let host: String
        let deviceName: String
    }

    static func scan(hosts: [String],
                     concurrency: Int = 48,
                     timeout: Double = 1.5,
                     progress: @escaping @MainActor (Double) -> Void,
                     found: @escaping @MainActor (Found) -> Void) async {
        guard !hosts.isEmpty else { return }
        var done = 0
        await withTaskGroup(of: Found?.self) { group in
            var pending = hosts[...]
            for _ in 0..<concurrency {
                guard let host = pending.popFirst() else { break }
                group.addTask { await probe(host: host, timeout: timeout) }
            }

            while let result = await group.next() {
                done += 1
                await progress(Double(done) / Double(hosts.count))
                if let result { await found(result) }
                if Task.isCancelled { group.cancelAll(); break }
                if let host = pending.popFirst() {
                    group.addTask { await probe(host: host, timeout: timeout) }
                }
            }
        }
    }

    /// Connects to host:2202, sends `< GET DEVICE_ID >` and waits for a `REP DEVICE_ID`.
    static func probe(host: String, timeout: Double) async -> Found? {
        await withCheckedContinuation { (cont: CheckedContinuation<Found?, Never>) in
            let queue = DispatchQueue(label: "probe.\(host)")
            let tcp = NWProtocolTCP.Options()
            tcp.connectionTimeout = Int(ceil(timeout))
            let conn = NWConnection(host: NWEndpoint.Host(host),
                                    port: NWEndpoint.Port(rawValue: ULXD.port)!,
                                    using: NWParameters(tls: nil, tcp: tcp))
            var finished = false
            var framer = ULXDFramer()

            func finish(_ result: Found?) {
                guard !finished else { return }
                finished = true
                conn.stateUpdateHandler = nil
                conn.cancel()
                cont.resume(returning: result)
            }

            func read() {
                conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, isComplete, error in
                    queue.async {
                        if let data {
                            for frame in framer.append(data) {
                                if case .report(_, "DEVICE_ID", let name)? = ULXD.parse(frame) {
                                    finish(Found(host: host, deviceName: name))
                                    return
                                }
                            }
                        }
                        if error != nil || isComplete { finish(nil) } else if !finished { read() }
                    }
                }
            }

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    conn.send(content: Data(ULXD.get("DEVICE_ID").utf8), completion: .contentProcessed { _ in })
                    read()
                case .failed, .cancelled:
                    finish(nil)
                case .waiting:
                    // Host unreachable / connection refused — not a receiver.
                    finish(nil)
                default:
                    break
                }
            }
            queue.asyncAfter(deadline: .now() + timeout) { finish(nil) }
            conn.start(queue: queue)
        }
    }
}
