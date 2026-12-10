import SwiftUI

enum Reborn {
    static let popAt: Float = 0.75
    static let duration: Float = 2.4
}

struct RebornView: View {
    static let size: CGFloat = 460
    let age: CGFloat
    let color: Color
    let seed: Int

    private func rand(_ i: Int, _ k: Int) -> CGFloat {
        var x = UInt64(truncatingIfNeeded: seed &* 7919 &+ i &* 104_729 &+ k &* 1_299_709)
        x ^= x >> 31
        x = x &* 0x9e3779b97f4a7c15
        x ^= x >> 29
        return CGFloat(x % 10_000) / 10_000
    }

    private func star(_ q: CGPoint, _ s: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: q.x, y: q.y - s))
        path.addQuadCurve(to: CGPoint(x: q.x + s * 0.8, y: q.y), control: q)
        path.addQuadCurve(to: CGPoint(x: q.x, y: q.y + s), control: q)
        path.addQuadCurve(to: CGPoint(x: q.x - s * 0.8, y: q.y), control: q)
        path.addQuadCurve(to: CGPoint(x: q.x, y: q.y - s), control: q)
        return path
    }

    private func disc(_ c: CGPoint, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }

    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let pop = CGFloat(Reborn.popAt)
            let tints: [Color] = [.white, Color(red: 1, green: 0.93, blue: 0.6), color, Color(red: 0.8, green: 0.95, blue: 1)]

            let g = age / pop
            if g < 1 {
                for i in 0..<16 {
                    let a0 = CGFloat(i) / 16 * 2 * .pi + rand(i, 0) * 0.6
                    let start = rand(i, 1) * 0.25
                    let t = max(0, min(1, (g - start) / (1 - start)))
                    guard t > 0 else { continue }
                    let ease = t * t
                    let d = (120 + 70 * rand(i, 2)) * (1 - ease)
                    let ang = a0 + ease * 2.6
                    let q = CGPoint(x: c.x + cos(ang) * d, y: c.y + sin(ang) * d * 0.85)
                    let alpha = min(1, t * 3) * (1 - max(0, (t - 0.85) / 0.15))
                    var p = ctx
                    p.opacity = Double(alpha)
                    p.addFilter(.shadow(color: tints[i % 4].opacity(0.9), radius: 4))
                    p.fill(disc(q, 2.2 + 2.4 * rand(i, 3)), with: .color(tints[i % 4]))
                }
                let core = 6 + 30 * max(0, (g - 0.25) / 0.75)
                ctx.fill(disc(c, core * 1.8),
                         with: .radialGradient(Gradient(colors: [.white.opacity(Double(0.95 * g)), color.opacity(Double(0.55 * g)), color.opacity(0)]),
                                               center: c, startRadius: 0, endRadius: core * 1.8))
            }

            let flash = max(0, 1 - abs(age - pop - 0.03) / 0.16)
            if flash > 0 {
                let fr = 70 + 110 * flash
                ctx.fill(disc(c, fr),
                         with: .radialGradient(Gradient(colors: [.white.opacity(Double(0.9 * flash)), Color(red: 1, green: 0.95, blue: 0.75).opacity(Double(0.4 * flash)), .white.opacity(0)]),
                                               center: c, startRadius: 0, endRadius: fr))
            }

            for k in 0..<2 {
                let rt = (age - pop - CGFloat(k) * 0.12) / 0.7
                guard rt > 0 && rt < 1 else { continue }
                let e = 1 - pow(1 - rt, 3)
                let rr = 44 + 140 * e
                ctx.stroke(disc(c, rr), with: .color((k == 0 ? Color.white : color).opacity(Double(0.6 * (1 - rt)))),
                           lineWidth: 3 * (1 - rt) + 0.5)
            }

            let bt = (age - pop) / 0.9
            if bt > 0 && bt < 1 {
                let e = 1 - pow(1 - bt, 2)
                for i in 0..<12 {
                    let a = CGFloat(i) / 12 * 2 * .pi + 0.3 + rand(i, 4) * 0.3
                    let d = 54 + (130 + 40 * rand(i, 5)) * e
                    let q = CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d - 20 * e * e)
                    var s = ctx
                    s.addFilter(.shadow(color: tints[i % 4].opacity(0.9), radius: 5))
                    s.fill(star(q, (i % 2 == 0 ? 13 : 8) * (1 - bt)), with: .color(tints[i % 4]))
                }
            }
        }
    }
}
