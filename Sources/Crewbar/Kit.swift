import CrewbarCore
import SwiftUI

// What the windows are drawn with. The same hand as the panel: size and weight say what matters, a hairline separates, and nothing sits in a box.

enum Kit {
    static let edge: CGFloat = 32, top: CGFloat = 60, strip: CGFloat = 52          // the top leaves room for the three buttons of the window
}
/// Glass of the same kind as the panel's, over the whole window.
struct Pane: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView { let v = NSVisualEffectView(); v.material = .popover; v.blendingMode = .behindWindow; v.state = .active; return v }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}
/// Between two rows. Stronger for whoever asked macOS for more contrast.
struct Line: View {
    var inset: CGFloat = 0
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View { Rectangle().fill(Wash(contrast == .increased ? 0.26 : 0.1)).frame(height: 0.5).padding(.leading, inset).accessibilityHidden(true) }
}
struct Heading: View {
    let text: String; init(_ t: String) { text = t }
    var body: some View { Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader) }
}
/// A heading and its rows, with a line between two of them.
struct Block<Content: View>: View {
    var title: String?, inset: CGFloat = 0, note: String?
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title { Heading(title).padding(.bottom, 6) }
            VStack(alignment: .leading, spacing: 0) { content }.environment(\.inset, inset).mask(Rectangle().padding(.top, 1))          // each row has a line above it, and the first one's is cut off
            if let note { Foot(note).padding(.top, 8) }
        }
    }
}
extension EnvironmentValues { @Entry var inset: CGFloat = 0 }
struct Ruled: ViewModifier { @Environment(\.inset) private var inset; func body(content: Content) -> some View { content.overlay(alignment: .top) { Line(inset: inset) } } }
/// Words on the left, what there is to do about them on the right.
struct Row<Lead: View, Tail: View>: View {
    let title: String, sub: String?, warm: Bool
    let lead: Lead, tail: Tail
    init(_ title: String, _ sub: String? = nil, warm: Bool = false, @ViewBuilder lead: () -> Lead = { EmptyView() }, @ViewBuilder tail: () -> Tail) { (self.title, self.sub, self.warm) = (title, sub, warm); self.lead = lead(); self.tail = tail() }
    var body: some View {
        HStack(spacing: 12) {
            lead
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14))
                if let sub { Text(sub).font(.system(size: 12)).foregroundStyle(warm ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary)).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 16)
            tail
        }
        .padding(.vertical, 9).frame(minHeight: 44).modifier(Ruled())
    }
}
/// The one kind of button, as at the foot of the panel.
struct Pill: ButtonStyle {
    var strong = false
    @Environment(\.isEnabled) private var on
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var over = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 12, weight: .medium)).lineLimit(1).foregroundStyle(strong ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, 12).frame(height: 26)
            .background { if strong { Capsule().fill(Color.accentColor).brightness(c.isPressed ? -0.1 : over ? 0.06 : 0) } else { Capsule().fill(Wash(c.isPressed ? 0.24 : over ? 0.18 : 0.11, light: c.isPressed ? 0.16 : over ? 0.11 : 0.07)) } }
            .overlay { if contrast == .increased { Capsule().strokeBorder(Wash(0.3), lineWidth: 0.5) } }
            .opacity(on ? 1 : 0.4).contentShape(Capsule()).onHover { over = $0 }
    }
}
/// A few things of which one is chosen.
struct Choice<T: Hashable>: View {
    let all: [T], name: (T) -> String
    var icon: ((T) -> String)?
    @Binding var at: T
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        HStack(spacing: 2) {
            ForEach(all, id: \.self) { t in
                Button { withAnimation(calm ? nil : .spring(duration: 0.28, bounce: 0.12)) { at = t } } label: {
                    HStack(spacing: 6) { if let icon { Image(systemName: icon(t)).font(.system(size: 12, weight: .medium)).accessibilityHidden(true) }; Text(name(t)).font(.system(size: 13, weight: .medium)) }
                        .foregroundStyle(at == t ? .primary : .secondary).padding(.horizontal, 13).frame(height: 28)
                        .background { if at == t { Capsule().fill(Wash(0.16, light: 0.09)).matchedGeometryEffect(id: "at", in: space) } }.contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityLabel(name(t)).accessibilityAddTraits(at == t ? .isSelected : [])
            }
        }
        .padding(3).background(Capsule().fill(Wash(0.07, light: 0.045)))
    }
}
/// Takes something out again.
struct Minus: View {
    let help: String, act: () -> Void
    @State private var over = false
    init(_ help: String, _ act: @escaping () -> Void) { (self.help, self.act) = (help, act) }
    var body: some View { Button(action: act) { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(over ? .primary : .tertiary).frame(width: 22, height: 22).contentShape(Circle()) }.buttonStyle(.plain).onHover { over = $0 }.help(help).accessibilityLabel(help) }
}
/// Small print.
struct Foot: View {
    let text: String; init(_ t: String) { text = t }
    var body: some View { Text(text).font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .topLeading) }
}
