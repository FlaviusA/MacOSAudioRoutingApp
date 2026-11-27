import SwiftUI
import AppKit
import ServiceManagement

@main
struct AppVolumesApp: App {
    @StateObject private var mixer = Mixer()
    var body: some Scene {
        MenuBarExtra("App Volumes", systemImage: "slider.vertical.3") {
            MixerView().environmentObject(mixer)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in mixer.shutdown() }
        }
        .menuBarExtraStyle(.window)
    }
}

struct MixerView: View {
    @EnvironmentObject var mixer: Mixer
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("App Volumes").font(.headline)
            if mixer.apps.isEmpty {
                Text("No apps are using audio right now.\nStart playing something.")
                    .foregroundStyle(.secondary).font(.callout).padding(.vertical, 8)
            }
            ForEach(mixer.apps) { app in AppRow(app: app) }
            if let e = mixer.error { Text(e).font(.caption).foregroundStyle(.red) }
            Divider()
            HStack {
                Toggle("Open at login", isOn: $launchAtLogin).toggleStyle(.checkbox).font(.caption)
                    .onChange(of: launchAtLogin) { _, on in
                        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                        catch { launchAtLogin = SMAppService.mainApp.status == .enabled }
                    }
                Spacer()
                Button("Quit") { mixer.shutdown(); NSApp.terminate(nil) }
            }
        }
        .padding(14).frame(width: 340)
    }
}

struct AppRow: View {
    @EnvironmentObject var mixer: Mixer
    let app: AppEntry
    var body: some View {
        let vol = mixer.volumes[app.id] ?? 1.0
        let muted = mixer.muted.contains(app.id)
        HStack(spacing: 8) {
            if let i = app.icon { Image(nsImage: i).resizable().frame(width: 24, height: 24) }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(app.name).lineLimit(1).font(.system(size: 12, weight: .medium))
                        .opacity(app.playing ? 1 : 0.55)
                    Spacer(minLength: 4)
                    OutputMenu(appID: app.id)
                }
                Slider(value: Binding(get: { muted ? 0 : vol }, set: { mixer.setVolume($0, for: app.id) }), in: 0...2)
                    .controlSize(.small)
            }
            Button { mixer.toggleMute(app.id) } label: {
                Image(systemName: muted || vol == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 18)
            }.buttonStyle(.borderless)
            Text("\(Int(((muted ? 0 : vol) * 100).rounded()))%")
                .font(.system(size: 11).monospacedDigit()).frame(width: 40, alignment: .trailing)
                .onTapGesture(count: 2) { mixer.reset(app.id) }
        }
    }
}

struct OutputMenu: View {
    @EnvironmentObject var mixer: Mixer
    let appID: String
    var body: some View {
        let current = mixer.routes[appID]
        let label = current.flatMap { uid in mixer.devices.first { $0.uid == uid }?.name } ?? "System Default"
        Menu {
            Button { mixer.setRoute(nil, for: appID) } label: {
                Label("System Default", systemImage: current == nil ? "checkmark" : "")
            }
            Divider()
            ForEach(mixer.devices) { d in
                Button { mixer.setRoute(d.uid, for: appID) } label: {
                    Label(d.name, systemImage: current == d.uid ? "checkmark" : "")
                }
            }
        } label: {
            HStack(spacing: 2) {
                Image(systemName: current == nil ? "speaker.wave.2" : "arrow.triangle.branch")
                Text(label).lineLimit(1)
            }.font(.system(size: 10)).foregroundStyle(current == nil ? Color.secondary : Color.accentColor)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    }
}
