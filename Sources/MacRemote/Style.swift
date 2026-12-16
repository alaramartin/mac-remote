import SwiftUI

// MARK: Colors (relay/DESIGN.md)

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
    static let ground = Color(hex: 0x170F0F)
    static let track = Color(hex: 0x2B1C1B)
    static let ink = Color(hex: 0xEDE3DD)
    static let inkMid = Color(hex: 0xD6C4BE)
    static let inkSoft = Color(hex: 0x9C8580)
    static let coral = Color(hex: 0xEE8A6C)
}

/// The screen saver's ribbed glass: a peach-to-maroon sweep with fine light and dark ribs every 7 points.
struct Ribbed: View {
    var body: some View {
        Canvas { ctx, size in
            let sweep = Gradient(stops: [
                .init(color: Color(hex: 0xEFB194), location: 0),
                .init(color: Color(hex: 0xE27A5C), location: 0.45),
                .init(color: Color(hex: 0xB8402F), location: 0.8),
                .init(color: Color(hex: 0x8E2427), location: 1),
            ])
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(sweep, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
            var x: CGFloat = 0
            while x < size.width {
                ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(Color(hex: 0xFFECE2, opacity: 0.22)))
                ctx.fill(Path(CGRect(x: x + 4, y: 0, width: 1, height: size.height)), with: .color(Color(hex: 0x5A0F14, opacity: 0.28)))
                x += 7
            }
        }
    }
}
