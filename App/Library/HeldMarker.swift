import Foundation
import Observation

enum HoldInput { case keyboard, photo, button }

/// Each verified write arms at most one timer for the next rendered item.
@MainActor @Observable final class HeldMarker {
    private(set) var input: HoldInput?
    private(set) var id: UUID?
    private var initialToken: UUID?
    private var source: String?
    private var fired = false
    @ObservationIgnored private var timer: Task<Void, Never>?

    @discardableResult
    func begin(_ input: HoldInput, token: UUID, on model: LibraryModel) -> Bool {
        guard self.input == nil, model.preferences.repeatEnabled, !model.isPendingView,
              model.canChangeMembership, token == model.media.generation, let source = model.selected?.id else { return false }
        let id = UUID()
        self.id = id
        self.input = input
        self.source = source
        initialToken = token
        fired = false
        schedule(id: id, token: token, milliseconds: 650, model: model)
        return true
    }

    private func schedule(id: UUID, token: UUID, milliseconds: Int, model: LibraryModel) {
        timer?.cancel()
        timer = Task { [weak self, weak model] in
            try? await Task.sleep(for: .milliseconds(milliseconds))
            guard !Task.isCancelled, let self, let model, self.id == id else { return }
            guard model.preferences.repeatEnabled, source == model.selected?.id,
                  token == model.media.generation, model.canChangeMembership, !model.isPendingView else {
                cancel()
                return
            }
            fired = true
            if !model.mark(token: token, holdID: id) { cancel() }
        }
    }

    func afterWrite(id: UUID, next: UUID?, on model: LibraryModel) {
        guard self.id == id else { return }
        guard let next, next == model.media.generation, source == model.selected?.id,
              model.canOperate, model.media.visible, !model.isProtected, model.preferences.repeatEnabled else {
            cancel()
            return
        }
        if model.canChangeMembership {
            schedule(id: id, token: next, milliseconds: model.preferences.pace.milliseconds, model: model)
            return
        }
        // Give the incoming local preview a brief chance to appear. The full
        // dwell starts afterwards. A slow cloud item requires a fresh press.
        timer = Task { [weak self, weak model] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self, let model, self.id == id else { return }
            guard model.media.generation == next, model.canChangeMembership, model.preferences.repeatEnabled,
                  model.selected?.id == source else { cancel(); return }
            schedule(id: id, token: next, milliseconds: model.preferences.pace.milliseconds, model: model)
        }
    }

    func release(_ input: HoldInput, on model: LibraryModel) {
        guard self.input == input else { return }
        let single = fired ? nil : initialToken
        cancel()
        if let single { model.perform(.mark, token: single) }
    }

    func cancel(_ owner: HoldInput? = nil) {
        guard input != nil, owner == nil || input == owner else { return }
        timer?.cancel()
        timer = nil
        input = nil
        id = nil
        initialToken = nil
        source = nil
        fired = false
    }
}
