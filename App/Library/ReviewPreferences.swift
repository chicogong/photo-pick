import Foundation
import Observation

enum MarkPace: String, CaseIterable {
    case slow, standard, fast

    var milliseconds: Int {
        switch self { case .slow: return 1200; case .standard: return 800; case .fast: return 500 }
    }

    var label: String {
        switch self { case .slow: return "慢 · 1.2 秒"; case .standard: return "标准 · 0.8 秒"; case .fast: return "快 · 0.5 秒" }
    }
}

@MainActor @Observable final class ReviewPreferences {
    private let defaults: UserDefaults
    var repeatEnabled: Bool { didSet { defaults.set(repeatEnabled, forKey: "review.repeat") } }
    var markDistance: Double { didSet { defaults.set(markDistance, forKey: "review.markDistance") } }
    var pace: MarkPace { didSet { defaults.set(pace.rawValue, forKey: "review.pace") } }
    var protectFavorites: Bool { didSet { defaults.set(protectFavorites, forKey: "review.protectFavorites") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedDistance = defaults.object(forKey: "review.markDistance") as? Double ?? MarkPull.defaultDistance
        markDistance = Double(MarkPull(distance: savedDistance).distance)
        repeatEnabled = defaults.bool(forKey: "review.repeat")
        pace = defaults.string(forKey: "review.pace").flatMap(MarkPace.init) ?? .standard
        protectFavorites = defaults.object(forKey: "review.protectFavorites") as? Bool ?? true
    }
}
