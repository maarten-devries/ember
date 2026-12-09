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
        HotKeys.register(kVK_RightArrow, id: 2) { m.nudge(kelvinFactor: 0.88) }
        HotKeys.register(kVK_LeftArrow, id: 3) { m.nudge(kelvinFactor: 1 / 0.88) }
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(model: model)
                .onAppear { delegate.model = model }
        } label: {
            Image(systemName: model.isOn ? "flame.fill" : "flame")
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
            VStack(alignment: .leading, spacing: 10) {
                RednessSlider(kelvin: $model.kelvin)
                HStack {
                    TimeField(title: "On at", minutes: $model.onMin)
                    Spacer()
                    TimeField(title: "Off at", minutes: $model.offMin)
                }
            }
            .disabled(!model.enabled)
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 300)
        .onAppear { model.launchAtLogin = model.launchAtLogin }
    }

    private var swatch: Color {
        let c = ColorTemp.rgb(model.kelvin)
        return Color(red: c.r, green: c.g, blue: c.b)
    }

    private var status: String {
        if !model.enabled { return "Off" }
        return model.isOn ? "On until \(TimeField.label(model.offMin))" : "Off until \(TimeField.label(model.onMin))"
    }

    private var header: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8)
                .fill(swatch)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.secondary.opacity(0.4)))
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text("Ember").font(.headline)
                Text(status).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            Toggle("", isOn: $model.enabled).toggleStyle(.switch).labelsHidden()
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("⌃⌥⌘ E on/off · ←/→ less/more red")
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

struct RednessSlider: View {
    @Binding var kelvin: Double
    var body: some View {
        HStack {
            Image(systemName: "flame").frame(width: 16)
            // Left is neutral, right is pure red; linear in mired so the red end has room.
            Slider(value: Binding(get: { 1e6 / kelvin }, set: { kelvin = (1e6 / $0).rounded() }),
                   in: (1e6 / ColorTemp.maxK)...(1e6 / ColorTemp.minK))
                .tint(Color(red: 1, green: 0.3, blue: 0.1))
        }
    }
}

struct TimeField: View {
    let title: String
    @Binding var minutes: Int

    static func label(_ minutes: Int) -> String {
        let date = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    private var time: Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date() },
            set: {
                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                minutes = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            })
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            DatePicker("", selection: time, displayedComponents: .hourAndMinute)
                .labelsHidden().datePickerStyle(.field).frame(width: 80)
        }
    }
}
