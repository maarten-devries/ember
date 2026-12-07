import CoreGraphics
import Foundation

/// RGB multipliers in 0...1.
struct RGB: Equatable {
    var r: Double, g: Double, b: Double
    static let white = RGB(r: 1, g: 1, b: 1)

    func lerp(to o: RGB, _ t: Double) -> RGB {
        RGB(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t)
    }
    func scaled(_ s: Double) -> RGB { RGB(r: r * s, g: g * s, b: b * s) }
    func distance(to o: RGB) -> Double { max(abs(r - o.r), abs(g - o.g), abs(b - o.b)) }
}

enum ColorTemp {
    static let minK = 500.0
    static let maxK = 6500.0

    /// Tanner Helland's black-body approximation (valid ~1000K–40000K), 0...1 per channel.
    private static func helland(_ kelvin: Double) -> RGB {
        let t = kelvin / 100
        let r: Double = t <= 66 ? 255 : 329.698727446 * pow(t - 60, -0.1332047592)
        let g: Double = t <= 66 ? 99.4708025861 * log(t) - 161.1195681661
                                : 288.1221695283 * pow(t - 60, -0.0755148492)
        let b: Double = t >= 66 ? 255 : (t <= 19 ? 0 : 138.5177312231 * log(t - 10) - 305.0447927307)
        func c(_ v: Double) -> Double { min(max(v, 0), 255) / 255 }
        return RGB(r: c(r), g: c(g), b: c(b))
    }

    private static let neutral = helland(maxK)

    /// Colour multipliers for a temperature. 6500K is neutral white.
    /// Below 1000K (past where f.lux stops) green fades out linearly until 500K is pure red.
    static func rgb(_ kelvin: Double) -> RGB {
        let k = min(max(kelvin, minK), maxK)
        if k < 1000 {
            let edge = rgb(1000)
            let t = (k - minK) / (1000 - minK)        // 0 at 500K, 1 at 1000K
            return RGB(r: 1, g: edge.g * t, b: 0)
        }
        let h = helland(k)
        return RGB(r: min(1, h.r / neutral.r), g: min(1, h.g / neutral.g), b: min(1, h.b / neutral.b))
    }

    /// Interpolate temperatures in mired space so ramps look perceptually even.
    static func lerpK(_ a: Double, _ b: Double, _ t: Double) -> Double {
        let ma = 1e6 / a, mb = 1e6 / b
        return 1e6 / (ma + (mb - ma) * t)
    }
}

/// Drives the display gamma ramps, multiplying on top of each display's own ColorSync calibration.
final class GammaController {
    private struct Base { var r: [CGGammaValue], g: [CGGammaValue], b: [CGGammaValue] }
    private var bases: [CGDirectDisplayID: Base] = [:]
    private(set) var isTinting = false

    init() {
        CGDisplayRegisterReconfigurationCallback({ _, flags, _ in
            if flags.contains(.beginConfigurationFlag) { return }
            NotificationCenter.default.post(name: GammaController.displaysChanged, object: nil)
        }, nil)
    }

    static let displaysChanged = Notification.Name("EmberDisplaysChanged")

    /// Forget cached calibration so it is re-read (after display changes or wake).
    func invalidate() {
        CGDisplayRestoreColorSyncSettings()
        bases.removeAll()
    }

    private func activeDisplays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)
        return Array(ids.prefix(Int(count)))
    }

    private func base(for d: CGDirectDisplayID) -> Base {
        if let b = bases[d] { return b }
        let cap = CGDisplayGammaTableCapacity(d)
        let n = cap > 0 ? Int(cap) : 256
        var r = [CGGammaValue](repeating: 0, count: n), g = r, b = r
        var got: UInt32 = 0
        if isTinting { CGDisplayRestoreColorSyncSettings() }
        let ok = CGGetDisplayTransferByTable(d, UInt32(n), &r, &g, &b, &got) == .success && got > 1
        let base: Base
        if ok {
            let m = Int(got)
            base = Base(r: Array(r.prefix(m)), g: Array(g.prefix(m)), b: Array(b.prefix(m)))
        } else {
            let ramp = (0..<256).map { CGGammaValue(Double($0) / 255) }
            base = Base(r: ramp, g: ramp, b: ramp)
        }
        bases[d] = base
        return base
    }

    func apply(_ c: RGB) {
        for d in activeDisplays() {
            let base = base(for: d)
            let r = base.r.map { $0 * CGGammaValue(c.r) }
            let g = base.g.map { $0 * CGGammaValue(c.g) }
            let b = base.b.map { $0 * CGGammaValue(c.b) }
            CGSetDisplayTransferByTable(d, UInt32(r.count), r, g, b)
        }
        isTinting = true
    }

    func restore() {
        CGDisplayRestoreColorSyncSettings()
        isTinting = false
    }
}
