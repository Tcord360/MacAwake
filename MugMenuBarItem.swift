// The coffee mug in the menu bar: filled while the Mac is kept awake. Clicking it opens a small
// Liquid Glass menu right under it for 15 minutes, 30 minutes, 1 hour or until turned off.
// Settings has a toggle to hide it.

import Cocoa
import Combine
import SwiftUI

@MainActor
final class MugMenuBarItem: NSObject {
    private let keepAwake: KeepAwake
    private var statusItem: NSStatusItem?
    private var panel: MugPanel?
    private var clickMonitor: Any?
    private var keyMonitor: Any?
    /// When a mouse-down outside the menu last closed it. The mug's own click can arrive as such a
    /// mouse-down (on macOS 26 it can reach the click monitors before the mug), and its mouse-up
    /// must then not open the menu again.
    private var closedByClickAt: Date?
    private var observers: Set<AnyCancellable> = []
    /// True while the tool runs; the mug only shows then.
    private var active = false

    init(keepAwake: KeepAwake) {
        self.keepAwake = keepAwake
        super.init()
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
            item.button?.action = #selector(toggleMenu(_:))
            item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            statusItem = item
        } else if !wanted, let item = statusItem {
            closeMenu()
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

    @objc private func toggleMenu(_ sender: NSStatusBarButton) {
        if panel != nil {
            closeMenu()
        } else if let closed = closedByClickAt, Date().timeIntervalSince(closed) < 0.5 {
            // This click already closed the menu on its way down; leave it closed.
            closedByClickAt = nil
        } else {
            openMenu(under: sender)
        }
    }

    /// True when the mouse is on the mug in the menu bar.
    private func mouseIsOnMug() -> Bool {
        guard let button = statusItem?.button, let window = button.window else { return false }
        let mug = window.convertToScreen(button.convert(button.bounds, to: nil))
        return mug.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
    }

    /// A click outside the menu closes it, like a menu. A click on the mug is left to toggleMenu.
    private func closeForClick() {
        if mouseIsOnMug() { return }
        closeMenu()
        closedByClickAt = Date()
    }

    /// Opens the menu in a panel of its own, right under the mug. The panel doesn't activate
    /// MacMod's, so its other windows (Settings) stay where they are.
    private func openMenu(under button: NSStatusBarButton) {
        guard let buttonWindow = button.window else { return }
        let host = NSHostingView(rootView: MugMenuView(keepAwake: keepAwake) { [weak self] in self?.closeMenu() })
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)

        let mug = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = (buttonWindow.screen ?? NSScreen.main)?.visibleFrame ?? mug
        var x = mug.midX - size.width / 2
        x = min(max(x, screen.minX + 6), screen.maxX - size.width - 6)
        let y = mug.minY - size.height - 6

        let panel = MugPanel(contentRect: NSRect(x: x, y: y, width: size.width, height: size.height),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        panel.orderFrontRegardless()
        panel.makeKey()
        self.panel = panel
        closedByClickAt = nil
        button.highlight(true)

        // Clicks in other apps close it, like a menu. Clicks on the mug go to toggleMenu instead.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeForClick() }
        }
        // Escape, or a click in another MacMod's window (not the menu, not the mug), closes it too.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return event }
                if event.type == .keyDown {
                    guard event.keyCode == 53 else { return event }  // Escape
                    self.closeMenu()
                    return nil
                }
                if event.window !== self.panel && event.window !== self.statusItem?.button?.window {
                    self.closeForClick()
                }
                return event
            }
        }
    }

    private func closeMenu() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        clickMonitor = nil
        keyMonitor = nil
        panel?.orderOut(nil)
        panel = nil
        statusItem?.button?.highlight(false)
    }
}

/// A borderless panel that can still take clicks and the Escape key without activating MacMod's.
private final class MugPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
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

/// A Liquid Glass card on macOS 26, a blurred material card before that.
private struct GlassBackground: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 8) { content }
                .glassEffect(.regular, in: shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.12)))
        }
    }
}
