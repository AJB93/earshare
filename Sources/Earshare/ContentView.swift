import SwiftUI

struct ContentView: View {
    @ObservedObject var model: Model
    var inMenuBar = false
    @AppStorage("showOthers") private var showOthers = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title2.weight(.semibold))
                Text(subtitle).foregroundStyle(.secondary)
            }

            VStack(spacing: 6) {
                if model.headphones.isEmpty {
                    Text("No headphones paired with this Mac yet.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 56)
                }
                ForEach(model.headphones) { ListenerRow(model: model, listener: $0) }
            }

            Button("Pair new headphones…", systemImage: "plus", action: model.openBluetoothSettings)
                .buttonStyle(.link)

            if !model.others.isEmpty {
                DisclosureGroup("Speakers and screens", isExpanded: $showOthers) {
                    VStack(spacing: 6) {
                        ForEach(model.others) { ListenerRow(model: model, listener: $0) }
                    }
                    .padding(.top, 6)
                }
            }

            if let message = model.message {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }

            mainButton

            if inMenuBar {
                Button("Quit Earshare") { NSApp.terminate(nil) }
                    .buttonStyle(.link)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(20)
        .frame(width: 360)
        .onAppear { model.refresh() }
    }

    private var title: String {
        model.state == .sharing ? "Sharing sound" : "Who's listening?"
    }

    private var subtitle: String {
        switch model.state {
        case .idle: "Pick two or more, then share."
        case .starting: "Getting everyone connected…"
        case .sharing: "Play your movie. Set each volume here."
        }
    }

    @ViewBuilder private var mainButton: some View {
        if model.state == .sharing {
            Button(action: model.stop) {
                Text("Stop sharing").frame(maxWidth: .infinity)
            }
            .controlSize(.extraLarge)
        } else {
            Button(action: model.start) {
                Text(model.state == .starting ? "Connecting…" : "Share sound").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.extraLarge)
            .keyboardShortcut(.defaultAction)
            .disabled(model.state == .starting || model.members.count < 2)
        }
    }
}

struct ListenerRow: View {
    @ObservedObject var model: Model
    let listener: Listener

    private var isSelected: Bool { model.selected.contains(listener.id) }

    var body: some View {
        VStack(spacing: 8) {
            Button { model.toggle(listener) } label: {
                HStack(spacing: 12) {
                    Image(systemName: listener.symbol)
                        .font(.title2)
                        .frame(width: 30)
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(listener.name).fontWeight(.medium).lineLimit(1)
                        Text(status).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if model.connecting.contains(listener.id) {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            if isSelected, let volume = model.volumes[listener.id] {
                HStack(spacing: 8) {
                    Image(systemName: "speaker.fill")
                    Slider(value: Binding(get: { Double(volume) },
                                          set: { model.setVolume(Float($0), for: listener) }), in: 0...1)
                        .accessibilityLabel("Volume for \(listener.name)")
                    Image(systemName: "speaker.wave.3.fill")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(isSelected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 12))
    }

    private var status: String {
        if model.connecting.contains(listener.id) { return "Connecting…" }
        guard listener.device != nil else {
            if model.state == .sharing && isSelected { return "Disconnected. Rejoins when back in range" }
            return isSelected ? "Will connect when you share" : "Not connected"
        }
        if model.state == .sharing && isSelected { return "Listening" }
        return listener.isBluetooth ? "Connected" : "Ready"
    }
}
