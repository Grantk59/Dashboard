import Foundation

/// Shure ULX-D third-party control protocol (ASCII over TCP port 2202).
///
/// Messages look like:
///   `< REP DEVICE_ID {Stage Left      } >`
///   `< REP 1 CHAN_NAME {Lead Vox} >`
///   `< REP 1 BATT_BARS 004 >`
///   `< SAMPLE 1 ALL XB 080 030 >`   (antenna, RF level, audio level)
enum ULXD {
    static let port: UInt16 = 2202

    /// Highest channel count of any ULX-D receiver (ULXD4Q).
    static let maxChannels = 4

    enum Message: Equatable {
        /// `channel` is 0 for device-level properties.
        case report(channel: Int, key: String, value: String)
        case sample(channel: Int, antenna: String, rf: Int, audio: Int)
    }

    // MARK: Commands

    static func getAll(channel: Int = 0) -> String { "< GET \(channel) ALL >" }
    static func get(_ key: String, channel: Int = 0) -> String {
        channel == 0 ? "< GET \(key) >" : "< GET \(channel) \(key) >"
    }
    /// Metering interval in milliseconds (0 disables, otherwise 100...99999).
    static func setMeterRate(channel: Int, milliseconds: Int) -> String {
        "< SET \(channel) METER_RATE \(String(format: "%05d", milliseconds)) >"
    }

    // MARK: Parsing

    /// Parses the content of a single `< ... >` frame.
    static func parse(_ frame: String) -> Message? {
        var body = frame.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.hasPrefix("<") { body.removeFirst() }
        if body.hasSuffix(">") { body.removeLast() }

        let tokens = tokenize(body)
        guard let verb = tokens.first else { return nil }

        switch verb {
        case "REP":
            var rest = Array(tokens.dropFirst())
            var channel = 0
            if let first = rest.first, let n = Int(first) {
                channel = n
                rest.removeFirst()
            }
            guard let key = rest.first else { return nil }
            let value = rest.dropFirst().joined(separator: " ")
            return .report(channel: channel, key: key, value: value)

        case "SAMPLE":
            // SAMPLE <ch> ALL <antenna> <rf> <audio>
            guard tokens.count >= 6,
                  let ch = Int(tokens[1]), tokens[2] == "ALL",
                  let rf = Int(tokens[4]), let audio = Int(tokens[5]) else { return nil }
            return .sample(channel: ch, antenna: tokens[3], rf: rf, audio: audio)

        default:
            return nil
        }
    }

    /// Splits on whitespace, keeping `{braced strings}` together (braces removed, padding trimmed).
    static func tokenize(_ s: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inBraces = false
        for ch in s {
            if inBraces {
                if ch == "}" {
                    tokens.append(current.trimmingCharacters(in: .whitespaces))
                    current = ""
                    inBraces = false
                } else {
                    current.append(ch)
                }
            } else if ch == "{" {
                if !current.isEmpty { tokens.append(current); current = "" }
                inBraces = true
            } else if ch.isWhitespace {
                if !current.isEmpty { tokens.append(current); current = "" }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { tokens.append(inBraces ? current.trimmingCharacters(in: .whitespaces) : current) }
        return tokens
    }
}

/// Splits a TCP byte stream into complete `< ... >` frames.
struct ULXDFramer {
    private var buffer = ""

    mutating func append(_ data: Data) -> [String] {
        buffer += String(decoding: data, as: UTF8.self)
        var frames: [String] = []
        while let end = buffer.firstIndex(of: ">") {
            let chunk = buffer[...end]
            if let start = chunk.lastIndex(of: "<") {
                frames.append(String(chunk[start...]))
            }
            buffer.removeSubrange(...end)
        }
        // Guard against garbage from a non-ULX-D device filling memory.
        if buffer.count > 4096 { buffer.removeAll() }
        return frames
    }
}
