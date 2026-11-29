import Foundation
import Observation

/// Owns all receivers, runs auto-discovery and remembers receivers between launches.
@MainActor
@Observable
final class ReceiverStore {
    private(set) var receivers: [Receiver] = []
    private(set) var isScanning = false
    private(set) var scanProgress: Double = 0
    private(set) var subnet: LocalSubnet?
    private(set) var lastScan: Date?
    var scanMessage: String?

    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var autoScanTask: Task<Void, Never>?
    @ObservationIgnored private let defaultsKey = "knownReceiverHosts"

    init() {
        let saved = UserDefaults.standard.stringArray(forKey: defaultsKey) ?? []
        for host in saved { add(host: host, persist: false) }
    }

    // MARK: Summary

    var allChannels: [ChannelStatus] { receivers.flatMap(\.sortedChannels) }
    var liveCount: Int { allChannels.filter(\.transmitterOn).count }
    var lowBatteryCount: Int { allChannels.filter(\.isBatteryLow).count }
    var interferenceCount: Int { allChannels.filter(\.hasInterference).count }

    // MARK: Receivers

    func add(host: String, persist: Bool = true) {
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, !receivers.contains(where: { $0.host == host }) else { return }
        let r = Receiver(host: host)
        receivers.append(r)
        receivers.sort { $0.host.compare($1.host, options: .numeric) == .orderedAscending }
        r.start()
        if persist { save() }
    }

    func remove(_ receiver: Receiver) {
        receiver.stop()
        receivers.removeAll { $0 === receiver }
        save()
    }

    private func save() {
        UserDefaults.standard.set(receivers.map(\.host), forKey: defaultsKey)
    }

    /// Reconnect immediately (e.g. after returning to foreground).
    func reconnectAll() {
        for r in receivers where r.state != .online {
            r.stop()
            r.start()
        }
    }

    // MARK: Discovery

    /// Scans now, then re-scans periodically so receivers powered on later show up on their own.
    /// The first scan after install can come up empty while iOS shows the Local Network prompt;
    /// the quick follow-up scan catches that case.
    func startAutoDiscovery(interval: Duration = .seconds(60)) {
        guard autoScanTask == nil else { return }
        autoScanTask = Task { [weak self] in
            var first = true
            while !Task.isCancelled {
                self?.scan()
                let empty = self?.receivers.isEmpty ?? true
                let wait: Duration = first ? .seconds(10) : (empty ? .seconds(15) : interval)
                first = false
                try? await Task.sleep(for: wait)
            }
        }
    }

    func scan() {
        guard !isScanning else { return }
        guard let subnet = LocalSubnet.current() else {
            scanMessage = "Not on Wi-Fi. Join the same network as your receivers."
            return
        }
        self.subnet = subnet
        isScanning = true
        scanProgress = 0
        scanMessage = nil
        let hosts = subnet.hostAddresses()
        let before = Set(receivers.map(\.host))

        scanTask = Task {
            await Discovery.scan(hosts: hosts,
                                 progress: { [weak self] p in self?.scanProgress = p },
                                 found: { [weak self] f in self?.add(host: f.host) })
            let newCount = Set(self.receivers.map(\.host)).subtracting(before).count
            self.isScanning = false
            self.lastScan = Date()
            if self.receivers.isEmpty {
                self.scanMessage = "No ULX-D receivers found on \(subnet.description). Check the receiver's network settings, or add one by IP."
            } else if newCount > 0 {
                self.scanMessage = "Found \(newCount) new receiver\(newCount == 1 ? "" : "s")."
            }
        }
    }

    func cancelScan() {
        scanTask?.cancel()
    }
}
