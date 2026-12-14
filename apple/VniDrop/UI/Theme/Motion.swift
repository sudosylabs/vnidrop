import SwiftUI

/// The app's motion in one place. With Reduce Motion on, everything here fades
/// instead of moving, scaling or rolling.
enum Motion {
	/// Rows arriving or leaving, and a page changing what it shows.
	static func change(reduceMotion: Bool) -> Animation {
		reduceMotion ? .easeInOut(duration: 0.2) : .snappy(duration: 0.3)
	}

	/// Between progress updates, which the core sends a few times a second.
	static let progress = Animation.easeOut(duration: 0.35)
}

extension View {
	/// Animates whatever changes along with `value`: rows in a list or group,
	/// a section appearing, a step replacing another.
	func motionChange<Value: Equatable>(value: Value) -> some View {
		modifier(MotionChange(value: value))
	}

	/// How a row or a step comes and goes inside an animated change.
	func motionTransition() -> some View {
		modifier(MotionTransition())
	}

	/// Digits that roll to their new value, like a percentage or a byte count.
	func rollingDigits<Value: Equatable>(value: Value) -> some View {
		modifier(RollingDigits(value: value))
	}

	/// One bounce when a finished or success symbol first shows.
	func finishPulse() -> some View {
		modifier(FinishPulse())
	}
}

private struct MotionChange<Value: Equatable>: ViewModifier {
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	let value: Value

	func body(content: Content) -> some View {
		content.animation(Motion.change(reduceMotion: reduceMotion), value: value)
	}
}

private struct MotionTransition: ViewModifier {
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	func body(content: Content) -> some View {
		content.transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace))
	}
}

private struct RollingDigits<Value: Equatable>: ViewModifier {
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	let value: Value

	func body(content: Content) -> some View {
		if reduceMotion {
			content
		} else {
			content
				.contentTransition(.numericText())
				.animation(Motion.progress, value: value)
		}
	}
}

private struct FinishPulse: ViewModifier {
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	@State private var trigger = false

	func body(content: Content) -> some View {
		content
			.symbolEffect(.bounce, options: .nonRepeating, value: trigger)
			// After the first frame: an effect keyed to a value set during the
			// appearance itself does not run.
			.task {
				guard !reduceMotion else { return }
				trigger = true
			}
	}
}
