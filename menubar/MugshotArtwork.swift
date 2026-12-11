import SwiftUI

enum MugshotGlyph: String {
    case face = "person.crop.square"
    case session = "lock"
    case terminal = "terminal"
    case preferences = "slider.horizontal.3"
    case camera = "camera"

    func menuImage() -> NSImage? {
        let image = NSImage(systemSymbolName: rawValue, accessibilityDescription: nil)
        image?.isTemplate = true
        return image
    }
}

struct MugshotIcon: View {
    let glyph: MugshotGlyph
    var size: CGFloat = 20

    var body: some View {
        Image(systemName: glyph.rawValue)
            .symbolVariant(.none)
            .symbolRenderingMode(.monochrome)
            .font(.system(size: size * 0.79, weight: .regular))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

enum MugshotAppearance: CaseIterable, Hashable {
    case glasses, moustache, cap

    var title: String {
        switch self {
        case .glasses: return L("appearance.glasses")
        case .moustache: return L("appearance.moustache")
        case .cap: return L("appearance.cap")
        }
    }

    var tilt: Double {
        switch self {
        case .glasses: return -5
        case .moustache: return 5
        case .cap: return -3
        }
    }
}

struct MugshotMascot: View {
    var size: CGFloat
    var appearance: MugshotAppearance? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let accessoryInk = Color(red: 0.93, green: 0.98, blue: 0.90)

    var body: some View {
        ZStack {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
            if let appearance {
                accessory(appearance)
                    .id(appearance)
                    .transition(reduceMotion ? .identity : .offset(y: -5).combined(with: .opacity))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func accessory(_ style: MugshotAppearance) -> some View {
        Canvas { context, canvas in
            let scale = canvas.width / 100
            let transform = CGAffineTransform(scaleX: scale, y: scale)
            switch style {
            case .glasses:
                var frames = Path()
                for x in [CGFloat(32), 52] {
                    frames.addRoundedRect(in: CGRect(x: x, y: 39, width: 16, height: 14.5),
                                          cornerSize: CGSize(width: 4.5, height: 4.5))
                }
                frames.move(to: CGPoint(x: 48, y: 45))
                frames.addLine(to: CGPoint(x: 52, y: 45))
                context.stroke(frames.applying(transform), with: .color(accessoryInk),
                               style: StrokeStyle(lineWidth: 1.9 * scale, lineCap: .round, lineJoin: .round))
            case .moustache:
                var whiskers = Path()
                for direction in [CGFloat(-1), 1] {
                    whiskers.move(to: CGPoint(x: 50, y: 53.8))
                    whiskers.addQuadCurve(to: CGPoint(x: 50 + 10 * direction, y: 52.3),
                                          control: CGPoint(x: 50 + 5 * direction, y: 49))
                    whiskers.addQuadCurve(to: CGPoint(x: 50 + 17 * direction, y: 52.9),
                                          control: CGPoint(x: 50 + 14 * direction, y: 57))
                    whiskers.addQuadCurve(to: CGPoint(x: 50, y: 56.4),
                                          control: CGPoint(x: 50 + 14 * direction, y: 60))
                    whiskers.closeSubpath()
                }
                context.fill(whiskers.applying(transform), with: .color(accessoryInk))
            case .cap:
                var crown = Path()
                crown.move(to: CGPoint(x: 27, y: 28))
                crown.addCurve(to: CGPoint(x: 70, y: 26), control1: CGPoint(x: 26, y: 3),
                               control2: CGPoint(x: 70, y: 3))
                crown.addQuadCurve(to: CGPoint(x: 27, y: 28), control: CGPoint(x: 49, y: 24))
                crown.closeSubpath()

                var brim = Path()
                brim.move(to: CGPoint(x: 27, y: 28))
                brim.addQuadCurve(to: CGPoint(x: 70, y: 26), control: CGPoint(x: 47, y: 23))
                brim.addQuadCurve(to: CGPoint(x: 84, y: 32), control: CGPoint(x: 80, y: 27))
                brim.addQuadCurve(to: CGPoint(x: 53, y: 31), control: CGPoint(x: 75, y: 37))
                brim.addQuadCurve(to: CGPoint(x: 27, y: 28), control: CGPoint(x: 38, y: 28))
                brim.closeSubpath()

                let edge = StrokeStyle(lineWidth: 1.6 * scale, lineCap: .round, lineJoin: .round)
                let fabric = Color(red: 0.23, green: 0.34, blue: 0.29)
                let visor = Color(red: 0.35, green: 0.49, blue: 0.41)
                context.fill(crown.applying(transform), with: .color(fabric))
                context.stroke(crown.applying(transform), with: .color(accessoryInk), style: edge)
                context.fill(brim.applying(transform), with: .color(visor))
                context.stroke(brim.applying(transform), with: .color(accessoryInk), style: edge)
            }
        }
    }
}

struct MugshotAppearancePreview: View {
    var size: CGFloat
    @State private var appearance: MugshotAppearance = .glasses
    @State private var hovered: MugshotAppearance?
    @State private var userSelected = false
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var automatic: Bool { !reduceMotion && !userSelected }

    private var motion: Animation? {
        reduceMotion ? nil : .spring(response: 0.39, dampingFraction: 0.78)
    }

    var body: some View {
        let visible = hovered ?? appearance
        VStack(spacing: 11) {
            ZStack {
                EllipticalGradient(colors: [Brand.statusGreen.opacity(colorScheme == .dark ? 0.22 : 0.09), .clear],
                                   center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                    .frame(width: size * 1.65, height: size * 1.2)
                MugshotMascot(size: size, appearance: visible)
                    .rotationEffect(.degrees(reduceMotion ? 0 : visible.tilt))
                    .offset(y: reduceMotion || visible != .cap ? 0 : 2)
                    .shadow(color: Color.black.opacity(0.13), radius: 8, y: 5)
            }
            .frame(width: size * 1.65, height: size + 22)
            .accessibilityHidden(true)

            HStack(spacing: 5) {
                ForEach(MugshotAppearance.allCases, id: \.self) { example in
                    Button {
                        userSelected = true
                        select(example)
                    } label: {
                        Text(example.title)
                            .font(.system(size: 11, weight: .medium))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(example == visible ? .primary : .secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background {
                                if example == visible {
                                    if reduceMotion {
                                        Capsule().fill(.primary.opacity(0.08))
                                    } else {
                                        Capsule().fill(.primary.opacity(0.08))
                                            .matchedGeometryEffect(id: "appearance", in: selection)
                                    }
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .onHover { inside in
                        withAnimation(motion) {
                            if inside {
                                hovered = example
                            } else if hovered == example {
                                hovered = nil
                            }
                        }
                    }
                    .accessibilityAddTraits(appearance == example && userSelected ? .isSelected : [])
                }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("appearance.examples"))
        .task(id: automatic) {
            guard automatic else { return }
            for example in [.moustache, .cap, .glasses] as [MugshotAppearance] {
                do { try await Task.sleep(for: .seconds(2.6)) }
                catch { return }
                guard automatic, !Task.isCancelled else { return }
                select(example)
            }
        }
    }

    private func select(_ example: MugshotAppearance) {
        withAnimation(motion) {
            appearance = example
        }
    }
}
