import AppKit
import Carbon.HIToolbox
import SwiftUI

// MARK: - Global hotkeys (Carbon; no Accessibility permission needed)

enum HotKeys {
    nonisolated(unsafe) static var actions: [UInt32: () -> Void] = [:]
    nonisolated(unsafe) static var refs: [EventHotKeyRef?] = []

    static func install() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let action = HotKeys.actions[id.id]
            DispatchQueue.main.async { action?() }
            return noErr
        }, 1, &spec, nil, nil)
    }

    static func register(_ keyCode: Int, id: UInt32, _ action: @escaping () -> Void) {
        actions[id] = action
        var ref: EventHotKeyRef?
        let mods = UInt32(cmdKey | optionKey | controlKey)
        RegisterEventHotKey(UInt32(keyCode), mods, EventHotKeyID(signature: OSType(0x454D_4252), id: id),
                            GetApplicationEventTarget(), 0, &ref)
        refs.append(ref)
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: Model?
    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { model?.shutdown() }
    }
}

@main
struct EmberApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model: Model

    init() {
        let m = Model()
        _model = StateObject(wrappedValue: m)
        HotKeys.install()
        HotKeys.register(kVK_ANSI_E, id: 1) { m.enabled.toggle() }
        HotKeys.register(kVK_LeftArrow, id: 2) { m.nudge(kelvinFactor: 0.88) }
        HotKeys.register(kVK_RightArrow, id: 3) { m.nudge(kelvinFactor: 1 / 0.88) }
        HotKeys.register(kVK_DownArrow, id: 4) { m.nudge(brightnessDelta: -0.05) }
        HotKeys.register(kVK_UpArrow, id: 5) { m.nudge(brightnessDelta: 0.05) }
        HotKeys.register(kVK_ANSI_S, id: 6) { m.manual = false; m.enabled = true }
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(model: model)
                .onAppear { delegate.model = model }
        } label: {
            Image(systemName: model.enabled ? "flame.fill" : "flame")
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - UI

struct PanelView: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Picker("", selection: $model.manual) {
                Text("Schedule").tag(false)
                Text("Manual").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(!model.enabled)

            if model.manual { manualSection } else { scheduleSection }

            Divider()
            footer
        }
        .padding(16)
        .frame(width: 340)
        .onAppear { model.launchAtLogin = model.launchAtLogin }
    }

    private var swatch: Color {
        Color(red: model.current.r, green: model.current.g, blue: model.current.b)
    }

    private var header: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8)
                .fill(swatch)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.secondary.opacity(0.4)))
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text("Ember").font(.headline)
                Text(model.enabled
                     ? "\(Int(model.target.kelvin.rounded()))K · \(Int((model.target.brightness * 100).rounded()))% · \(model.phase)"
                     : "Off")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            Toggle("", isOn: $model.enabled).toggleStyle(.switch).labelsHidden()
        }
    }

    private var manualSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            TempSlider(kelvin: $model.manualK)
            DimSlider(value: $model.manualB)
            HStack {
                preset("Daylight", 6500, 1)
                preset("Halogen", 3400, 1)
                preset("Candle", 1900, 0.9)
            }
            HStack {
                preset("Ember", 1200, 0.75)
                preset("Deep red", 500, 0.6)
                preset("Cave", 500, 0.25)
            }
        }
        .disabled(!model.enabled)
    }

    private func preset(_ name: String, _ k: Double, _ b: Double) -> some View {
        Button(name) { model.manualK = k; model.manualB = b }
            .buttonStyle(.bordered).controlSize(.small).frame(maxWidth: .infinity)
    }

    private var scheduleSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PhaseRow(title: "Day", icon: "sun.max", minutes: $model.wakeMin, kelvin: $model.dayK, brightness: $model.dayB)
            PhaseRow(title: "Evening", icon: "sunset", minutes: $model.eveningMin, kelvin: $model.eveK, brightness: $model.eveB)
            PhaseRow(title: "Late night", icon: "moon.stars", minutes: $model.bedMin, kelvin: $model.nightK, brightness: $model.nightB)
            HStack {
                Text("Fade over").font(.caption)
                Slider(value: $model.transitionMin, in: 0...120, step: 5)
                Text("\(Int(model.transitionMin)) min").font(.caption).monospacedDigit().frame(width: 48, alignment: .trailing)
            }
        }
        .disabled(!model.enabled)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("⌃⌥⌘ E on/off · ←/→ warmer/cooler · ↓/↑ dimmer/brighter · S back to schedule")
                .font(.caption2).foregroundStyle(.secondary)
            HStack {
                Toggle("Launch at login", isOn: Binding(get: { model.launchAtLogin },
                                                        set: { model.setLaunchAtLogin($0) }))
                    .toggleStyle(.checkbox).font(.caption)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.controlSize(.small)
            }
        }
    }
}

struct TempSlider: View {
    @Binding var kelvin: Double
    var body: some View {
        HStack {
            Image(systemName: "thermometer.medium").frame(width: 16)
            // Slider runs warm (left) → cool (right), linear in mired so the warm end has room.
            Slider(value: Binding(get: { -1e6 / kelvin }, set: { kelvin = (-1e6 / $0).rounded() }),
                   in: (-1e6 / ColorTemp.minK)...(-1e6 / ColorTemp.maxK))
                .tint(Color(red: 1, green: 0.45, blue: 0.1))
            Text("\(Int(kelvin))K").font(.caption).monospacedDigit().frame(width: 48, alignment: .trailing)
        }
    }
}

struct DimSlider: View {
    @Binding var value: Double
    var body: some View {
        HStack {
            Image(systemName: "sun.min").frame(width: 16)
            Slider(value: $value, in: 0.05...1)
            Text("\(Int((value * 100).rounded()))%").font(.caption).monospacedDigit().frame(width: 48, alignment: .trailing)
        }
    }
}

struct PhaseRow: View {
    let title: String, icon: String
    @Binding var minutes: Int
    @Binding var kelvin: Double
    @Binding var brightness: Double

    private var time: Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date() },
            set: {
                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                minutes = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(title, systemImage: icon).font(.subheadline.weight(.medium))
                Spacer()
                Text("from").font(.caption).foregroundStyle(.secondary)
                DatePicker("", selection: time, displayedComponents: .hourAndMinute)
                    .labelsHidden().datePickerStyle(.field).frame(width: 80)
            }
            TempSlider(kelvin: $kelvin)
            DimSlider(value: $brightness)
        }
    }
}
