import Foundation
import Network
import Observation

/// One ULX-D receiver (ULXD4, ULXD4D or ULXD4Q), kept connected over TCP 2202.
@MainActor
@Observable
final class Receiver: Identifiable {
    enum State: Equatable {
        case connecting
        case online
        case offline(String)
    }

    let host: String
    var id: String { host }

    var deviceName: String = ""
    var firmware: String = ""
    var state: State = .connecting
    var channels: [Int: ChannelStatus] = [:]
    var deviceProperties: [String: String] = [:]

    var displayName: String { deviceName.isEmpty ? host : deviceName }
    var sortedChannels: [ChannelStatus] { channels.values.sorted { $0.index < $1.index } }

    var modelName: String {
        switch channels.count {
        case 4: return "ULXD4Q"
        case 2: return "ULXD4D"
        case 1: return "ULXD4"
        default: return "ULX-D"
        }
    }

    @ObservationIgnored private var connection: NWConnection?
    @ObservationIgnored private var framer = ULXDFramer()
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var reconnectTask: Task<Void, Never>?
    @ObservationIgnored private var retryDelay: Double = 1
    @ObservationIgnored private var meteringEnabledFor: Set<Int> = []
    @ObservationIgnored private var running = false

    /// Meter update interval in ms.
    static let meterRate = 250

    init(host: String) {
        self.host = host
    }

    // MARK: Lifecycle

    func start() {
        guard !running else { return }
        running = true
        connect()
    }

    func stop() {
        running = false
        refreshTask?.cancel()
        reconnectTask?.cancel()
        connection?.cancel()
        connection = nil
        state = .offline("Stopped")
    }

    private func connect() {
        connection?.cancel()
        framer = ULXDFramer()
        meteringEnabledFor = []
        state = .connecting

        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        tcp.connectionTimeout = 5
        let params = NWParameters(tls: nil, tcp: tcp)
        let conn = NWConnection(host: NWEndpoint.Host(host),
                                port: NWEndpoint.Port(rawValue: ULXD.port)!,
                                using: params)
        connection = conn

        conn.stateUpdateHandler = { [weak self] newState in
            Task { @MainActor in self?.handle(state: newState, for: conn) }
        }
        conn.start(queue: .global(qos: .userInitiated))
    }

    private func handle(state newState: NWConnection.State, for conn: NWConnection) {
        guard conn === connection else { return }
        switch newState {
        case .ready:
            state = .online
            retryDelay = 1
            receive(on: conn)
            send(ULXD.getAll())
            startRefreshing()
        case .failed(let error):
            scheduleReconnect(reason: error.localizedDescription)
        case .waiting(let error):
            scheduleReconnect(reason: error.localizedDescription)
        case .cancelled:
            break
        default:
            break
        }
    }

    private func scheduleReconnect(reason: String) {
        connection?.cancel()
        connection = nil
        refreshTask?.cancel()
        state = .offline(reason)
        // Keep last-known values but blank out live meters so stale data doesn't look live.
        for key in channels.keys {
            channels[key]?.rfRaw = nil
            channels[key]?.audioRaw = nil
        }
        guard running else { return }
        let delay = retryDelay
        retryDelay = min(retryDelay * 2, 15)
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.connect()
        }
    }

    /// Full refresh every 10 s as a safety net; the receiver also pushes REP on every change.
    private func startRefreshing() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled else { return }
                self?.send(ULXD.getAll())
            }
        }
    }

    // MARK: I/O

    func send(_ command: String) {
        guard let conn = connection else { return }
        conn.send(content: Data(command.utf8), completion: .contentProcessed { _ in })
    }

    private func receive(on conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, isComplete, error in
            Task { @MainActor in
                guard let self, conn === self.connection else { return }
                if let data, !data.isEmpty {
                    for frame in self.framer.append(data) {
                        if let msg = ULXD.parse(frame) { self.apply(msg) }
                    }
                }
                if let error {
                    self.scheduleReconnect(reason: error.localizedDescription)
                } else if isComplete {
                    self.scheduleReconnect(reason: "Connection closed")
                } else {
                    self.receive(on: conn)
                }
            }
        }
    }

    private func apply(_ message: ULXD.Message) {
        switch message {
        case .report(0, let key, let value):
            deviceProperties[key] = value
            switch key {
            case "DEVICE_ID": deviceName = value
            case "FW_VER": firmware = value
            default: break
            }
        case .report(let ch, let key, let value):
            guard (1...ULXD.maxChannels).contains(ch) else { return }
            channels[ch, default: ChannelStatus(index: ch)].apply(key: key, value: value)
            enableMetering(for: ch)
        case .sample(let ch, let antenna, let rf, let audio):
            guard (1...ULXD.maxChannels).contains(ch) else { return }
            channels[ch, default: ChannelStatus(index: ch)].applySample(antenna: antenna, rf: rf, audio: audio)
        }
    }

    private func enableMetering(for channel: Int) {
        guard !meteringEnabledFor.contains(channel) else { return }
        meteringEnabledFor.insert(channel)
        send(ULXD.setMeterRate(channel: channel, milliseconds: Self.meterRate))
    }
}
