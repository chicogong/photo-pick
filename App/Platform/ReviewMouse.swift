#if os(macOS)
import SwiftUI

/// Confined to the central canvas. Side cards and playback controls remain separate.
struct ReviewMouse: NSViewRepresentable {
    let model: LibraryModel
    var owner: HoldInput = .photo
    let token: UUID
    let canMark: Bool
    let enabled: Bool
    let perform: (ReviewAction, UUID) -> Void

    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ view: Surface, context: Context) {
        view.configure(self)
    }

    final class Surface: NSView {
        private var config: ReviewMouse?
        private var origin = NSPoint.zero
        private var press: ReviewPress?
        private var ownedPress = false
        private var armedAt = Double.infinity

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }

        func configure(_ next: ReviewMouse) {
            if config?.token != next.token || !next.enabled { press = nil }
            if config?.token != next.token || config?.canMark != next.canMark || config?.enabled != next.enabled {
                armedAt = ProcessInfo.processInfo.systemUptime
            }
            config = next
        }

        override func viewDidMoveToWindow() {
            disarm()
            NotificationCenter.default.removeObserver(self)
            if let window {
                NotificationCenter.default.addObserver(self, selector: #selector(disarm),
                    name: NSWindow.didResignKeyNotification, object: window)
            }
        }

        @objc private func disarm() {
            if let config, ownedPress { config.model.hold.cancel(config.owner) }
            ownedPress = false
            press = nil
        }

        private func accepts(_ event: NSEvent) -> Bool {
            config?.enabled == true && NSApp.isActive && window?.isKeyWindow == true &&
                window?.attachedSheet == nil && NSApp.modalWindow == nil &&
                event.modifierFlags.intersection([.command, .control, .option, .shift, .function]).isEmpty &&
                bounds.contains(convert(event.locationInWindow, from: nil))
        }

        private func down(_ event: NSEvent, secondary: Bool) {
            disarm()
            guard accepts(event), let config else { return }
            origin = event.locationInWindow
            press = ReviewPress(token: config.token, secondary: secondary,
                                canMark: config.canMark && event.timestamp >= armedAt,
                                start: event.timestamp)
            if !secondary && press?.canMark == true {
                ownedPress = config.model.hold.begin(config.owner, token: config.token, on: config.model)
            }
        }

        private func up(_ event: NSEvent, secondary: Bool) {
            defer { press = nil; ownedPress = false }
            if let config, ownedPress {
                if accepts(event), !secondary, hypot(event.locationInWindow.x - origin.x, event.locationInWindow.y - origin.y) <= 6 {
                    config.model.hold.release(config.owner, on: config.model)
                } else { config.model.hold.cancel(config.owner) }
                return
            }
            guard accepts(event), let config,
                  let action = press?.release(on: config.token, secondary: secondary, canMark: config.canMark,
                    time: event.timestamp, dx: event.locationInWindow.x - origin.x,
                    dy: event.locationInWindow.y - origin.y) else { return }
            config.perform(action, config.token)
        }

        override func mouseDown(with event: NSEvent) { down(event, secondary: false) }
        override func rightMouseDown(with event: NSEvent) { down(event, secondary: true) }
        override func mouseUp(with event: NSEvent) { up(event, secondary: false) }
        override func rightMouseUp(with event: NSEvent) { up(event, secondary: true) }
        override func mouseDragged(with event: NSEvent) {
            if hypot(event.locationInWindow.x - origin.x, event.locationInWindow.y - origin.y) > 6 {
                if let config, ownedPress {
                    config.model.hold.cancel(config.owner)
                    ownedPress = false
                }
                press?.dragged = true
            }
        }
        override func rightMouseDragged(with event: NSEvent) { mouseDragged(with: event) }
    }
}
#endif
