// Keep Awake: stops the Mac from going to sleep for 15 or 30 minutes, an hour or until turned off.
// It holds a macOS power assertion (the same thing `caffeinate` does) and lets go of it when
// the time is up, when it's turned off, or when the battery runs low.

import Cocoa
import IOKit.pwr_mgt
import IOKit.ps

enum KeepAwakePrefs {
    static let store = UserDefaults(suiteName: "com.tcord360.macmods.keepawake") ?? .standard

    static var keepDisplayOn: Bool {
        get { store.object(forKey: "keepDisplayOn") as? Bool ?? true }
        set { store.set(newValue, forKey: "keepDisplayOn") }
    }
    static var stopOnLowBattery: Bool {
        get { store.object(forKey: "stopOnLowBattery") as? Bool ?? true }
        set { store.set(newValue, forKey: "stopOnLowBattery") }
    }
    static var showMenuBarIcon: Bool {
        get { store.object(forKey: "showMenuBarIcon") as? Bool ?? true }
        set { store.set(newValue, forKey: "showMenuBarIcon") }
    }
    static var lowBatteryPercent: Int {
        get { store.object(forKey: "lowBatteryPercent") as? Int ?? 10 }
        set { store.set(newValue, forKey: "lowBatteryPercent") }
    }
}

/// How long to stay awake.
enum AwakeLength: String, CaseIterable, Identifiable {
    case fifteenMinutes, thirtyMinutes, oneHour, untilTurnedOff

    var id: String { rawValue }

    /// nil means until turned off.
    var seconds: TimeInterval? {
        switch self {
        case .fifteenMinutes: return 15 * 60
        case .thirtyMinutes: return 30 * 60
        case .oneHour: return 60 * 60
        case .untilTurnedOff: return nil
        }
    }

    var label: String {
        switch self {
        case .fifteenMinutes: return "15 Minutes"
        case .thirtyMinutes: return "30 Minutes"
        case .oneHour: return "1 Hour"
        case .untilTurnedOff: return "Until Turned Off"
        }
    }

    /// For the small menu under the mug: "15 min", "30 min", "1 hour".
    var shortLabel: String {
        switch self {
        case .fifteenMinutes: return "15 min"
        case .thirtyMinutes: return "30 min"
        case .oneHour: return "1 hour"
        case .untilTurnedOff: return "Until Turned Off"
        }
    }

    var menuTitle: String {
        switch self {
        case .fifteenMinutes: return "Keep Awake for 15 Minutes"
        case .thirtyMinutes: return "Keep Awake for 30 Minutes"
        case .oneHour: return "Keep Awake for 1 Hour"
        case .untilTurnedOff: return "Keep Awake Until Turned Off"
        }
    }
}

@MainActor
final class KeepAwake: NSObject, ObservableObject {
    /// The length picked last; nil while off.
    @Published private(set) var length: AwakeLength?
    /// When keeping awake ends; nil while off or when it runs until turned off.
    @Published private(set) var endDate: Date?
    /// Why it last turned itself off, shown in Settings.
    @Published private(set) var lastNote = ""

    @Published var keepDisplayOn: Bool = KeepAwakePrefs.keepDisplayOn {
        didSet {
            KeepAwakePrefs.keepDisplayOn = keepDisplayOn
            if isOn { holdAssertion() }
        }
    }
    /// The coffee mug in the menu bar.
    @Published var showMenuBarIcon: Bool = KeepAwakePrefs.showMenuBarIcon {
        didSet { KeepAwakePrefs.showMenuBarIcon = showMenuBarIcon }
    }
    @Published var stopOnLowBattery: Bool = KeepAwakePrefs.stopOnLowBattery {
        didSet { KeepAwakePrefs.stopOnLowBattery = stopOnLowBattery; checkBattery() }
    }
    @Published var lowBatteryPercent: Int = KeepAwakePrefs.lowBatteryPercent {
        didSet { KeepAwakePrefs.lowBatteryPercent = lowBatteryPercent; checkBattery() }
    }

    var isOn: Bool { length != nil }

    private var assertionID: IOPMAssertionID = 0
    private var hasAssertion = false
    private var endTimer: Timer?
    private var batteryTimer: Timer?

    override init() {
        super.init()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
    }

    // MARK: Turning on and off

    /// Keeps the Mac awake for `length`, counted from now (picking it again restarts the clock).
    func turnOn(_ length: AwakeLength) {
        if stopOnLowBattery, let level = Self.batteryLevelOnBattery(), level < lowBatteryPercent {
            lastNote = "Not turned on: the battery is at \(level)%."
            return
        }
        self.length = length
        endDate = length.seconds.map { Date().addingTimeInterval($0) }
        lastNote = ""
        holdAssertion()

        endTimer?.invalidate()
        endTimer = nil
        if let endDate {
            let t = Timer(fireAt: endDate, interval: 0, target: self, selector: #selector(timeUp),
                          userInfo: nil, repeats: false)
            t.tolerance = 1
            RunLoop.main.add(t, forMode: .common)
            endTimer = t
        }
        if batteryTimer == nil {
            let t = Timer(timeInterval: 60, target: self, selector: #selector(batteryTick),
                          userInfo: nil, repeats: true)
            t.tolerance = 10
            RunLoop.main.add(t, forMode: .common)
            batteryTimer = t
        }
    }

    func turnOff(note: String = "") {
        endTimer?.invalidate()
        endTimer = nil
        batteryTimer?.invalidate()
        batteryTimer = nil
        releaseAssertion()
        length = nil
        endDate = nil
        lastNote = note
    }

    @objc private func timeUp() {
        turnOff(note: "Turned off at \(Self.timeFormatter.string(from: Date())) when the time was up.")
    }

    /// A sleeping Mac doesn't fire timers on time, so check again after waking up.
    @objc private func didWake() {
        if let endDate, endDate <= Date() { timeUp() }
    }

    @objc private func batteryTick() { checkBattery() }

    private func checkBattery() {
        guard isOn, stopOnLowBattery, let level = Self.batteryLevelOnBattery(),
              level < lowBatteryPercent else { return }
        turnOff(note: "Turned off at \(Self.timeFormatter.string(from: Date())): the battery dropped to \(level)%.")
    }

    // MARK: Power assertion

    private func holdAssertion() {
        releaseAssertion()
        // Keeping the display awake also keeps the system awake; the system-only type lets
        // the display sleep as usual while downloads, renders and the like keep running.
        let type = keepDisplayOn ? "PreventUserIdleDisplaySleep" : "PreventUserIdleSystemSleep"
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(type as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "MacMod's Keep Awake" as CFString, &id)
        if result == kIOReturnSuccess {
            assertionID = id
            hasAssertion = true
        } else {
            lastNote = "macOS refused to stay awake (error \(result))."
        }
    }

    private func releaseAssertion() {
        guard hasAssertion else { return }
        IOPMAssertionRelease(assertionID)
        hasAssertion = false
        assertionID = 0
    }

    // MARK: Status

    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f
    }()

    var statusText: String {
        guard isOn else { return "Off" }
        guard let endDate else { return "Awake until turned off" }
        return "Awake until \(Self.timeFormatter.string(from: endDate))"
    }

    /// "23 min left", for Settings.
    func remainingText(at now: Date = Date()) -> String? {
        guard let endDate else { return nil }
        let minutes = Int((endDate.timeIntervalSince(now) / 60).rounded(.up))
        if minutes <= 1 { return "Less than a minute left" }
        if minutes < 60 { return "\(minutes) min left" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h) h left" : "\(h) h \(m) min left"
    }

    /// The battery percentage when the Mac runs on battery; nil on power or without a battery.
    static func batteryLevelOnBattery() -> Int? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  desc[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue,
                  let current = desc[kIOPSCurrentCapacityKey] as? Int,
                  let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            return current * 100 / max
        }
        return nil
    }
}
