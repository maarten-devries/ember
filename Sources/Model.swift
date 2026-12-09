import AppKit
import Combine
import Foundation
import ServiceManagement

@MainActor
final class Model: ObservableObject {
    private let d = UserDefaults.standard
    private let gamma = GammaController()

    // MARK: persisted settings
    /// Master switch: when false Ember never tints.
    @Published var enabled: Bool { didSet { d.set(enabled, forKey: "enabled") } }
    /// How red the screen goes while on, as a colour temperature (6500K neutral … 500K pure red).
    @Published var kelvin: Double { didSet { d.set(kelvin, forKey: "kelvin") } }
    /// Minutes after midnight when the tint comes on and goes off.
    @Published var onMin: Int { didSet { d.set(onMin, forKey: "onMin") } }
    @Published var offMin: Int { didSet { d.set(offMin, forKey: "offMin") } }

    // MARK: live state
    @Published private(set) var current = RGB.white      // what is on screen right now
    @Published private(set) var isOn = false              // the schedule says tint now
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled

    private var lastApply = Date.distantPast
    private var timer: Timer?

    init() {
        d.register(defaults: ["enabled": true, "kelvin": 1200.0, "onMin": 18 * 60, "offMin": 7 * 60])
        enabled = d.bool(forKey: "enabled")
        kelvin = d.double(forKey: "kelvin")
        onMin = d.integer(forKey: "onMin")
        offMin = d.integer(forKey: "offMin")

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

    /// True between `onMin` and `offMin`, wrapping round midnight.
    func scheduledOn(at date: Date) -> Bool {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let now = c.hour! * 60 + c.minute!
        if onMin == offMin { return true }
        return onMin < offMin ? (now >= onMin && now < offMin) : (now >= onMin || now < offMin)
    }

    // MARK: engine

    private func tick() {
        isOn = enabled && scheduledOn(at: Date())
        let want = isOn ? ColorTemp.rgb(kelvin) : .white

        // Ease toward the goal so every change fades instead of snapping (~1s).
        let gap = current.distance(to: want)
        let next = gap < 0.002 ? want : current.lerp(to: want, 0.12)
        let changed = next != current
        current = next

        if current == .white {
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

    /// Redder (factor < 1) or less red (factor > 1).
    func nudge(kelvinFactor: Double) {
        kelvin = min(max(kelvin * kelvinFactor, ColorTemp.minK), ColorTemp.maxK).rounded()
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
