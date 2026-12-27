import SwiftUI

struct PageTitle: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title).font(.heading()).lineLimit(1).minimumScaleFactor(0.68)
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
    }
}

struct Page<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.group) {
                PageTitle(title)
                content()
            }
            .padding(Spacing.page)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.canvas).navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.canvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}

struct MenuRow: View {
    let title: String
    var value: String = ""
    var symbol: String? = "chevron.right"
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(title).foregroundStyle(Color.ink)
                Spacer(minLength: 0)
                if !value.isEmpty { Text(value).foregroundStyle(Color.muted).multilineTextAlignment(.trailing) }
                if let symbol { Image(systemName: symbol).font(.footnote.bold()).foregroundStyle(Color.muted) }
            }
            .frame(minHeight: 56).contentShape(Rectangle())
            Rule()
        }.font(.body)
    }
}

struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.subheadline).foregroundStyle(Color.muted).lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct Subhead: View {
    let title: String
    var code: String = ""
    var body: some View {
        HStack {
            Text(title).font(.heading(20)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            if !code.isEmpty { CodeLabel(code).foregroundStyle(Color.muted) }
        }
    }
}

struct Serial: View {
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Canvas { context, size in
                let bytes = Array(value.utf8)
                let unit = size.width / CGFloat(max(1, bytes.count * 6))
                var x: CGFloat = 0
                for byte in bytes {
                    for shift in [0, 2] {
                        let width = CGFloat(1 + ((byte >> shift) & 1)) * unit
                        context.fill(Path(CGRect(x: x, y: 0, width: width, height: size.height)), with: .color(.black))
                        x += 3 * unit
                    }
                }
            }.frame(height: 24).accessibilityHidden(true)
            Text(verbatim: value.uppercased()).font(.custom("HelveticaNeue-Bold", fixedSize: 10))
                .tracking(0.8).lineLimit(1).minimumScaleFactor(0.55)
        }
    }
}

extension View {
    func fieldSurface() -> some View {
        padding(.horizontal, Spacing.page).frame(minHeight: 52).background(Color.surface, in: Capsule())
    }
    func textTab(active: Bool) -> some View {
        self.font(.headline).foregroundStyle(active ? Color.ink : Color.captionInk)
            .frame(minHeight: 44).contentShape(Rectangle())
            .overlay(alignment: .bottom) { if active { Rule(color: .ink, width: 2) } }
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}
