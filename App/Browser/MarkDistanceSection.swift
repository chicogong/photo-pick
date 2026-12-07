#if os(iOS)
import SwiftUI

@MainActor struct MarkDistanceSection: View {
    @Bindable var preferences: ReviewPreferences

    var body: some View {
        Section {
            HStack {
                Text("上滑标记距离")
                Spacer()
                Text("\(Int(preferences.markDistance)) 点").monospacedDigit().foregroundStyle(.secondary)
                    .accessibilityIdentifier("mark-distance-value")
            }
            Slider(value: $preferences.markDistance, in: MarkPull.range, step: 4) { Text("上滑标记距离") }
                minimumValueLabel: { Text("短") } maximumValueLabel: { Text("长") }
                .accessibilityIdentifier("mark-distance")
                .accessibilityValue("\(Int(preferences.markDistance)) 点")
            MarkTrial(distance: preferences.markDistance).frame(height: 60)
        } header: { Text("上滑手势") } footer: {
            Text("试滑只显示反馈。回到照片后，上推至「松手标记」即可松手，往回拉可取消。")
        }
    }
}

private struct MarkTrial: UIViewRepresentable {
    let distance: Double
    func makeUIView(context: Context) -> Surface { Surface(frame: .zero) }
    func updateUIView(_ view: Surface, context: Context) {
        if view.distance != distance {
            view.distance = distance
            view.prompt("在这里上推试试")
        }
    }

    final class Surface: UIView {
        var distance = MarkPull.defaultDistance
        private let label = UILabel()
        private let feedback = UISelectionFeedbackGenerator()
        private var pull = MarkPull()
        private var signalled = false

        override init(frame: CGRect) {
            super.init(frame: frame)
            label.font = .preferredFont(forTextStyle: .callout)
            label.textAlignment = .center
            label.adjustsFontForContentSizeCategory = true
            addSubview(label)
            backgroundColor = .tertiarySystemFill
            layer.cornerRadius = 12
            isAccessibilityElement = true
            accessibilityIdentifier = "mark-distance-trial"
            accessibilityLabel = "上滑试用区"
            prompt("在这里上推试试")
            addGestureRecognizer(VerticalReviewDrag(target: self, action: #selector(dragged)))
        }

        required init?(coder: NSCoder) { fatalError("Programmatic view") }
        override func layoutSubviews() { super.layoutSubviews(); label.frame = bounds }

        func prompt(_ text: String) {
            label.text = text
            accessibilityValue = text
        }

        @objc private func dragged(_ drag: VerticalReviewDrag) {
            switch drag.state {
            case .began:
                pull = MarkPull(distance: distance)
                signalled = false
                feedback.prepare()
                fallthrough
            case .changed, .ended:
                pull.update(up: -drag.travel.y, across: drag.travel.x, upwardSpeed: -drag.velocityY)
                if pull.armed && !signalled { feedback.selectionChanged(); signalled = true }
                if drag.state == .ended { prompt(pull.armed ? "已触发" : "已取消") }
                else { prompt(pull.armed ? "松手标记" : "继续上推") }
            default: prompt("已取消")
            }
        }
    }
}
#endif
