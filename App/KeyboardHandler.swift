#if os(macOS)
import AppKit
import SwiftUI

struct ReviewKeyboard: NSViewRepresentable {
    let model: LibraryModel
    let token: UUID
    let ready: Bool

    func makeNSView(context: Context) -> Handler { Handler() }
    func updateNSView(_ view: Handler, context: Context) {
        if token != view.token || !ready || !model.canOperate { view.fn.cancel() }
        view.token = token
        view.ready = ready
        view.model = model
    }

    final class Handler: NSView {
        weak var model: LibraryModel?
        var token: UUID?
        var ready = false
        var fn = FnTap()
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            NotificationCenter.default.removeObserver(self)
            fn.cancel()
            guard let window else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(cancelFn), name: NSWindow.didResignKeyNotification, object: window)
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .systemDefined]) { [weak self] event in
                let handled = MainActor.assumeIsolated { self?.handle(event) == true }
                return handled ? nil : event
            }
        }

        @objc private func cancelFn() { fn.cancel() }

        private func handle(_ event: NSEvent) -> Bool {
            guard let model, model.canOperate, model.media.visible, let token, token == model.media.generation,
                  NSApp.isActive, let window, window.isKeyWindow, NSApp.modalWindow == nil, window.attachedSheet == nil,
                  !(window.firstResponder is NSTextView), !(window.firstResponder is NSTextField) else {
                fn.cancel()
                return false
            }
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if event.type == .flagsChanged && event.keyCode == 63 && ready && !model.isPendingView {
                if event.modifierFlags.contains(.function) {
                    fn.down(at: event.timestamp, otherModifiers: !mods.isEmpty)
                } else if fn.up(at: event.timestamp, otherModifiers: !mods.isEmpty) {
                    model.perform(.mark, token: token)
                    return true
                }
                return false
            }
            fn.cancel()
            guard event.type == .keyDown else { return false }
            // Arrow keys themselves carry the function flag on some keyboards.
            if event.keyCode == 123, mods.isEmpty {
                if !event.isARepeat { model.perform(.previous, token: token) }
                return true
            }
            guard !event.modifierFlags.contains(.function) else { return false }
            let key = event.charactersIgnoringModifiers?.lowercased()
            if mods == .command && key == "z" {
                if !event.isARepeat { model.perform(.undo, token: token) }
                return true
            }
            guard mods.isEmpty else { return false }
            switch key {
            case "d": if ready && !event.isARepeat { model.perform(.mark, token: token) }
            case " ": if !event.isARepeat { model.perform(.keep, token: token) }
            case "p": if !event.isARepeat { model.media.togglePlayback() }
            case "m": if !event.isARepeat && model.media.player != nil { model.media.toggleMute() }
            default: return false
            }
            return true
        }
    }
}
#endif
