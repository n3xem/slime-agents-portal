import AppKit
import SwiftUI

struct Summon: Identifiable {
    static let launch: Float = 0.5
    static let enter: Float = 0.6
    static let hold: Float = 2.2
    static let leave: Float = 0.45
    static let land: Float = 0.7
    static let total: Float = launch + enter + hold + leave + land
    static let fontName: String = {
        if let url = Bundle.module.url(forResource: "KouzanBrushFontGyousyo", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return NSFont(name: "KouzanBrushFontGyousyo", size: 12) != nil ? "KouzanBrushFontGyousyo" : "HiraMinProN-W6"
    }()

    let id: Int
    var age: Float
    let from: V2
}

struct SummonView: View {
    let world: World
    let summon: Summon

    private struct Pose {
        var c: CGPoint
        var r: CGFloat
        var yaw: CGFloat
        var stretch: CGFloat
        var kime: CGFloat
        var faceOn: CGFloat
        var tilt: CGFloat = 0
    }

    private func ease(_ t: CGFloat) -> CGFloat { t * t * (3 - 2 * t) }

    private func pose(_ age: CGFloat, size: CGSize, target: CGPoint, bodyR: CGFloat) -> Pose {
        let W = size.width, H = size.height
        let big = H * 0.3
        let launch = CGFloat(Summon.launch), enter = CGFloat(Summon.enter), hold = CGFloat(Summon.hold), leave = CGFloat(Summon.leave), land = CGFloat(Summon.land)
        let left = CGPoint(x: -big * 1.1, y: H * 0.52), right = CGPoint(x: W + big * 1.1, y: H * 0.52)
        let mid = CGPoint(x: W * 0.5, y: H * 0.52)
        if age < launch {
            let t = max(0, age / launch)
            let e = t * t
            let from = CGPoint(x: CGFloat(summon.from.x), y: CGFloat(summon.from.y))
            let x = from.x + (left.x - from.x) * e
            let y = from.y + (left.y - from.y) * ease(t) + sin(t * .pi) * H * 0.12
            return Pose(c: CGPoint(x: x, y: y), r: bodyR * 0.6 + (big * 0.8 - bodyR * 0.6) * e, yaw: -1.1, stretch: 1 + 0.25 * t, kime: 0, faceOn: 0.4)
        }
        if age < launch + enter {
            let t = (age - launch) / enter
            let u = t - 1
            let e = 1 + 2.4 * u * u * u + 1.4 * u * u
            return Pose(c: CGPoint(x: left.x + (mid.x - left.x) * e, y: mid.y), r: big * (0.8 + 0.56 * ease(t)),
                        yaw: -1.05 * (1 - min(1, e)), stretch: 1 + 0.35 * (1 - t), kime: 0, faceOn: 1, tilt: -0.24 * ease(t))
        }
        if age < launch + enter + hold {
            let h = age - launch - enter
            let settle = max(0, 1 - h / 0.1)
            return Pose(c: mid, r: big * 1.36, yaw: 0, stretch: 1 - 0.14 * settle * settle * cos(h * 40),
                        kime: ease(min(1, h / 0.09)), faceOn: 1, tilt: -0.24)
        }
        if age < launch + enter + hold + leave {
            let t = (age - launch - enter - hold) / leave
            let e = t * t * t
            return Pose(c: CGPoint(x: mid.x + (right.x - mid.x) * e - sin(min(1, t * 3) * .pi) * W * 0.02, y: mid.y), r: big * (1.36 - 0.56 * e),
                        yaw: 1.05 * min(1, t * 1.6), stretch: 1 + 0.4 * t, kime: max(0, 1 - t * 3), faceOn: 1, tilt: -0.24 * (1 - min(1, t * 2)))
        }
        let t = min(1, (age - launch - enter - hold - leave) / land)
        let e = 1 - pow(1 - t, 3)
        let x = right.x + (target.x - right.x) * e
        let y = right.y + (target.y - right.y) * e - sin(t * .pi) * H * 0.18
        return Pose(c: CGPoint(x: x, y: y), r: big * 0.8 + (bodyR - big * 0.8) * e, yaw: 1.05 * (1 - e), stretch: 1 + 0.2 * (1 - t), kime: 0, faceOn: 0.6)
    }

    private func rand(_ i: Int, _ k: Int) -> CGFloat {
        var x = UInt64(truncatingIfNeeded: summon.id &* 7919 &+ i &* 104_729 &+ k &* 1_299_709 &+ 17)
        x ^= x >> 31
        x = x &* 0x9e3779b97f4a7c15
        x ^= x >> 29
        return CGFloat(x % 10_000) / 10_000
    }

    private func brush(_ ctx: GraphicsContext, from a: CGPoint, to b: CGPoint, thickness: CGFloat, progress: CGFloat, seed: Int, color: Color) {
        guard progress > 0 else { return }
        let dx = b.x - a.x, dy = b.y - a.y
        let L = sqrt(dx * dx + dy * dy)
        let u = CGPoint(x: dx / L, y: dy / L), n = CGPoint(x: -u.y, y: u.x)
        let count = 30
        var path = Path()
        func point(_ s: CGFloat, _ v: CGFloat, _ i: Int) -> CGPoint {
            let f = s / L
            let wide = 0.72 + 0.28 * sin(.pi * min(1, f * 1.15)) + 0.05 * sin(f * 17 + CGFloat(seed))
            let off = thickness * 0.5 * v * wide + sin(f * .pi) * thickness * 0.1 + sin(f * 23 + CGFloat(i)) * thickness * 0.006
            return CGPoint(x: a.x + u.x * s + n.x * off, y: a.y + u.y * s + n.y * off)
        }
        for i in 0..<count {
            let v = (CGFloat(i) + 0.5) / CGFloat(count) * 2 - 1
            let edge = v * v
            let r0 = rand(i, seed), r1 = rand(i, seed + 1), r2 = rand(i, seed + 2)
            let s0 = L * (0.1 * edge + 0.05 * r0)
            let s1 = min(L * (0.99 - 0.1 * edge - 0.2 * r1 * r1), L * progress)
            guard s1 > s0 else { continue }
            let gap0 = L * (0.5 + 0.35 * r2), gap1 = gap0 + (r0 > 0.45 ? L * 0.1 * r1 : 0)
            let steps = 14
            var pen = false
            for k in 0...steps {
                let s = s0 + (s1 - s0) * CGFloat(k) / CGFloat(steps)
                if s > gap0 && s < gap1 { pen = false; continue }
                let q = point(s, v, i)
                if pen { path.addLine(to: q) } else { path.move(to: q); pen = true }
            }
        }
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: thickness / CGFloat(count) * 1.7, lineCap: .round, lineJoin: .round))
        let head = point(L * 0.05, 0, 0)
        var blob = ctx
        blob.translateBy(x: head.x, y: head.y)
        blob.rotate(by: .radians(atan2(u.y, u.x)))
        blob.fill(Path(ellipseIn: CGRect(x: -thickness * 0.2, y: -thickness * 0.3, width: thickness * 0.6, height: thickness * 0.6)), with: .color(color))
        let spray = max(0, min(1, (progress - 0.75) / 0.25))
        if spray > 0 {
            for i in 0..<12 {
                let r0 = rand(i, seed + 5), r1 = rand(i, seed + 6), r2 = rand(i, seed + 7)
                let s = L * (0.9 + 0.2 * r0 * spray)
                let q = point(s, (r1 * 2 - 1) * 1.5, i)
                let d = thickness * (0.02 + 0.06 * r2 * r2)
                ctx.fill(Path(ellipseIn: CGRect(x: q.x - d, y: q.y - d * 0.8, width: d * 2, height: d * 1.6)), with: .color(color))
            }
        }
    }

    private func stamp(_ ctx: GraphicsContext, _ string: String, at p: CGPoint, size: CGFloat, angle: CGFloat, t: CGFloat, color: Color, fit: CGFloat = .infinity) {
        guard t > 0 else { return }
        let s = min(1, t)
        let scale = 1 + 1.7 * pow(1 - s, 3)
        let resolved = ctx.resolve(Text(string).font(.custom(Summon.fontName, size: size)).foregroundColor(color))
        let width = resolved.measure(in: CGSize(width: 10_000, height: 10_000)).width
        let shrink = min(1, fit / max(1, width))
        var g = ctx
        g.opacity = Double(min(1, s * 3))
        g.translateBy(x: p.x, y: p.y)
        g.rotate(by: .radians(angle))
        g.scaleBy(x: scale * shrink, y: scale * shrink)
        let w = size * 0.032
        for i in 0..<12 {
            let a = CGFloat(i) / 12 * 2 * .pi
            g.draw(resolved, at: CGPoint(x: cos(a) * w, y: sin(a) * w * 0.8), anchor: .center)
        }
        g.draw(resolved, at: .zero, anchor: .center)
    }

    private func star(_ q: CGPoint, _ s: CGFloat, _ spin: CGFloat) -> Path {
        var path = Path()
        for i in 0..<8 {
            let a = CGFloat(i) * .pi / 4 + spin
            let rr = i % 2 == 0 ? s : s * 0.16
            let v = CGPoint(x: q.x + cos(a) * rr, y: q.y + sin(a) * rr)
            if i == 0 { path.move(to: v) } else { path.addLine(to: v) }
        }
        path.closeSubpath()
        return path
    }

    private func drawSlime(_ ctx: GraphicsContext, _ ps: Pose, color: V3, alpha: Double, face: Bool, time: CGFloat, wash: CGFloat) {
        var g = ctx
        if wash > 0 { g.addFilter(.saturation(Double(1 - 0.72 * wash))) }
        g.opacity = alpha
        g.translateBy(x: ps.c.x, y: ps.c.y)
        g.rotate(by: .radians(ps.tilt))
        g.translateBy(x: -ps.c.x, y: -ps.c.y)
        let R = ps.r
        let rx = R * ps.stretch * (0.93 + 0.07 * cos(ps.yaw)), ry = R / sqrt(ps.stretch)
        let c = ps.c
        let body = Path(ellipseIn: CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2))
        let light = Color(color, brightness: 1.55), mid = Color(color), dark = Color(color, brightness: 0.42)
        if face {
            var sh = g
            sh.addFilter(.blur(radius: R * 0.12))
            sh.fill(Path(ellipseIn: CGRect(x: c.x - rx * 0.9 + R * 0.1, y: c.y - ry * 0.85 + R * 0.22, width: rx * 1.8, height: ry * 1.8)), with: .color(.black.opacity(0.45)))
        }
        g.fill(body, with: .radialGradient(Gradient(stops: [.init(color: light, location: 0), .init(color: mid, location: 0.5), .init(color: dark, location: 1)]),
                                           center: CGPoint(x: c.x - rx * 0.32 - sin(ps.yaw) * rx * 0.2, y: c.y - ry * 0.38), startRadius: 0, endRadius: R * 1.5))
        guard face else { return }
        var inner = g
        inner.clip(to: body)
        var soft = inner
        soft.addFilter(.blur(radius: R * 0.09))
        soft.fill(Path(ellipseIn: CGRect(x: c.x - rx * 0.5, y: c.y + ry * 0.45, width: rx, height: ry * 0.5)), with: .color(light.opacity(0.5)))
        soft.stroke(body, with: .color(dark.opacity(0.7)), lineWidth: R * 0.1)
        var spec = inner
        spec.addFilter(.blur(radius: R * 0.03))
        spec.translateBy(x: c.x - rx * 0.4 - sin(ps.yaw) * rx * 0.15, y: c.y - ry * 0.5)
        spec.rotate(by: .radians(-0.55))
        spec.fill(Path(ellipseIn: CGRect(x: -rx * 0.3, y: -ry * 0.13, width: rx * 0.6, height: ry * 0.26)), with: .color(.white.opacity(0.85)))
        inner.fill(Path(ellipseIn: CGRect(x: c.x - rx * 0.66, y: c.y - ry * 0.2, width: R * 0.07, height: R * 0.07)), with: .color(.white.opacity(0.8)))
        g.stroke(body, with: .color(light.opacity(0.5)), lineWidth: R * 0.012)

        let ws = max(0.15, cos(ps.yaw))
        let fx = c.x + sin(ps.yaw) * rx * 0.62
        let ey = c.y - R * 0.06
        let ink = Color(red: 0.07, green: 0.05, blue: 0.12)
        let k = ps.kime
        var f = inner
        f.opacity = alpha * Double(ps.faceOn)
        for s: CGFloat in [-1, 1] {
            let ex = fx + s * R * 0.25 * ws
            let wink = s > 0 ? k : 0
            let eh = R * 0.125 * (1 - wink * 0.92) * (1 - 0.25 * k * (s < 0 ? 1 : 0))
            let ew = R * 0.085 * ws
            if wink > 0.6 {
                var arc = Path()
                arc.move(to: CGPoint(x: ex - ew * 1.4, y: ey))
                arc.addQuadCurve(to: CGPoint(x: ex + ew * 1.4, y: ey), control: CGPoint(x: ex, y: ey + R * 0.07))
                f.stroke(arc, with: .color(ink), style: StrokeStyle(lineWidth: R * 0.04, lineCap: .round))
            } else {
                f.fill(Path(ellipseIn: CGRect(x: ex - ew, y: ey - eh, width: ew * 2, height: eh * 2)), with: .color(ink))
                f.fill(Path(ellipseIn: CGRect(x: ex - ew * 0.55, y: ey - eh * 0.7, width: ew * 0.75, height: eh * 0.6)), with: .color(.white.opacity(0.95)))
            }
            var brow = Path()
            let lift = R * 0.05 * k * (s < 0 ? 1 : -0.4)
            brow.move(to: CGPoint(x: ex + s * R * 0.14 * ws, y: ey - R * 0.25 - lift))
            brow.addLine(to: CGPoint(x: ex - s * R * 0.1 * ws, y: ey - R * 0.16 + R * 0.03 * k))
            f.stroke(brow, with: .color(ink), style: StrokeStyle(lineWidth: R * 0.05, lineCap: .round))
            f.fill(Path(ellipseIn: CGRect(x: ex + s * R * 0.1 * ws - R * 0.09 * ws, y: ey + R * 0.13, width: R * 0.18 * ws, height: R * 0.07)),
                   with: .color(Color(red: 1, green: 0.4, blue: 0.55).opacity(0.3)))
        }
        var mouth = Path()
        let my = c.y + R * 0.22
        mouth.move(to: CGPoint(x: fx - R * 0.13 * ws, y: my))
        mouth.addQuadCurve(to: CGPoint(x: fx + R * (0.13 + 0.09 * k) * ws, y: my - R * 0.09 * k), control: CGPoint(x: fx + R * 0.04 * ws, y: my + R * (0.05 + 0.07 * k)))
        f.stroke(mouth, with: .color(ink), style: StrokeStyle(lineWidth: R * 0.042, lineCap: .round))
        if k > 0.25 {
            let q = CGPoint(x: fx + R * 0.36 * ws, y: ey - R * 0.1)
            var gl = g
            gl.addFilter(.shadow(color: .white, radius: R * 0.08))
            gl.fill(star(q, R * 0.34 * k, time * 1.5), with: .color(.white))
            gl.fill(star(q, R * 0.16 * k, -time * 2 + 0.4), with: .color(Color(red: 1, green: 0.95, blue: 0.7)))
        }
    }

    var body: some View {
        let b = world.body(summon.id)
        let color = b?.template.color ?? V3(0.6, 0.6, 0.6)
        let name = b?.displayName ?? ""
        let home = b.map { world.toScreen($0.homeTarget ?? $0.com) } ?? V2(0, 0)
        let bodyR = CGFloat((b?.radius ?? 54) * (b?.girth ?? 1) * world.zoom)
        return Canvas { ctx, size in
            let age = CGFloat(summon.age)
            guard age >= 0 else { return }
            let W = size.width, H = size.height
            let total = CGFloat(Summon.total), launch = CGFloat(Summon.launch), enter = CGFloat(Summon.enter), hold = CGFloat(Summon.hold), leave = CGFloat(Summon.leave)
            let fade = min(1, age / 0.3) * min(1, max(0, (total - age) / 0.35))
            let target = CGPoint(x: CGFloat(home.x), y: CGFloat(home.y))
            let ps = pose(age, size: size, target: target, bodyR: bodyR)
            let tint = Color(color, brightness: 1.3)

            let held = age - launch - enter
            let wash = max(0, min(1, held / 0.12)) * max(0, min(1, (hold + leave * 0.35 - held) / (leave * 0.35)))
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black.opacity((0.55 + 0.12 * wash) * fade)))
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.8, green: 0.7, blue: 0.52).opacity(0.14 * wash)))
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .radialGradient(Gradient(colors: [tint.opacity(0.28 * fade * (1 - 0.75 * wash)), tint.opacity(0)]), center: ps.c, startRadius: 0, endRadius: H * 0.9))

            let h = age - launch - enter
            let leaving = max(0, min(1, (h - hold) / leave))
            let entering = max(0, min(1, (age - launch) / enter))
            let travel = (1 - pow(1 - entering, 3)) * 1.5 + leaving * leaving * leaving * 1.8 + (age - max(0, min(hold, h))) * 0.05
            let lineFade = fade * (age > launch * 0.6 ? 1 : 0) * (h > 0 && h < hold ? max(0.3, 1 - h * 4) : 1)
            for i in 0..<34 {
                var h = UInt64(truncatingIfNeeded: i &* 7919 &+ summon.id &* 104_729)
                h ^= h >> 13; h = h &* 0x9e3779b97f4a7c15; h ^= h >> 29
                let r1 = CGFloat(h % 1000) / 1000, r2 = CGFloat((h >> 12) % 1000) / 1000, r3 = CGFloat((h >> 24) % 1000) / 1000
                let len = W * (0.12 + 0.3 * r2)
                let x = W + len - ((travel * (0.6 + r3) + r1).truncatingRemainder(dividingBy: 1)) * (W + len * 2)
                let y = H * r2 * 0.999 + (r1 - 0.5) * 30
                var line = Path()
                line.move(to: CGPoint(x: x, y: y))
                line.addLine(to: CGPoint(x: x + len, y: y))
                ctx.stroke(line, with: .linearGradient(Gradient(colors: [.white.opacity(0), (i % 3 == 0 ? tint : .white).opacity(0.55 * lineFade), .white.opacity(0)]),
                                                       startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x + len, y: y)),
                           lineWidth: 1 + 3 * r3)
            }

            for i in stride(from: 5, through: 1, by: -1) {
                let past = pose(max(0, age - CGFloat(i) * 0.028), size: size, target: target, bodyR: bodyR)
                drawSlime(ctx, past, color: color, alpha: 0.1 * Double(fade), face: false, time: age, wash: wash)
            }
            drawSlime(ctx, ps, color: color, alpha: Double(min(1, age / 0.12)), face: true, time: age, wash: wash)

            let bar = H * 0.1 * fade
            ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: bar)), with: .color(.black))
            ctx.fill(Path(CGRect(x: 0, y: H - bar, width: W, height: bar)), with: .color(.black))

            guard h > 0, leaving < 1 else { return }
            let burst = (h - 1.0) / 0.45
            if burst > 0 && burst < 1 {
                var rays = Path()
                for i in 0..<28 {
                    let a = CGFloat(i) / 28 * 2 * .pi + rand(i, 40) * 0.2
                    let r0 = ps.r * (1.25 + 0.5 * burst + 0.2 * rand(i, 41)), r1 = r0 + ps.r * (0.5 + 0.9 * rand(i, 42)) * (1 - burst * 0.5)
                    rays.move(to: CGPoint(x: ps.c.x + cos(a) * r0, y: ps.c.y + sin(a) * r0 * 0.8))
                    rays.addLine(to: CGPoint(x: ps.c.x + cos(a) * r1, y: ps.c.y + sin(a) * r1 * 0.8))
                }
                ctx.stroke(rays, with: .color(.white.opacity(Double(0.7 * (1 - burst)))), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }

            let hits: [CGFloat] = [0.1, 0.36, 0.66, 1.0]
            var shake = CGPoint.zero
            for (i, at) in hits.enumerated() where h > at {
                let d = (h - at) * 14
                shake.x += cos(d * 5 + CGFloat(i)) * exp(-d) * 9
                shake.y += sin(d * 6 + CGFloat(i) * 2) * exp(-d) * 7
            }
            var layer = ctx
            layer.opacity = Double(1 - leaving * 2.5 > 0 ? 1 - leaving * 2.5 : 0)
            layer.translateBy(x: shake.x + leaving * W * 0.2, y: shake.y)

            let paper = Color(red: 0.98, green: 0.96, blue: 0.9)
            let ink = Color(red: 0.08, green: 0.06, blue: 0.1)
            let red = Color(red: 0.82, green: 0.1, blue: 0.1)
            let thick = H * 0.28
            let a0 = CGPoint(x: W * 0.99, y: H * 0.17), a1 = CGPoint(x: W * 0.03, y: H * 0.28)
            let b0 = CGPoint(x: W * 0.01, y: H * 0.92), b1 = CGPoint(x: W * 0.98, y: H * 0.7)
            let pa = 1 - pow(1 - max(0, min(1, (h - 0.1) / 0.24)), 2)
            let pb = 1 - pow(1 - max(0, min(1, (h - 0.36) / 0.24)), 2)
            let drop = CGPoint(x: 7, y: 9)
            var under = layer
            under.translateBy(x: drop.x, y: drop.y)
            brush(under, from: a0, to: a1, thickness: thick, progress: pa, seed: 1, color: Color(color, brightness: 0.75))
            brush(under, from: b0, to: b1, thickness: thick, progress: pb, seed: 11, color: Color(color, brightness: 0.75))
            brush(layer, from: a0, to: a1, thickness: thick, progress: pa, seed: 1, color: paper)
            brush(layer, from: b0, to: b1, thickness: thick, progress: pb, seed: 11, color: paper)

            let angleA = atan2(a0.y - a1.y, a0.x - a1.x), angleB = atan2(b1.y - b0.y, b1.x - b0.x)
            let lengthA = a1.x - a0.x
            let centerA = CGPoint(x: a0.x + lengthA * 0.46, y: a0.y + (a1.y - a0.y) * 0.46 + thick * 0.07)
            stamp(layer, name, at: centerA, size: H * 0.21, angle: angleA, t: (h - 0.66) / 0.16, color: ink, fit: abs(lengthA) * 0.7)
            let splash = (h - 0.66) / 0.4
            if splash > 0 && splash < 1 {
                for i in 0..<14 {
                    let a = CGFloat(i) / 14 * 2 * .pi + rand(i, 50)
                    let d = thick * (0.7 + (1.2 + rand(i, 51)) * (1 - pow(1 - splash, 2)))
                    let r = thick * 0.035 * (1 - splash) * (0.5 + rand(i, 52))
                    let q = CGPoint(x: centerA.x + cos(a) * d * 1.8, y: centerA.y + sin(a) * d * 0.7)
                    layer.fill(Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: r * 2, height: r * 2)), with: .color(paper))
                }
            }

            let words: [(String, CGFloat, Color)] = [("た", 1, ink), ("だ", 1, ink), ("い", 1, ink), ("ま", 1, ink), ("参", 1.28, red), ("上", 1.28, red), ("！", 1.1, ink), ("！", 1.1, ink)]
            let unit = H * 0.148
            let span = words.reduce(0) { $0 + $1.1 } * unit * 0.98
            var along = -span / 2
            let centerB = CGPoint(x: b0.x + (b1.x - b0.x) * 0.47, y: b0.y + (b1.y - b0.y) * 0.47 + thick * 0.07)
            let landing = (h - 1.0) / 0.16
            let spread = 1 + 1.7 * pow(1 - max(0, min(1, landing)), 3)
            for (i, word) in words.enumerated() {
                let step = unit * 0.98 * word.1
                let d = (along + step / 2) * spread
                along += step
                let q = CGPoint(x: centerB.x + cos(angleB) * d, y: centerB.y + sin(angleB) * d)
                stamp(layer, word.0, at: q, size: unit * word.1, angle: angleB + (rand(i, 60) - 0.5) * 0.08, t: landing, color: word.2)
            }
        }
        .frame(width: CGFloat(world.size.x), height: CGFloat(world.size.y))
        .allowsHitTesting(false)
    }
}

struct SummonLayer: View {
    let world: World
    @ObservedObject var clock: FrameClock

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(world.summons) { s in
                SummonView(world: world, summon: s)
            }
        }
        .allowsHitTesting(false)
    }
}
