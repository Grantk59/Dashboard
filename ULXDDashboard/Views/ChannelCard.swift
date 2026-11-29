import SwiftUI

struct ChannelCard: View {
    let channel: ChannelStatus
    let receiverOnline: Bool

    private var alertColor: Color? {
        guard receiverOnline else { return nil }
        if channel.hasInterference { return Palette.bad }
        if channel.isBatteryLow { return Palette.bad }
        if channel.encryptionWarning { return Palette.warn }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header: channel number + name
            HStack(alignment: .firstTextBaseline) {
                Text("\(channel.index)")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(.black)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(channel.transmitterOn ? Palette.good : Palette.muted))
                Text(channel.displayName)
                    .font(.system(size: 18, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 4)
            }

            // Transmitter + battery
            HStack {
                Label(channel.typeLabel, systemImage: channel.txType == "ULXD1" ? "rectangle.portrait" : "mic.fill")
                    .font(.caption)
                    .foregroundStyle(channel.transmitterOn ? Color.primary : Palette.muted)
                Spacer()
                BatteryGauge(bars: channel.batteryBars, on: channel.transmitterOn)
                Text(channel.batteryText)
                    .font(.system(.callout, design: .monospaced).weight(.semibold))
                    .foregroundStyle(channel.isBatteryLow ? Palette.bad : Color.primary)
            }

            // RF
            HStack(spacing: 6) {
                Text("RF").font(.caption2.bold()).foregroundStyle(Palette.muted).frame(width: 22, alignment: .leading)
                LevelMeter(fraction: channel.rfFraction, tint: Palette.rf)
                AntennaIndicator(a: channel.antennaA, b: channel.antennaB)
            }

            // Audio
            HStack(spacing: 6) {
                Text("AF").font(.caption2.bold()).foregroundStyle(Palette.muted).frame(width: 22, alignment: .leading)
                LevelMeter(fraction: channel.audioFraction, tint: Palette.good, hot: 0.88)
                Text(channel.audioDBFS.map { "\($0)" } ?? "—")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 35, alignment: .trailing)
            }

            // Footer
            HStack(spacing: 8) {
                if let f = channel.frequencyMHz {
                    Text(String(format: "%.3f MHz", f))
                }
                if let gc = channel.groupChannel {
                    Text("G/C \(gc)")
                }
                Spacer()
                if channel.hasInterference {
                    Label("Interference", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Palette.bad)
                } else if channel.encryptionWarning {
                    Label("Encryption", systemImage: "lock.trianglebadge.exclamationmark").foregroundStyle(Palette.warn)
                }
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(Palette.muted)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(alertColor ?? .clear, lineWidth: 2))
        .opacity(receiverOnline ? 1 : 0.45)
    }
}
