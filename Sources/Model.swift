import AppKit
import Combine
import Foundation
import ServiceManagement

struct Setting { var kelvin: Double; var brightness: Double }

@MainActor
final class Model: ObservableObject {
    private let d = UserDefaults.standard
    private let gamma = GammaController()

    // MARK: persisted settings
    @Published var enabled: Bool { didSet { d.set(enabled, forKey: "enabled") } }
    @Published var manual: Bool { didSet { d.set(manual, forKey: "manual") } }
    @Published var manualK: Double { didSet { d.set(manualK, forKey: "manualK") } }
    @Published var manualB: Double { didSet { d.set(manualB, forKey: "manualB") } }

    @Published var wakeMin: Int { didSet { d.set(wakeMin, forKey: "wakeMin") } }
    @Published var eveningMin: Int { didSet { d.set(eveningMin, forKey: "eveningMin") } }
    @Published var bedMin: Int { didSet { d.set(bedMin, forKey: "bedMin") } }
    @Published var dayK: Double { didSet { d.set(dayK, forKey: "dayK") } }
    @Published var dayB: Double { didSet { d.set(dayB, forKey: "dayB") } }
    @Published var eveK: Double { didSet { d.set(eveK, forKey: "eveK") } }
    @Published var eveB: Double { didSet { d.set(eveB, forKey: "eveB") } }
    @Published var nightK: Double { didSet { d.set(nightK, forKey: "nightK") } }
    @Published var nightB: Double { didSet { d.set(nightB, forKey: "nightB") } }
    @Published var transitionMin: Double { didSet { d.set(transitionMin, forKey: "transitionMin") } }

    // MARK: live state
    @Published private(set) var current = RGB.white      // what is on screen right now
    @Published private(set) var target = Setting(kelvin: 6500, brightness: 1)
    @Published private(set) var phase = ""
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled

    private var lastApply = Date.distantPast
    private var timer: Timer?

    init() {
        d.register(defaults: [
            "enabled": true, "manual": false, "manualK": 1900.0, "manualB": 1.0,
            "wakeMin": 7 * 60, "eveningMin": 19 * 60 + 30, "bedMin": 22 * 60 + 30,
            "dayK": 6500.0, "dayB": 1.0, "eveK": 2700.0, "eveB": 0.95,
            "nightK": 1000.0, "nightB": 0.7, "transitionMin": 40.0,
        ])
        enabled = d.bool(forKey: "enabled")
        manual = d.bool(forKey: "manual")
        manualK = d.double(forKey: "manualK")
        manualB = d.double(forKey: "manualB")
        wakeMin = d.integer(forKey: "wakeMin")
        eveningMin = d.integer(forKey: "eveningMin")
        bedMin = d.integer(forKey: "bedMin")
        dayK = d.double(forKey: "dayK"); dayB = d.double(forKey: "dayB")
        eveK = d.double(forKey: "eveK"); eveB = d.double(forKey: "eveB")
        nightK = d.double(forKey: "nightK"); nightB = d.double(forKey: "nightB")
        transitionMin = d.double(forKey: "transitionMin")

        let refresh: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor in self?.displaysChanged() }
        }
        NotificationCenter.default.addObserver(forName: GammaController.displaysChanged, object: nil, queue: .main, using: refresh)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: refresh)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main, using: refresh)

        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tick()
    }

    // MARK: schedule

    /// Where the schedule says we should be at `date`, plus a human label.
    func scheduled(at date: Date) -> (Setting, String) {
        let cal = Calendar.current
        let c = cal.dateComponents([.hour, .minute, .second], from: date)
        let now = Double(c.hour! * 60 + c.minute!) + Double(c.second!) / 60

        let keys: [(Double, Setting, String)] = [
            (Double(wakeMin), Setting(kelvin: dayK, brightness: dayB), "Day"),
            (Double(eveningMin), Setting(kelvin: eveK, brightness: eveB), "Evening"),
            (Double(bedMin), Setting(kelvin: nightK, brightness: nightB), "Late night"),
        ].sorted { $0.0 < $1.0 }

        // Most recent keyframe at or before now (wrapping round midnight).
        var idx = keys.lastIndex { $0.0 <= now } ?? keys.count - 1
        if keys[idx].0 > now { idx = keys.count - 1 }
        let cur = keys[idx], prev = keys[(idx + keys.count - 1) % keys.count]
        var elapsed = now - cur.0
        if elapsed < 0 { elapsed += 24 * 60 }
        let t = transitionMin <= 0 ? 1 : min(1, elapsed / transitionMin)
        let s = smooth(t)
        let k = ColorTemp.lerpK(prev.1.kelvin, cur.1.kelvin, s)
        let b = prev.1.brightness + (cur.1.brightness - prev.1.brightness) * s
        let label = t < 1 ? "\(prev.2) → \(cur.2) · \(Int(t * 100))%" : cur.2
        return (Setting(kelvin: k, brightness: b), label)
    }

    private func smooth(_ t: Double) -> Double { t * t * (3 - 2 * t) }

    // MARK: engine

    private func tick() {
        let goal: Setting
        if !enabled {
            goal = Setting(kelvin: ColorTemp.maxK, brightness: 1); phase = "Off"
        } else if manual {
            goal = Setting(kelvin: manualK, brightness: manualB); phase = "Manual"
        } else {
            let (s, p) = scheduled(at: Date()); goal = s; phase = p
        }
        target = goal
        let want = ColorTemp.rgb(goal.kelvin).scaled(goal.brightness)

        // Ease toward the goal so every change fades instead of snapping (~1s).
        let gap = current.distance(to: want)
        let next = gap < 0.002 ? want : current.lerp(to: want, 0.12)
        let changed = next != current
        current = next

        if !enabled && current == .white {
            if gamma.isTinting { gamma.restore() }
            return
        }
        // Re-assert every few seconds in case something else reset the ramps.
        if changed || Date().timeIntervalSince(lastApply) > 3 {
            gamma.apply(current)
            lastApply = Date()
        }
    }

    private func displaysChanged() {
        gamma.invalidate()
        lastApply = .distantPast
    }

    func shutdown() { gamma.restore() }

    // MARK: actions

    func nudge(kelvinFactor: Double = 1, brightnessDelta: Double = 0) {
        if !manual {
            manualK = target.kelvin; manualB = target.brightness; manual = true
        }
        enabled = true
        manualK = min(max(manualK * kelvinFactor, ColorTemp.minK), ColorTemp.maxK)
        manualB = min(max(manualB + brightnessDelta, 0.05), 1)
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Ember: launch at login failed: \(error)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
