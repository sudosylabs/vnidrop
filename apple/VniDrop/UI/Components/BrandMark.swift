import SwiftUI

/// The bare VniDrop mark (assets/brand/mark.svg): the cup and the drop,
/// with no tile behind them. The only VniDrop symbol drawn inside the app; the
/// tiled app icon appears only where the system draws it.
struct BrandMark: View {
	@Environment(\.colorScheme) private var colorScheme
	var size: CGFloat = 52

	var body: some View {
		ZStack {
			BrandMarkCup()
			BrandMarkDrop()
		}
		.foregroundStyle(colorScheme == .dark
			? Color(.sRGB, red: 0xC5 / 255, green: 0xA8 / 255, blue: 1)
			: Color(.sRGB, red: 0x62 / 255, green: 0x26 / 255, blue: 0xD9 / 255))
		.frame(width: size, height: size)
		.accessibilityHidden(true)
	}
}

extension BrandMark {
	/// The mark as an image, for alert icons, which take an `Image` only.
	@MainActor
	static func image(size: CGFloat, colorScheme: ColorScheme) -> Image {
		let renderer = ImageRenderer(content: BrandMark(size: size).environment(\.colorScheme, colorScheme))
		renderer.scale = 2
		#if os(macOS)
		if let image = renderer.nsImage { return Image(nsImage: image) }
		#else
		if let image = renderer.uiImage { return Image(uiImage: image) }
		#endif
		return Image(systemName: "app")
	}
}

#if os(macOS)
extension BrandMark {
	/// The mark as a template image for the menu bar, which tints it itself.
	@MainActor
	static func menuBarImage(size: CGFloat = 18) -> NSImage {
		let renderer = ImageRenderer(content: ZStack {
			BrandMarkCup()
			BrandMarkDrop()
		}
		.foregroundStyle(Color.black)
		.frame(width: size, height: size))
		renderer.scale = 2
		let image = renderer.nsImage ?? NSImage()
		image.isTemplate = true
		return image
	}
}
#endif

/// Both paths use the SVG's 100 × 100 view box, scaled to the frame.
private struct BrandMarkCup: Shape {
	func path(in rect: CGRect) -> Path {
		let s = min(rect.width, rect.height) / 100
		func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
		var path = Path()
		path.move(to: p(13, 30))
		path.addLine(to: p(28, 30))
		path.addQuadCurve(to: p(32, 34), control: p(32, 30))
		path.addLine(to: p(32, 55))
		path.addCurve(to: p(50, 73), control1: p(32, 67), control2: p(39, 73))
		path.addCurve(to: p(68, 55), control1: p(61, 73), control2: p(68, 67))
		path.addLine(to: p(68, 37))
		path.addLine(to: p(84, 37))
		path.addQuadCurve(to: p(89, 42), control: p(89, 37))
		path.addLine(to: p(89, 55))
		path.addCurve(to: p(50, 91), control1: p(89, 77), control2: p(73, 91))
		path.addCurve(to: p(11, 55), control1: p(27, 91), control2: p(11, 77))
		path.addLine(to: p(11, 32))
		path.addQuadCurve(to: p(13, 30), control: p(11, 30))
		path.closeSubpath()
		return path
	}
}

private struct BrandMarkDrop: Shape {
	func path(in rect: CGRect) -> Path {
		let s = min(rect.width, rect.height) / 100
		func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
		var path = Path()
		path.move(to: p(47, 11))
		path.addQuadCurve(to: p(51, 11), control: p(49, 9))
		path.addLine(to: p(62, 22))
		path.addQuadCurve(to: p(63, 27), control: p(64, 24))
		path.addLine(to: p(55, 42))
		path.addQuadCurve(to: p(50, 43), control: p(53, 46))
		path.addLine(to: p(38, 32))
		path.addQuadCurve(to: p(38, 27), control: p(36, 30))
		path.closeSubpath()
		return path
	}
}
