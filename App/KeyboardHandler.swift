#if os(macOS)
import AppKit
import SwiftUI

@MainActor final class KeyboardHandler {
    private var monitor: Any?
    private var fn = FnTap()
    func install(model: LibraryModel) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown]) { [weak self, weak model] event in
            guard let self, let model else { return event }
            // Local events are dispatched by AppKit on the main thread.
            return MainActor.assumeIsolated { self.handle(event, model: model) }
        }
    }
    func remove() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil; fn.cancel() }
    private func handle(_ e: NSEvent, model: LibraryModel) -> NSEvent? {
        guard NSApp.isActive, let window = NSApp.keyWindow, window.attachedSheet == nil, model.error == nil, model.current != nil, model.canOperate,
              !(window.firstResponder is NSTextView), !(window.firstResponder is NSTextField) else { fn.cancel(); return e }
        let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
        if e.type == .flagsChanged {
            guard e.keyCode == 63 else { fn.cancel(); return e }
            if e.modifierFlags.contains(.function) { fn.down(at: e.timestamp, otherModifiers: !mods.isEmpty) }
            else if fn.up(at: e.timestamp, otherModifiers: !mods.isEmpty) { if model.canMark { model.requestMark() }; return nil }
            return e
        }
        fn.cancel()
        guard e.type == .keyDown else { return e }
        if mods == .command && e.charactersIgnoringModifiers == "z" { if !e.isARepeat { Task { await model.undo() } }; return nil }
        guard mods.isEmpty, !e.modifierFlags.contains(.function) else { return e }
        switch e.keyCode {
        case 2, 51: if !e.isARepeat && model.canMark { model.requestMark() }; return nil // D, Delete
        case 49: if !e.isARepeat { model.next() }; return nil
        case 123: if !e.isARepeat { model.previous() }; return nil
        case 35: if !e.isARepeat { model.togglePlayback() }; return nil // P
        case 46: if !e.isARepeat { model.toggleMute() }; return nil // M
        default: return e
        }
    }
}
#endif
