import SwiftUI

enum Palette {
    static let card = Color(white: 0.11)
    static let cardRaised = Color(white: 0.16)
    static let good = Color.green
    static let warn = Color.yellow
    static let bad = Color.red
    static let rf = Color.cyan
    static let muted = Color(white: 0.55)
}

/// Horizontal level meter with optional peak-style segmenting.
struct LevelMeter: View {
    var fraction: Double
    var tint: Color
    var segments = 20
    var hot: Double = 1.1   // fraction above which segments turn red

    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = 2
            let w = (geo.size.width - gap * CGFloat(segments - 1)) / CGFloat(segments)
            HStack(spacing: gap) {
                ForEach(0..<segments, id: \.self) { i in
                    let threshold = Double(i + 1) / Double(segments)
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(threshold <= fraction + 0.0001
                              ? (threshold > hot ? Palette.bad : tint)
                              : Color.white.opacity(0.08))
                        .frame(width: max(w, 1))
                }
            }
        }
        .frame(height: 8)
        .animation(.linear(duration: 0.15), value: fraction)
    }
}

/// Five-bar battery glyph matching the receiver's BATT_BARS.
struct BatteryGauge: View {
    var bars: Int?
    var on: Bool

    private var color: Color {
        guard on, let bars else { return Palette.muted }
        switch bars {
        case 0...1: return Palette.bad
        case 2: return Palette.warn
        default: return Palette.good
        }
    }

    var body: some View {
        HStack(spacing: 1.5) {
            HStack(spacing: 2) {
                ForEach(0..<5, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(on && i < (bars ?? 0) ? color : Color.white.opacity(0.1))
                        .frame(width: 5, height: 11)
                }
            }
            .padding(2)
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(color, lineWidth: 1.2))
            RoundedRectangle(cornerRadius: 1).fill(color).frame(width: 2, height: 6)
        }
        .accessibilityLabel(on && bars != nil ? "Battery \(bars!) of 5 bars" : "Battery unknown")
    }
}

/// A/B diversity antenna indicators.
struct AntennaIndicator: View {
    var a: Bool
    var b: Bool

    var body: some View {
        HStack(spacing: 3) {
            pill("A", lit: a)
            pill("B", lit: b)
        }
    }

    private func pill(_ label: String, lit: Bool) -> some View {
        Text(label)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .frame(width: 16, height: 14)
            .background(RoundedRectangle(cornerRadius: 3).fill(lit ? Palette.rf : Color.white.opacity(0.08)))
            .foregroundStyle(lit ? Color.black : Palette.muted)
    }
}

struct StatusDot: View {
    var color: Color
    var body: some View { Circle().fill(color).frame(width: 8, height: 8) }
}
