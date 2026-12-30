import SwiftUI
import AppKit

/// Anchor the lattice to the solid edge so resizing keeps the monogram stable.
struct AtomBanner: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { context, size in
            draw(into: &context, size: size)
        }
        .frame(height: 120)
    }

    private func draw(into context: inout GraphicsContext, size: CGSize) {
        let w = size.width
        let h = size.height
        let isDark = colorScheme == .dark

        let cell: CGFloat = 6
        let edge = max(0, w - 22)
        let solid = edge - 114
        let start = min(185, solid - 192)
        var rng = SeededRandom(seed: 0x9E3779B97F4A7C15)
        let bounds = CGRect(x: 0, y: 10, width: edge, height: h - 20)
        context.clip(to: Path(roundedRect: bounds, cornerRadius: 18))

        for column in 0...Int(edge / cell) {
            let x = edge - CGFloat(column) * cell
            let t = min(1, max(0, (x - start) / (solid - start)))
            let order = smoothstep(0, 1, t)
            let blue = Color(red: 0.03, green: 0.69 - 0.23 * Double(x / edge),
                             blue: isDark ? 1 : 0.97)
            for row in -8...8 {
                let y = h / 2 + CGFloat(row) * cell
                let jitter = (1 - order) * cell * 0.68
                let px = x + (rng.next() * 2 - 1) * jitter + (row.isMultiple(of: 2) ? 0 : 1.8)
                let py = y + (rng.next() * 2 - 1) * jitter
                let variation = rng.next()
                // Leave room for the title, with wisps above and below it.
                let fringe = smoothstep(20, 48, abs(py - h / 2))
                let clearance = max(fringe, smoothstep(218, 295, px))
                let density = 0.06 + 0.94 * smoothstep(0, 0.94, t)
                guard rng.next() < density * clearance else { continue }
                let radius = 1.6 + 2.85 * t * t + (variation - 0.5) * (1 - t) * 1.6
                let alpha = 0.26 + 0.74 * smoothstep(0, 0.9, t)
                let rect = CGRect(x: px - radius, y: py - radius,
                                  width: 2 * radius, height: 2 * radius)
                context.fill(Path(ellipseIn: rect), with: .color(blue.opacity(alpha)))
            }
        }

        // CC monogram constructed from white atoms inside the solid RHS mass.
        drawCCMonogram(into: &context, w: w, h: h)
    }

    private func smoothstep(_ edge0: CGFloat, _ edge1: CGFloat, _ x: CGFloat) -> CGFloat {
        let t = min(1, max(0, (x - edge0) / (edge1 - edge0)))
        return t * t * (3 - 2 * t)
    }

    /// Dot-matrix "C" (5 x 7).
    private static let letterC: [[Bool]] = [
        [false, true,  true,  true,  false],
        [true,  false, false, false, true ],
        [true,  false, false, false, false],
        [true,  false, false, false, false],
        [true,  false, false, false, false],
        [true,  false, false, false, true ],
        [false, true,  true,  true,  false],
    ]

    private func drawCCMonogram(into context: inout GraphicsContext, w: CGFloat, h: CGFloat) {
        let pitch: CGFloat = 8
        let atomRadius: CGFloat = 3.3
        let rows = Self.letterC.count            // 7
        let cols = Self.letterC[0].count         // 5
        let gapCols = 1
        let blockCols = cols * 2 + gapCols       // 11
        let blockW = CGFloat(blockCols) * pitch
        let blockH = CGFloat(rows) * pitch
        let originX = (w - 84) - blockW / 2
        let originY = h / 2 - blockH / 2

        for letter in 0..<2 {
            let letterX = originX + CGFloat(letter * (cols + gapCols)) * pitch
            for r in 0..<rows {
                for c in 0..<cols where Self.letterC[r][c] {
                    let cx = letterX + (CGFloat(c) + 0.5) * pitch
                    let cy = originY + (CGFloat(r) + 0.5) * pitch
                    let atom = Path(ellipseIn: CGRect(x: cx - atomRadius, y: cy - atomRadius,
                                                      width: atomRadius * 2, height: atomRadius * 2))
                    context.fill(atom, with: .color(.white))
                }
            }
        }
    }

}

/// Deterministic PRNG (SplitMix64) so the atom field is identical on every
/// render of a given size.
private struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> CGFloat {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z = z ^ (z >> 31)
        return CGFloat(z >> 40) / CGFloat(1 << 24)
    }
}
