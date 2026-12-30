import SwiftUI
import AppKit

/// Full-bleed hero banner: a 2D field of atoms condensing gradually from a
/// sparse gas (left) through a liquid middle to a truly solid blue mass on the
/// final right-hand side, with the CC monogram constructed from white atoms
/// inside that solid mass — the only white elements in it.
///
/// Static and deterministic: the atom layout is generated from a seeded PRNG
/// inside the Canvas renderer, so a given size always produces the same field.
/// Everything is vector-drawn, so it stays crisp at any scale and adapts to
/// light/dark appearance.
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

        // Subtle field tint so the rectangle reads as a distinct surface.
        context.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)),
                     with: .color(isDark ? Color.white.opacity(0.05)
                                         : Color.black.opacity(0.035)))

        // Atom field: one uniform grid. Density, jitter, atom size and color
        // all ramp gradually left -> right: gas at the far left, a liquid
        // middle, and a truly solid mass on the final RHS (atoms grow enough
        // to close the diagonal gaps between grid cells).
        var rng = SeededRandom(seed: 0x9E3779B97F4A7C15)
        let cell: CGFloat = 6.5
        let marginX: CGFloat = 18
        let marginY: CGFloat = 12
        let gray = NSColor(calibratedWhite: isDark ? 0.45 : 0.55, alpha: 1)
        let blue = isDark ? NSColor(calibratedRed: 0.04, green: 0.52, blue: 1.0, alpha: 1)
                          : NSColor(calibratedRed: 0.0, green: 0.478, blue: 1.0, alpha: 1)

        var y = marginY + cell / 2
        while y < h - marginY {
            var x = marginX + cell / 2
            while x < w - marginX {
                let t = min(1, max(0, (x - marginX) / (w - 2 * marginX)))
                let density = 0.04 + 0.96 * smoothstep(0.08, 0.80, t)
                if rng.next() < density {
                    let jitter = (1 - smoothstep(0.08, 0.80, t)) * cell * 0.6
                    let px = x + (rng.next() - 0.5) * 2 * jitter
                    let py = y + (rng.next() - 0.5) * 2 * jitter

                    // Soft dimple behind the overlaid title text: density is
                    // eased off there with smooth edges, no hard void.
                    let dx = smoothstep(300, 370, px)
                    let dyTop = smoothstep(26, 42, py)
                    let dyBot = 1 - smoothstep(98, 114, py)
                    let dimple = (1 - dx) * dyTop * dyBot
                    let effectiveDensity = density * (1 - 0.92 * dimple)

                    if rng.next() < effectiveDensity {
                        let radius = 2.6 + 2.2 * smoothstep(0.45, 0.78, t)
                        let alpha = 0.45 + 0.55 * smoothstep(0.0, 0.65, t)
                        let color = lerp(gray, blue, smoothstep(0.10, 0.75, t))
                            .withAlphaComponent(alpha)
                        let dot = Path(ellipseIn: CGRect(x: px - radius, y: py - radius,
                                                         width: radius * 2, height: radius * 2))
                        context.fill(dot, with: .color(Color(nsColor: color)))
                    }
                }
                x += cell
            }
            y += cell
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
        let originX = (w - 84) - blockW / 2      // centered in the solid RHS mass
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

    private func lerp(_ a: NSColor, _ b: NSColor, _ t: CGFloat) -> NSColor {
        let ca = a.usingColorSpace(.deviceRGB)!
        let cb = b.usingColorSpace(.deviceRGB)!
        return NSColor(
            calibratedRed: ca.redComponent + (cb.redComponent - ca.redComponent) * t,
            green: ca.greenComponent + (cb.greenComponent - ca.greenComponent) * t,
            blue: ca.blueComponent + (cb.blueComponent - ca.blueComponent) * t,
            alpha: 1
        )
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
