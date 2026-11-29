import SwiftUI

/// Manual entry for receivers on another subnet/VLAN that the sweep can't reach.
struct AddReceiverSheet: View {
    @Environment(ReceiverStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var host = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("192.168.1.50", text: $host)
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit(add)
                } header: {
                    Text("Receiver IP address or hostname")
                } footer: {
                    Text("Find it on the receiver front panel under Device Utilities › Network. The app connects on TCP port 2202.")
                }
            }
            .navigationTitle("Add Receiver")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add).disabled(host.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func add() {
        store.add(host: host)
        dismiss()
    }
}

/// Everything the receiver reports for one channel, including raw protocol values.
struct ChannelDetailView: View {
    let receiver: Receiver
    let channelIndex: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let ch = receiver.channels[channelIndex] {
                    Section {
                        ChannelCard(channel: ch, receiverOnline: receiver.state == .online)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                    Section("Signal") {
                        row("RF level", ch.rfDBm.map { "\($0) dBm" })
                        row("Audio level", ch.audioDBFS.map { "\($0) dBFS" })
                        row("Antenna", ch.antenna)
                        row("Frequency", ch.frequencyMHz.map { String(format: "%.3f MHz", $0) })
                        row("Group / Channel", ch.groupChannel)
                        row("Audio gain", ch.gainDB.map { "\($0 >= 0 ? "+" : "")\($0) dB" })
                    }
                    Section("Transmitter") {
                        row("Type", ch.typeLabel)
                        row("Battery type", ch.batteryType)
                        row("Battery", ch.batteryPercent.map { "\($0)%" })
                        row("Run time", ch.batteryMinutes.map { "\($0 / 60) h \($0 % 60) min" })
                        row("Bars", ch.batteryBars.map { "\($0) / 5" })
                    }
                    Section("Raw values") {
                        ForEach(ch.raw.keys.sorted(), id: \.self) { key in
                            row(key, ch.raw[key])
                        }
                    }
                }
                Section("Receiver") {
                    row("Name", receiver.deviceName)
                    row("Address", receiver.host)
                    row("Model", receiver.modelName)
                    row("Firmware", receiver.firmware.isEmpty ? nil : receiver.firmware)
                }
            }
            .navigationTitle(receiver.channels[channelIndex]?.displayName ?? "Channel \(channelIndex)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func row(_ label: String, _ value: String?) -> some View {
        LabeledContent(label) {
            Text(value ?? "—").font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
        }
    }
}
