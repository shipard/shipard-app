#if !os(macOS)
import SwiftUI

/// Vstup do nativních obrazovek na iPadu a iPhonu (#177 U52): malé tlačítko
/// nad WebView. Aby nepřekrývalo ovládání webové aplikace, jde přetáhnout do
/// kteréhokoli rohu; roh si aplikace pamatuje.
struct FloatingMenuButton: View {
    let action: () -> Void

    @AppStorage("menuButtonCorner") private var storedCorner = Corner.bottomLeading.rawValue
    @GestureState private var drag: CGSize = .zero

    private enum Corner: String, CaseIterable {
        case topLeading, topTrailing, bottomLeading, bottomTrailing

        var alignment: Alignment {
            switch self {
            case .topLeading: .topLeading
            case .topTrailing: .topTrailing
            case .bottomLeading: .bottomLeading
            case .bottomTrailing: .bottomTrailing
            }
        }

        func point(in size: CGSize, inset: CGFloat) -> CGPoint {
            let x = alignment.horizontal == .leading ? inset : size.width - inset
            let y = alignment.vertical == .top ? inset : size.height - inset
            return CGPoint(x: x, y: y)
        }

        static func nearest(to point: CGPoint, in size: CGSize) -> Corner {
            switch (point.x < size.width / 2, point.y < size.height / 2) {
            case (true, true): .topLeading
            case (false, true): .topTrailing
            case (true, false): .bottomLeading
            case (false, false): .bottomTrailing
            }
        }
    }

    private static let diameter: CGFloat = 36
    private static let inset: CGFloat = 30

    var body: some View {
        GeometryReader { proxy in
            let corner = Corner(rawValue: storedCorner) ?? .bottomLeading
            let home = corner.point(in: proxy.size, inset: Self.inset)

            Button(action: action) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: Self.diameter, height: Self.diameter)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: Circle())
            .accessibilityLabel("Nabídka aplikace")
            .position(x: home.x + drag.width, y: home.y + drag.height)
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .updating($drag) { value, state, _ in
                        state = value.translation
                    }
                    .onEnded { value in
                        let end = CGPoint(x: home.x + value.translation.width, y: home.y + value.translation.height)
                        withAnimation(.snappy) {
                            storedCorner = Corner.nearest(to: end, in: proxy.size).rawValue
                        }
                    }
            )
        }
    }
}
#endif
