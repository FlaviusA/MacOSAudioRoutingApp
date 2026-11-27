import SwiftUI
import AppKit
import CoreAudio

struct AppEntry: Identifiable {
    let id: String          // bundle id
    let name: String
    let icon: NSImage?
    var processes: Set<AudioObjectID>
    var playing: Bool
}

@MainActor
final class Mixer: ObservableObject {
    @Published var apps: [AppEntry] = []
    @Published var volumes: [String: Double] = [:]   // 0...2
    @Published var muted: Set<String> = []
    @Published var error: String?
    @Published var devices: [OutputDevice] = []
    @Published var routes: [String: String] = [:]    // app id -> output device UID (absent = system default)
    private var devicesListener: AudioObjectPropertyListenerBlock?

    private var sessions: [String: TapSession] = [:]
    private var outputDevice: AudioObjectID = 0
    private let defaults = UserDefaults.standard
    private var deviceListener: AudioObjectPropertyListenerBlock?

    private var watched = Set<AudioObjectID>()
    private var pending = false
    private var processListener: AudioObjectPropertyListenerBlock!

    init() {
        if let v = defaults.dictionary(forKey: "volumes") as? [String: Double] { volumes = v }
        if let m = defaults.stringArray(forKey: "muted") { muted = Set(m) }
        if let r = defaults.dictionary(forKey: "routes") as? [String: String] { routes = r }
        devices = CA.outputDevices()
        processListener = { [weak self] _, _ in Task { @MainActor in self?.scheduleRefresh() } }
        let sys = AudioObjectID(kAudioObjectSystemObject)
        var plist = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                               mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(sys, &plist, .main, processListener)
        var dev = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                             mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let l: AudioObjectPropertyListenerBlock = { [weak self] _, _ in Task { @MainActor in self?.restartAll() } }
        deviceListener = l
        AudioObjectAddPropertyListenerBlock(sys, &dev, .main, l)
        var devs = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let dl: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.devices = CA.outputDevices(); self?.scheduleRefresh() }
        }
        devicesListener = dl
        AudioObjectAddPropertyListenerBlock(sys, &devs, .main, dl)
        let nc = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            nc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in self?.scheduleRefresh() } }
        }
        refresh()
    }

    /// Coalesce bursts of audio events into a single refresh.
    func scheduleRefresh() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.pending = false; self?.refresh()
        }
    }

    private func watch(_ objs: [AudioObjectID]) {
        let now = Set(objs)
        for o in now.subtracting(watched) {
            var a = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningOutput,
                                               mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            AudioObjectAddPropertyListenerBlock(o, &a, .main, processListener)
        }
        for o in watched.subtracting(now) {
            var a = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningOutput,
                                               mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            AudioObjectRemovePropertyListenerBlock(o, &a, .main, processListener)
        }
        watched = now
    }

    func gain(for id: String) -> Float { muted.contains(id) ? 0 : Float(volumes[id] ?? 1.0) }
    func isRouted(_ id: String) -> Bool { routes[id] != nil }
    func setRoute(_ uid: String?, for id: String) {
        if let uid { routes[id] = uid } else { routes[id] = nil }
        defaults.set(routes, forKey: "routes")
        syncSessions()
    }
    /// Device an app should play through: its chosen one if present, else the system default.
    func targetDevice(for id: String) -> AudioObjectID {
        if let uid = routes[id], let d = devices.first(where: { $0.uid == uid }) { return d.id }
        return outputDevice
    }
    func isCustom(_ id: String) -> Bool { muted.contains(id) || abs((volumes[id] ?? 1) - 1) > 0.001 }

    func setVolume(_ v: Double, for id: String) {
        volumes[id] = v
        if v > 0 { muted.remove(id) }
        persist(); apply(id)
    }
    func toggleMute(_ id: String) {
        if muted.contains(id) { muted.remove(id) } else { muted.insert(id) }
        persist(); apply(id)
    }
    func reset(_ id: String) { volumes[id] = 1; muted.remove(id); persist(); apply(id) }

    private func persist() {
        defaults.set(volumes, forKey: "volumes")
        defaults.set(Array(muted), forKey: "muted")
    }

    private func apply(_ id: String) {
        if let s = sessions[id] { s.gain.pointee = gain(for: id) }
        syncSessions()
    }

    func restartAll() {
        for s in sessions.values { s.stop() }
        sessions.removeAll()
        refresh()
    }

    func refresh() {
        // Group audio processes by owning app.
        var groups: [String: AppEntry] = [:]
        let objs = CA.processObjects()
        watch(objs)
        var seenPids = Set<pid_t>()
        for obj in objs {
            guard let pid = CA.get(obj, kAudioProcessPropertyPID, as: pid_t.self, default: 0), pid > 0,
                  pid != getpid(),
                  let app = AppResolver.cachedOwner(of: pid) else { continue }
            seenPids.insert(pid)
            let key = app.bundleIdentifier ?? "pid.\(app.processIdentifier)"
            let running = (CA.get(obj, kAudioProcessPropertyIsRunningOutput, as: UInt32.self, default: 0) ?? 0) != 0
            if var e = groups[key] {
                e.processes.insert(obj); e.playing = e.playing || running; groups[key] = e
            } else {
                groups[key] = AppEntry(id: key, name: app.localizedName ?? key, icon: app.icon, processes: [obj], playing: running)
            }
        }
        AppResolver.prune(keeping: seenPids)
        let list = groups.values.sorted {
            if $0.playing != $1.playing { return $0.playing }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        if list.map({ "\($0.id)\($0.playing)\($0.processes.count)" }) != apps.map({ "\($0.id)\($0.playing)\($0.processes.count)" }) {
            apps = list
        }
        if let d = CA.defaultOutputDevice(), d != outputDevice {
            outputDevice = d
            for s in sessions.values { s.stop() }
            sessions.removeAll()
        }
        syncSessions()
    }

    private func syncSessions() {
        guard outputDevice != 0 else { return }
        for app in apps {
            let needs = isCustom(app.id) || isRouted(app.id)
            let dev = targetDevice(for: app.id)
            if let s = sessions[app.id] {
                if !needs { s.stop(); sessions[app.id] = nil }
                else if s.processIDs != app.processes || s.device != dev {
                    s.stop()
                    sessions[app.id] = TapSession(processes: app.processes, outputDevice: dev, gain: gain(for: app.id))
                } else { s.gain.pointee = gain(for: app.id) }
            } else if needs {
                if let s = TapSession(processes: app.processes, outputDevice: dev, gain: gain(for: app.id)) {
                    sessions[app.id] = s; error = nil
                } else {
                    error = "Couldn't tap \(app.name). Allow audio capture in System Settings → Privacy & Security."
                }
            }
        }
        // Drop sessions for apps that disappeared.
        let live = Set(apps.map(\.id))
        for (k, s) in sessions where !live.contains(k) { s.stop(); sessions[k] = nil }
    }

    func shutdown() { for s in sessions.values { s.stop() }; sessions.removeAll() }
}
