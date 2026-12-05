#if os(macOS)
import AppKit
import SwiftUI

struct ReviewKeyboard: NSViewRepresentable {
    let model: LibraryModel
    let token: UUID
    let ready: Bool
    let swipeEnabled: Bool
    var gridPull: (Double, Bool) -> Void = { _, _ in }

    func makeNSView(context: Context) -> Handler { Handler() }
    func updateNSView(_ view: Handler, context: Context) {
        if token != view.token || !ready || !model.canOperate { view.fn.cancel() }
        view.gridPull = gridPull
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
        var gridPull: (Double, Bool) -> Void = { _, _ in }
        private var gesture = PageGesture()
        private var wheel = WheelTurn()
        private var heldDCode: UInt16?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            NotificationCenter.default.removeObserver(self)
            cancelFn()
            guard let window else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(lostFocus), name: NSWindow.didResignKeyNotification, object: window)
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .otherMouseDown, .systemDefined, .scrollWheel]) { [weak self] event in
                let handled = MainActor.assumeIsolated { self?.handle(event) == true }
                return handled ? nil : event
            }
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil { lostFocus() }
            super.viewWillMove(toWindow: newWindow)
        }

        @objc private func lostFocus() {
            heldDCode = nil
            model?.hold.cancel()
            cancelFn()
        }

        private func cancelFn() {
            fn.cancel()
            if gesture.gridProgress > 0 { gridPull(0, true) }
            gesture = PageGesture()
        }

        private func scroll(_ event: NSEvent, token: UUID) -> Bool {
            guard swipeEnabled, event.window === window, bounds.contains(convert(event.locationInWindow, from: nil)),
                  event.momentumPhase.isEmpty, !event.phase.contains(.cancelled) else {
                cancelFn()
                return false
            }
            let sign = event.isDirectionInvertedFromDevice ? 1.0 : -1.0
            let x = Double(event.scrollingDeltaX) * sign
            let down = Double(event.scrollingDeltaY) * sign
            if event.hasPreciseScrollingDeltas && !event.phase.isEmpty {
                if event.phase.contains(.began) { gesture.begin(token) }
                let oldProgress = gesture.gridProgress
                let page = gesture.move(dx: x, dy: down, generation: token)
                if event.phase.contains(.ended) {
                    let action = gesture.end(generation: token) ?? page
                    gridPull(0, action == nil)
                    if let action { model?.perform(action, token: token) }
                } else {
                    if gesture.gridProgress != oldProgress { gridPull(gesture.gridProgress, false) }
                    if let page { model?.perform(page, token: token) }
                }
            } else if abs(down) > abs(x), let action = wheel.turn(down: down, time: event.timestamp) {
                model?.perform(action, token: token)
            }
            return true
        }

        private func handle(_ event: NSEvent) -> Bool {
            // A release must be handled even during the previous PhotoKit write.
            if let model, event.type == .keyUp, event.keyCode == heldDCode {
                heldDCode = nil
                if NSApp.isActive, window?.isKeyWindow == true,
                   window?.attachedSheet == nil, NSApp.modalWindow == nil {
                    model.hold.release(.keyboard, on: model)
                } else { model.hold.cancel(.keyboard) }
                return true
            }
            if event.type == .keyDown && event.keyCode == heldDCode && event.isARepeat { return true }
            if event.type == .keyDown || event.type == .flagsChanged || event.type == .leftMouseDown ||
                event.type == .rightMouseDown || event.type == .scrollWheel { model?.hold.cancel() }
            if event.type == .leftMouseDown, let window, event.window === window,
               bounds.contains(convert(event.locationInWindow, from: nil)) {
                // Clicking to leave the search field must not also mark the photo.
                let editing = window.firstResponder is NSTextView || window.firstResponder is NSTextField
                window.makeFirstResponder(nil)
                if editing { cancelFn(); return true }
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
            case "k": if ready && !event.isARepeat && model.isPendingView { model.removeCurrent(token: token) }
            case "t": if !event.isARepeat { model.toggleTemporary(token: token) }
            case "d":
                if ready && !event.isARepeat {
                    if model.hold.begin(.keyboard, token: token, on: model) { heldDCode = event.keyCode }
                    else { model.perform(.mark, token: token) }
                }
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
