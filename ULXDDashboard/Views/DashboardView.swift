import SwiftUI

struct DashboardView: View {
    @Environment(ReceiverStore.self) private var store
    @AppStorage("keepAwake") private var keepAwake = true
    @State private var showingAdd = false
    @State private var selected: SelectedChannel?

    private let columns = [GridItem(.adaptive(minimum: 300), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SummaryBar()

                    if store.isScanning {
                        ProgressView(value: store.scanProgress) {
                            Text("Scanning \(store.subnet?.description ?? "network")…")
                                .font(.caption).foregroundStyle(Palette.muted)
                        }
                        .tint(Palette.rf)
                    } else if let msg = store.scanMessage {
                        Text(msg).font(.footnote).foregroundStyle(Palette.muted)
                    }

                    if store.receivers.isEmpty && !store.isScanning {
                        EmptyState(onAdd: { showingAdd = true }, onScan: store.scan)
                    }

                    ForEach(store.receivers) { receiver in
                        ReceiverSection(receiver: receiver, columns: columns) { ch in
                            selected = SelectedChannel(receiver: receiver, channel: ch.index)
                        }
                    }
                }
                .padding()
            }
            .background(Color.black.ignoresSafeArea())
            .refreshable { store.scan() }
            .navigationTitle("Wireless")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        keepAwake.toggle()
                    } label: {
                        Image(systemName: keepAwake ? "sun.max.fill" : "moon.zzz")
                    }
                    .accessibilityLabel(keepAwake ? "Screen stays awake" : "Screen may sleep")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { store.scan() } label: {
                        Image(systemName: "dot.radiowaves.left.and.right")
                    }
                    .disabled(store.isScanning)
                    .accessibilityLabel("Scan for receivers")
                    Button { showingAdd = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Add receiver by IP")
                }
            }
            .sheet(isPresented: $showingAdd) { AddReceiverSheet() }
            .sheet(item: $selected) { sel in ChannelDetailView(receiver: sel.receiver, channelIndex: sel.channel) }
        }
    }
}

struct SelectedChannel: Identifiable {
    let receiver: Receiver
    let channel: Int
    var id: String { "\(receiver.host)#\(channel)" }
}

private struct SummaryBar: View {
    @Environment(ReceiverStore.self) private var store

    var body: some View {
        HStack(spacing: 10) {
            tile("\(store.liveCount)/\(store.allChannels.count)", "Mics on", Palette.good)
            tile("\(store.lowBatteryCount)", "Low battery", store.lowBatteryCount > 0 ? Palette.bad : Palette.muted)
            tile("\(store.interferenceCount)", "Interference", store.interferenceCount > 0 ? Palette.bad : Palette.muted)
        }
    }

    private func tile(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(color)
            Text(label).font(.caption).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.card))
    }
}

private struct ReceiverSection: View {
    let receiver: Receiver
    let columns: [GridItem]
    let onSelect: (ChannelStatus) -> Void
    @Environment(ReceiverStore.self) private var store

    private var statusColor: Color {
        switch receiver.state {
        case .online: return Palette.good
        case .connecting: return Palette.warn
        case .offline: return Palette.bad
        }
    }

    private var statusText: String {
        switch receiver.state {
        case .online: return "\(receiver.modelName) · \(receiver.host)"
        case .connecting: return "Connecting to \(receiver.host)…"
        case .offline(let why): return "Offline · \(receiver.host) · \(why)"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                StatusDot(color: statusColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(receiver.displayName).font(.headline)
                    Text(statusText).font(.caption).foregroundStyle(Palette.muted).lineLimit(1)
                }
                Spacer()
            }
            .contextMenu {
                Button(role: .destructive) { store.remove(receiver) } label: {
                    Label("Forget Receiver", systemImage: "trash")
                }
            }

            if receiver.channels.isEmpty, receiver.state == .online {
                ProgressView().frame(maxWidth: .infinity)
            }

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(receiver.sortedChannels) { ch in
                    ChannelCard(channel: ch, receiverOnline: receiver.state == .online)
                        .onTapGesture { onSelect(ch) }
                }
            }
        }
    }
}

private struct EmptyState: View {
    let onAdd: () -> Void
    let onScan: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 44))
                .foregroundStyle(Palette.muted)
            Text("No receivers yet").font(.headline)
            Text("Make sure this iPhone is on the same network as your ULX-D receivers, and that Local Network access is allowed in Settings › Privacy.")
                .font(.footnote)
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
            HStack {
                Button("Scan Again", action: onScan).buttonStyle(.borderedProminent)
                Button("Add by IP", action: onAdd).buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}
