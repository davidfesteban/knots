import SwiftUI

enum Theme: String, CaseIterable {
    case black = "Black"
    case white = "White"
    case water = "Water"
    case beige = "Beige"
    var palette: Palette {
        switch self {
        case .black:
            Palette(
                0x000000, 0x151515, 0x222222, 0xfafafa, 0xb6b6b6, 0xf4f4f4, 0xffaf79, 0xc0adff, dark: true)
        case .white: Palette(0xffffff, 0xf1f3f5, 0xffffff, 0x151619, 0x545861, 0x202126, 0xa94920, 0x504998)
        case .water: Palette(0xedf8fc, 0xd7eef6, 0xffffff, 0x102e42, 0x365c70, 0x006a95, 0xa74e22, 0x4950ad)
        case .beige: Palette(0xfaf9f4, 0xedece3, 0xffffff, 0x192f2d, 0x52615d, 0x095e50, 0xb45320, 0x5858a0)
        }
    }
}

struct Palette {
    let paper, wash, card, ink, muted, accent, warm, cool: Color
    let dark: Bool
    var onAccent: Color { dark ? paper : .white }
    init(
        _ paper: Int, _ wash: Int, _ card: Int, _ ink: Int, _ muted: Int, _ accent: Int, _ warm: Int,
        _ cool: Int, dark: Bool = false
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
    }
    func hue(_ kind: Kind) -> Color {
        switch kind {
        case .board: accent
        case .list: warm
        case .note: cool
        }
    }
}

struct Backdrop: View {
    @AppStorage("theme") var theme = Theme.beige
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
    @AppStorage("theme") var theme = Theme.beige
    var body: some View {
        HStack(spacing: 4) {
            ForEach(Theme.allCases, id: \.self) { item in
                Button {
                    theme = item
                } label: {
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(item.palette.paper)
                            .overlay {
                                VStack(alignment: .leading, spacing: 4) {
                                    Capsule().fill(item.palette.accent).frame(width: 24, height: 5)
                                    Capsule().fill(item.palette.muted.opacity(0.65)).frame(
                                        width: 34, height: 3)
                                }
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 12).stroke(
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
