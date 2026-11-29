import Foundation

/// Live status of one receiver channel (one wireless mic / bodypack).
struct ChannelStatus: Identifiable, Equatable {
    let index: Int
    var id: Int { index }

    var name: String = ""
    var txType: String = "UNKNOWN"        // ULXD1, ULXD2, ULXD6, ULXD8, UNKNOWN
    var batteryBars: Int?                 // 0...5
    var batteryPercent: Int?              // Li-ion only
    var batteryMinutes: Int?              // Li-ion only
    var batteryType: String?              // LION, ALKA, NIMH, LITH ...
    var rfRaw: Int?                       // 0...115
    var audioRaw: Int?                    // 0...50
    var antenna: String = "XX"            // AX, XB, XX
    var frequencyMHz: Double?
    var groupChannel: String?
    var gainDB: Int?
    var interference: String?
    var encryptionWarning = false
    var lastSample: Date?
    var raw: [String: String] = [:]

    init(index: Int) { self.index = index }

    // MARK: Derived

    /// The receiver reports TX_TYPE UNKNOWN when no transmitter is linked/on.
    var transmitterOn: Bool { !txType.isEmpty && txType != "UNKNOWN" }

    var displayName: String { name.isEmpty ? "CH \(index)" : name }

    var rfDBm: Int? { rfRaw.map { $0 - 128 } }
    var audioDBFS: Int? { audioRaw.map { $0 - 50 } }

    /// 0...1 for meters.
    var rfFraction: Double { Double(rfRaw ?? 0) / 115.0 }
    var audioFraction: Double { Double(audioRaw ?? 0) / 50.0 }

    var antennaA: Bool { antenna.hasPrefix("A") }
    var antennaB: Bool { antenna.hasSuffix("B") }

    var isBatteryLow: Bool {
        guard transmitterOn else { return false }
        if let m = batteryMinutes, m < 60 { return true }
        if let b = batteryBars, b <= 1 { return true }
        return false
    }

    var hasInterference: Bool {
        guard let i = interference else { return false }
        return i != "NONE" && !i.isEmpty
    }

    var typeLabel: String {
        switch txType {
        case "ULXD1": return "Bodypack"
        case "ULXD2": return "Handheld"
        case "ULXD6": return "Boundary"
        case "ULXD8": return "Gooseneck"
        default: return transmitterOn ? txType : "No TX"
        }
    }

    var batteryText: String {
        guard transmitterOn else { return "—" }
        if let m = batteryMinutes {
            return String(format: "%d:%02d", m / 60, m % 60)
        }
        if let p = batteryPercent { return "\(p)%" }
        if let b = batteryBars { return "\(b)/5" }
        return "—"
    }

    // MARK: Applying protocol reports

    mutating func apply(key: String, value: String) {
        raw[key] = value
        let n = Int(value)
        switch key {
        case "CHAN_NAME": name = value
        case "TX_TYPE": txType = value
        case "BATT_BARS": batteryBars = (n ?? 255) <= 5 ? n : nil
        case "BATT_CHARGE": batteryPercent = (n ?? 255) <= 100 ? n : nil
        // 65535 unknown, 65534 calculating, 65533 comm warning
        case "BATT_RUN_TIME": batteryMinutes = (n ?? 65535) < 65533 ? n : nil
        case "BATT_TYPE": batteryType = value == "UNKN" ? nil : value
        case "RX_RF_LVL": rfRaw = n
        case "AUDIO_LVL": audioRaw = n
        case "RF_ANTENNA": antenna = value
        case "FREQUENCY":
            // 7 digits, kHz with implied decimal: 0578350 -> 578.350 MHz
            frequencyMHz = n.map { Double($0) / 1000.0 }
        case "GROUP_CHAN": groupChannel = value == "--,--" ? nil : value
        case "AUDIO_GAIN": gainDB = n.map { $0 - 18 }
        case "INTERFERENCE_STATUS": interference = value
        case "ENCRYPTION_WARNING": encryptionWarning = value == "ON"
        default: break
        }
    }

    mutating func applySample(antenna: String, rf: Int, audio: Int) {
        self.antenna = antenna
        rfRaw = rf
        audioRaw = audio
        lastSample = Date()
    }
}
