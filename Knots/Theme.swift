import SwiftUI

enum Theme: String, CaseIterable {
    case black = "Black"
    case white = "White"
    case water = "Water"
    case retro = "Retro 98"
    var palette: Palette {
        switch self {
        case .black:
            Palette(
                0x000000, 0x151515, 0x222222, 0xfafafa, 0xb6b6b6, 0xf4f4f4, 0xffaf79, 0xc0adff, dark: true)
        case .white: Palette(0xffffff, 0xf1f3f5, 0xffffff, 0x151619, 0x545861, 0x202126, 0xa94920, 0x504998)
        case .water: Palette(0xedf8fc, 0xd7eef6, 0xffffff, 0x102e42, 0x365c70, 0x006a95, 0xa74e22, 0x4950ad)
        case .retro:
            Palette(
                0xf8f8f8, 0xc0c0c0, 0xffffff, 0x080808, 0x343434, 0x000080, 0x942000, 0x006969, retro: true)
        }
    }
}

struct Palette {
    let paper, wash, card, ink, muted, accent, warm, cool: Color
    let dark, retro: Bool
    var onAccent: Color { dark ? paper : .white }
    init(
        _ paper: Int, _ wash: Int, _ card: Int, _ ink: Int, _ muted: Int, _ accent: Int, _ warm: Int,
        _ cool: Int, dark: Bool = false, retro: Bool = false
    ) {
        func rgb(_ v: Int) -> Color {
            Color(
                red: Double(v >> 16) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
        }
        self.paper = rgb(paper)
        self.wash = rgb(wash)
        self.card = rgb(card)
        self.ink = rgb(ink)
        self.muted = rgb(muted)
        self.accent = rgb(accent)
        self.warm = rgb(warm)
        self.cool = rgb(cool)
        self.dark = dark
        self.retro = retro
    }
    func hue(_ kind: Kind) -> Color {
        switch kind {
        case .board: accent
        case .list: warm
        case .note: cool
        }
    }
}

// AppKit and UIKit share the same two-tone, hard-edged window trim.
private struct Bevel: View {
    let inset: Bool
    var body: some View {
        Canvas { context, size in
            for i in 0...1 {
                let offset = CGFloat(i) + 0.5
                let bounds = CGRect(origin: .zero, size: size).insetBy(dx: offset, dy: offset)
                let light = Color(white: i == 0 ? 1 : 0.87)
                let dark = Color(white: i == 0 ? 0.08 : 0.47)
                var top = Path()
                top.move(to: CGPoint(x: bounds.minX, y: bounds.maxY))
                top.addLine(to: bounds.origin)
                top.addLine(to: CGPoint(x: bounds.maxX, y: bounds.minY))
                var bottom = Path()
                bottom.move(to: CGPoint(x: bounds.minX, y: bounds.maxY))
                bottom.addLine(to: CGPoint(x: bounds.maxX, y: bounds.maxY))
                bottom.addLine(to: CGPoint(x: bounds.maxX, y: bounds.minY))
                context.stroke(top, with: .color(inset ? dark : light))
                context.stroke(bottom, with: .color(inset ? light : dark))
            }
        }.allowsHitTesting(false)
    }
}

extension View {
    func panel(_ palette: Palette, fill: Color, radius: CGFloat, inset: Bool = false, stroke: Double = 0)
        -> some View
    {
        let shape = RoundedRectangle(cornerRadius: palette.retro ? 0 : radius)
        return background(fill, in: shape).overlay {
            if palette.retro {
                Bevel(inset: inset)
            } else if stroke > 0 {
                shape.stroke(palette.muted.opacity(stroke)).allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder func titleStrip(_ palette: Palette) -> some View {
        if palette.retro {
            self.padding(.horizontal, 8).padding(.vertical, 2).foregroundStyle(Color.white)
                .tint(.white).background(
                    LinearGradient(
                        colors: [palette.accent, Color(red: 0.1, green: 0.36, blue: 0.65)],
                        startPoint: .leading, endPoint: .trailing))
        } else {
            self
        }
    }

    @ViewBuilder func desktopWindow(_ palette: Palette) -> some View {
        if palette.retro {
            self.background(palette.wash).overlay(Bevel(inset: false)).padding(6)
                .background(Color(red: 0, green: 0.5, blue: 0.5).ignoresSafeArea())
        } else {
            self.background(Backdrop())
        }
    }
}

struct Backdrop: View {
    @AppStorage("theme") var theme = Theme.black
    var body: some View {
        ZStack {
            theme.palette.paper
            if theme == .water {
                RadialGradient(
                    colors: [theme.palette.cool.opacity(0.09), .clear],
                    center: .topTrailing, startRadius: 10, endRadius: 480)
                RadialGradient(
                    colors: [theme.palette.accent.opacity(0.13), .clear], center: .bottomLeading,
                    startRadius: 0, endRadius: 410)
            }
        }.ignoresSafeArea()
    }
}

struct ThemePicker: View {
    @AppStorage("theme") var theme = Theme.black
    var body: some View {
        HStack(spacing: 4) {
            ForEach(Theme.allCases, id: \.self) { item in
                Button {
                    theme = item
                } label: {
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: item == .retro ? 0 : 12)
                            .fill(item == .retro ? Color(red: 0, green: 0.5, blue: 0.5) : item.palette.paper)
                            .overlay {
                                if item == .retro {
                                    VStack(spacing: 0) {
                                        item.palette.accent.frame(height: 7)
                                        item.palette.card
                                    }.padding(3).frame(width: 40, height: 30)
                                        .panel(item.palette, fill: item.palette.wash, radius: 0)
                                } else {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Capsule().fill(item.palette.accent).frame(width: 24, height: 5)
                                        Capsule().fill(item.palette.muted.opacity(0.65)).frame(
                                            width: 34, height: 3)
                                    }
                                }
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: item == .retro ? 0 : 12).stroke(
                                    theme == item ? theme.palette.accent : .gray.opacity(0.36),
                                    lineWidth: theme == item ? 2 : 1)
                            }
                            .frame(height: 49)
                        Text(item.rawValue).font(.caption.weight(.medium))
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                }.buttonStyle(.plain).accessibilityLabel(item.rawValue)
                    .accessibilityAddTraits(item == theme ? .isSelected : [])
            }
        }.padding(.vertical, 4)
    }
}
