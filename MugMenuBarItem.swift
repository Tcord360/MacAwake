// The coffee mug in the menu bar: filled while the Mac is kept awake. Clicking it opens a small
// Liquid Glass menu for 15 minutes, 30 minutes, 1 hour or until turned off.
// Settings has a toggle to hide it.

import Cocoa
import Combine
import SwiftUI

@MainActor
final class MugMenuBarItem: NSObject {
    private let keepAwake: KeepAwake
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var observers: Set<AnyCancellable> = []
    /// True while the tool runs; the mug only shows then.
    private var active = false

    init(keepAwake: KeepAwake) {
        self.keepAwake = keepAwake
        super.init()
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(
            rootView: MugMenuView(keepAwake: keepAwake) { [weak self] in self?.popover.performClose(nil) })

        // @Published fires before the value changes, so read it on the next turn of the run loop.
        keepAwake.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
            .store(in: &observers)
    }

    func start() {
        active = true
        refresh()
    }

    func stop() {
        active = false
        refresh()
    }

    private func refresh() {
        let wanted = active && keepAwake.showMenuBarIcon
        if wanted, statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.target = self
            item.button?.action = #selector(togglePopover(_:))
            item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            statusItem = item
        } else if !wanted, let item = statusItem {
            popover.performClose(nil)
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
        guard let button = statusItem?.button else { return }
        let name = keepAwake.isOn ? "cup.and.saucer.fill" : "cup.and.saucer"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Keep Awake")
        image?.isTemplate = true
        button.image = image
        button.toolTip = "Keep Awake: \(keepAwake.statusText)"
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }
}

/// The small menu under the mug.
struct MugMenuView: View {
    @ObservedObject var keepAwake: KeepAwake
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: keepAwake.isOn ? "cup.and.saucer.fill" : "cup.and.saucer")
                    .font(.title3)
                    .foregroundStyle(keepAwake.isOn ? Color.orange : Color.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Keep Awake").font(.headline)
                    TimelineView(.periodic(from: .now, by: 15)) { context in
                        Text(keepAwake.remainingText(at: context.date) ?? keepAwake.statusText)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }

            HStack(spacing: 8) {
                ForEach([AwakeLength.fifteenMinutes, .thirtyMinutes, .oneHour]) { length in
                    choice(length.shortLabel, selected: keepAwake.length == length) { pick(length) }
                }
            }

            HStack(spacing: 8) {
                choice("Until Turned Off", selected: keepAwake.length == .untilTurnedOff) { pick(.untilTurnedOff) }
                choice("Turn Off", selected: false) {
                    keepAwake.turnOff()
                    close()
                }
                .disabled(!keepAwake.isOn)
            }
        }
        .padding(14)
        .frame(width: 270)
        .modifier(GlassBackground())
    }

    private func pick(_ length: AwakeLength) {
        keepAwake.turnOn(length)
        close()
    }

    private func choice(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        .modifier(GlassButton(selected: selected))
    }
}

/// Liquid Glass buttons on macOS 26, ordinary bordered ones before that.
private struct GlassButton: ViewModifier {
    let selected: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            if selected {
                content.buttonStyle(.glassProminent).tint(.orange)
            } else {
                content.buttonStyle(.glass)
            }
        } else if selected {
            content.buttonStyle(.borderedProminent).tint(.orange)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

/// On macOS 26 the popover itself is glass; the buttons sit in a shared glass container so they blend.
private struct GlassBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 8) { content }
        } else {
            content
        }
    }
}
