#if os(macOS)
import AppKit
import SwiftUI

struct ReviewKeyboard: NSViewRepresentable {
    let model: LibraryModel
    let token: UUID
    let ready: Bool
    let swipeEnabled: Bool

    func makeNSView(context: Context) -> Handler { Handler() }
    func updateNSView(_ view: Handler, context: Context) {
        if token != view.token || !ready || !model.canOperate { view.fn.cancel() }
        view.token = token
        view.ready = ready
        view.swipeEnabled = swipeEnabled
        view.model = model
    }

    final class Handler: NSView {
        weak var model: LibraryModel?
        var token: UUID?
        var ready = false
        var fn = FnTap()
        var swipeEnabled = false
        private var gesture = PageGesture()
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            NotificationCenter.default.removeObserver(self)
            fn.cancel()
            guard let window else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(cancelFn), name: NSWindow.didResignKeyNotification, object: window)
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .systemDefined, .scrollWheel]) { [weak self] event in
                let handled = MainActor.assumeIsolated { self?.handle(event) == true }
                return handled ? nil : event
            }
        }

        @objc private func cancelFn() {
            fn.cancel()
            gesture = PageGesture()
        }

        private func scroll(_ event: NSEvent, token: UUID) -> Bool {
            guard swipeEnabled, event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty,
                  !event.phase.isEmpty, !event.phase.contains(.cancelled),
                  event.window === window, bounds.contains(convert(event.locationInWindow, from: nil)) else {
                gesture = PageGesture()
                return false
            }
            if event.phase.contains(.began) { gesture.begin(token) }
            // Keep the finger direction consistent with dragging, independent of Natural Scrolling.
            let sign = event.isDirectionInvertedFromDevice ? 1.0 : -1.0
            gesture.move(dx: Double(event.scrollingDeltaX) * sign, dy: Double(event.scrollingDeltaY))
            if event.phase.contains(.ended), let action = gesture.finish(token) {
                model?.perform(action, token: token)
            }
            return true
        }

        private func handle(_ event: NSEvent) -> Bool {
            if event.type == .leftMouseDown, let window, event.window === window,
               bounds.contains(convert(event.locationInWindow, from: nil)) {
                window.makeFirstResponder(nil)
            }
            guard let model, model.canOperate, model.media.visible, let token, token == model.media.generation,
                  NSApp.isActive, let window, window.isKeyWindow, NSApp.modalWindow == nil, window.attachedSheet == nil,
                  !(window.firstResponder is NSTextView), !(window.firstResponder is NSTextField) else {
                cancelFn()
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
            if event.type == .scrollWheel, mods.isEmpty { return scroll(event, token: token) }
            guard event.type == .keyDown else { return false }
            // Arrow keys themselves carry the function flag on some keyboards.
            if mods.isEmpty, let action = ReviewAction.arrow(keyCode: event.keyCode) {
                if !event.isARepeat { model.perform(action, token: token) }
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
