// Exercise the native event receivers in a separate window without loading Photos.
import AppKit

@MainActor final class MediaController {
    var generation = UUID()
    var visible = true
    var player: AnyObject?
    func togglePlayback() {}
    func toggleMute() {}
}

@MainActor final class LibraryModel {
    struct Source { let id = "fixture" }
    var selected: Source? = Source()
    let hold = HeldMarker()
    let media = MediaController()
    let preferences: ReviewPreferences
    var isProtected = false
    var isPendingView = false
    var canOperate = true
    var canChangeMembership = true
    var marks = 0
    var changed: () -> Void = {}

    init(defaults: UserDefaults) { preferences = ReviewPreferences(defaults: defaults) }
    func mark(token: UUID, holdID: UUID? = nil) -> Bool {
        guard canChangeMembership, token == media.generation else { return false }
        marks += 1
        media.generation = UUID()
        changed()
        if let holdID { hold.afterWrite(id: holdID, next: media.generation, on: self) }
        return true
    }
    func perform(_ action: ReviewAction, token: UUID) {
        hold.cancel()
        if action == .mark { _ = mark(token: token) }
    }
    func removeCurrent(token: UUID) {}
    func toggleTemporary(token: UUID) {}
}

@main @MainActor struct HoldProbe {
    static func main() {
        let suite = "PhotoPick.InputProbe." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.finishLaunching()
        let model = LibraryModel(defaults: defaults)
        let frame = NSRect(x: 0, y: 0, width: 320, height: 200)
        let window = NSWindow(contentRect: frame, styleMask: .titled, backing: .buffered, defer: false)
        window.title = "PhotoPick · 合成输入测试"
        let keyboard = ReviewKeyboard.Handler(frame: frame)
        let mouse = ReviewMouse.Surface(frame: frame)
        let root = NSView(frame: frame)
        root.addSubview(keyboard)
        root.addSubview(mouse)
        window.contentView = root
        model.changed = {
            keyboard.model = model
            keyboard.token = model.media.generation
            keyboard.ready = model.canChangeMembership
            mouse.configure(ReviewMouse(model: model, token: model.media.generation,
                                        canMark: model.canChangeMembership, enabled: true, perform: model.perform))
        }
        model.changed()
        func pump(_ seconds: TimeInterval) {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                let tick = min(end, Date().addingTimeInterval(0.01))
                if let e = app.nextEvent(matching: .any, until: tick, inMode: .default, dequeue: true) {
                    app.sendEvent(e)
                }
                RunLoop.main.run(until: tick)
            }
        }
        func awaitMarks(_ target: Int) {
            let deadline = Date().addingTimeInterval(4)
            while model.marks < target && Date() < deadline { pump(0.02) }
        }
        let point = NSPoint(x: 80, y: 80)
        func key(_ type: NSEvent.EventType, repeat repeated: Bool = false) {
            app.sendEvent(NSEvent.keyEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: "d", charactersIgnoringModifiers: "d", isARepeat: repeated, keyCode: 2)!)
        }
        func click(_ type: NSEvent.EventType, x: CGFloat = 80) {
            app.sendEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 80), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
        }
        for _ in 0..<8 {
            app.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            pump(0.25)
            if app.isActive && window.isKeyWindow { break }
        }
        precondition(app.isActive && window.isKeyWindow, "Test window needs focus")
        // Losing foreground focus is an intentional cancellation in the app.
        // Distinguish an interrupted desktop run from an input regression.
        let focusObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification,
            object: window, queue: nil) { _ in
            FileHandle.standardError.write(Data("Input probe interrupted: its test window lost focus.\n".utf8))
            exit(75)
        }
        key(.keyDown)
        key(.keyDown, repeat: true)
        key(.keyUp)
        precondition(model.marks == 1, "Disabled repeat must mark once")
        model.preferences.repeatEnabled = true
        model.preferences.pace = .fast
        key(.keyDown)
        key(.keyDown, repeat: true)
        awaitMarks(3)
        key(.keyUp)
        precondition(model.marks == 3, "Expected two deliberate keyboard marks")
        pump(0.65)
        precondition(model.marks == 3, "Keyboard release must stop")
        click(.leftMouseDown)
        awaitMarks(5)
        click(.leftMouseUp)
        precondition(model.marks == 5, "Expected two deliberate mouse marks")
        pump(0.65)
        click(.leftMouseDown)
        click(.leftMouseDragged, x: 90)
        pump(0.8)
        click(.leftMouseUp, x: 90)
        precondition(model.marks == 5, "Drag must cancel")
        key(.keyDown)
        model.canChangeMembership = false
        model.changed()
        pump(0.8)
        key(.keyUp)
        precondition(model.marks == 5, "Unready or protected photo must stop")
        model.canChangeMembership = true
        model.changed()
        key(.keyDown)
        model.media.generation = UUID()
        model.changed()
        pump(0.8)
        key(.keyUp)
        precondition(model.marks == 5, "A new asset must invalidate the old press")
        key(.keyDown)
        NotificationCenter.default.removeObserver(focusObserver)
        window.orderOut(nil)
        pump(0.8)
        precondition(model.marks == 5 && model.hold.id == nil, "Losing focus must cancel")
        print("Mac input passed: native repeat, held D, held mouse, release, drag, protection, asset change and focus loss")
    }
}
