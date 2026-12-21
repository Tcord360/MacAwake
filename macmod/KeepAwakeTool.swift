// Keep Awake as a MacMod's plug-in. Built by macmod/build_module.sh.

import Cocoa
import SwiftUI

@MainActor
@objc(MMKeepAwakeTool)
final class KeepAwakeTool: NSObject, MacModPlugin {
    static let id = "keepawake"
    let toolID = KeepAwakeTool.id
    let title = "Keep Awake"
    let symbol = "cup.and.saucer"
    let blurb = "Stops your Mac from going to sleep for 30 minutes, an hour or until you turn it off."
    let canStopLive = true

    private let keepAwake = KeepAwake()

    func attach(host: MacModHost) { ModHost.host = host }

    // Keep Awake does nothing until a time is picked from the menu or Settings.
    func start() {}

    func stop() { keepAwake.turnOff() }

    var statusText: String { keepAwake.statusText }
    var needsAttention: Bool { false }

    func buildMenu(_ menu: NSMenu) {
        menu.addItem(ModMenu.disabled(keepAwake.statusText))
        menu.addItem(.separator())
        for (index, length) in AwakeLength.allCases.enumerated() {
            let item = ModMenu.item(length.menuTitle, target: self, action: #selector(pickLength(_:)))
            item.tag = index
            item.state = keepAwake.length == length ? .on : .off
            menu.addItem(item)
        }
        let off = ModMenu.item("Turn Off", target: self, action: #selector(turnOff))
        off.isEnabled = keepAwake.isOn
        menu.addItem(off)
        menu.addItem(.separator())
        let display = ModMenu.item("Keep Display On", target: self, action: #selector(toggleDisplay))
        display.state = keepAwake.keepDisplayOn ? .on : .off
        menu.addItem(display)
    }

    @objc private func pickLength(_ sender: NSMenuItem) {
        let all = AwakeLength.allCases
        guard all.indices.contains(sender.tag) else { return }
        keepAwake.turnOn(all[sender.tag])
    }

    @objc private func turnOff() { keepAwake.turnOff() }
    @objc private func toggleDisplay() { keepAwake.keepDisplayOn.toggle() }

    func makeSettingsController() -> NSViewController {
        NSHostingController(rootView: KeepAwakeSettingsView(keepAwake: keepAwake))
    }
}
