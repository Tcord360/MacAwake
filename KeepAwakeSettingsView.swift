// Settings page for Keep Awake: turn it on for a while, and choose whether the display stays on
// and whether a low battery turns it off.

import SwiftUI

struct KeepAwakeSettingsView: View {
    @ObservedObject var keepAwake: KeepAwake

    var body: some View {
        Form {
            Section {
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    LabeledContent("Status") {
                        VStack(alignment: .trailing) {
                            Text(keepAwake.statusText)
                            if let left = keepAwake.remainingText(at: context.date) {
                                Text(left).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                HStack {
                    ForEach(AwakeLength.allCases) { length in
                        Button(length.label) { keepAwake.turnOn(length) }
                    }
                    Spacer()
                    Button("Turn Off") { keepAwake.turnOff() }
                        .disabled(!keepAwake.isOn)
                }
                if !keepAwake.lastNote.isEmpty {
                    Text(keepAwake.lastNote).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("Keep the Mac awake")
            } footer: {
                Text("Picking a time again while it's on starts the clock over from now.")
            }

            Section {
                Toggle("Show a coffee mug in the menu bar", isOn: $keepAwake.showMenuBarIcon)
                Toggle("Keep the display on too", isOn: $keepAwake.keepDisplayOn)
                Toggle("Turn off when the battery runs low", isOn: $keepAwake.stopOnLowBattery)
                if keepAwake.stopOnLowBattery {
                    Picker("Battery below", selection: $keepAwake.lowBatteryPercent) {
                        ForEach([5, 10, 20, 30], id: \.self) { Text("\($0)%").tag($0) }
                    }
                }
            } header: {
                Text("Options")
            } footer: {
                Text("Click the mug to pick 15 minutes, 30 minutes, 1 hour or until turned off; it fills while your Mac is kept awake. With the display off, the screen still dims and locks as usual, but downloads, renders and other work keep running. Closing the lid of a laptop still puts it to sleep unless an external display is connected.")
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 460, minHeight: 360)
    }
}
