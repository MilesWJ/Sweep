import SwiftUI

/// Sweep's minimalist look: one 14 pt system font, black or white text with a
/// muted secondary color and no boxes or borders. Each page uses the full
/// window: a narrow left column for the intro and actions, and the content
/// spread across the rest in columns. It follows the system's light or dark appearance.
enum Theme {
    static let asideWidth: CGFloat = 300

    static let body = Font.system(size: 14)
    static let strong = Font.system(size: 14, weight: .medium)

    static let background = Color(nsColor: .textBackgroundColor)
    static let hairline = Color.primary.opacity(0.08)
}

/// A page's title and one muted paragraph under it.
struct PageIntro: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(Theme.strong)
            Text(text)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A "Label:" heading with its rows below.
struct SectionBlock<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(title + ":").font(Theme.strong)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A plain-text action ("Move to Trash →") that underlines on hover.
struct TextActionStyle: ButtonStyle {
    var weight: Font.Weight = .medium
    @Environment(\.isEnabled) var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HoverText(label: configuration.label, weight: weight,
                  isPressed: configuration.isPressed, isEnabled: isEnabled)
    }
}

private struct HoverText<Label: View>: View {
    let label: Label
    let weight: Font.Weight
    let isPressed: Bool
    let isEnabled: Bool
    @State private var hovering = false

    var body: some View {
        label
            .font(.system(size: 14, weight: weight))
            .underline(hovering && isEnabled)
            .opacity(isEnabled ? (isPressed ? 0.6 : 1) : 0.35)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

/// A title that links somewhere, with a muted detail line under it.
struct LinkBlock: View {
    let title: String
    let detail: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button("\(title) →", action: action).buttonStyle(TextActionStyle())
            Text(detail).foregroundStyle(.secondary)
        }
    }
}

/// A 2 pt usage bar.
struct HairlineBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(Theme.hairline)
                Rectangle().fill(Color.primary)
                    .frame(width: geo.size.width * CGFloat(min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}

/// The page layout: intro and actions on the left, content across the rest.
struct PageLayout<Aside: View, Content: View>: View {
    let aside: Aside
    let content: Content

    init(@ViewBuilder aside: () -> Aside, @ViewBuilder content: () -> Content) {
        self.aside = aside()
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 80) {
            VStack(alignment: .leading, spacing: 0) { aside }
                .frame(width: Theme.asideWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: 72) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A muted label over a value.
struct LabeledValue: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).foregroundStyle(.secondary)
            Text(value).font(Theme.strong)
        }
    }
}

/// Adaptive columns that spread across the available width.
func spreadColumns(minimum: CGFloat) -> [GridItem] {
    [GridItem(.adaptive(minimum: minimum), spacing: 48, alignment: .topLeading)]
}

/// "Scanning" with dots that count up (., .., ...) and start over. The missing
/// dots are drawn invisibly so the text never shifts as they change.
struct ScanningText: View {
    var label = "Scanning"

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.4)) { context in
            let dots = Int(context.date.timeIntervalSinceReferenceDate / 0.4) % 4
            Text(label)
                + Text(String(repeating: ".", count: dots))
                + Text(String(repeating: ".", count: 3 - dots)).foregroundColor(.clear)
        }
        .accessibilityLabel("\(label)…")
    }
}
