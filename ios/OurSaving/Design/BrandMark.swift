import SwiftUI

// gather. 的標誌：一株新芽（陶土葉 + 鼠尾草葉）、暖沙色土丘、一顆金色星星。
// 座標都在 100×100 的方格內，App 圖示也用同一份圖形產生（tools/make-icon.swift）。

/// 一片葉子：從 base 長到 tip，width 控制胖瘦，bulge 讓葉子偏向一側
struct LeafShape: Shape {
    var base: CGPoint
    var tip: CGPoint
    var width: CGFloat
    var bulge: CGFloat = 0.15

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 100
        let o = CGPoint(x: rect.midX - 50 * s, y: rect.midY - 50 * s)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }

        let dx = tip.x - base.x, dy = tip.y - base.y
        let len = max(0.001, sqrt(dx * dx + dy * dy))
        let nx = -dy / len, ny = dx / len // 法線
        func along(_ t: CGFloat, _ side: CGFloat) -> CGPoint {
            p(base.x + dx * t + nx * side, base.y + dy * t + ny * side)
        }
        var path = Path()
        path.move(to: p(base.x, base.y))
        path.addCurve(to: p(tip.x, tip.y),
                      control1: along(0.15, width * (1 + bulge)),
                      control2: along(0.85, width * 0.95))
        path.addCurve(to: p(base.x, base.y),
                      control1: along(0.75, -width * 0.55),
                      control2: along(0.25, -width * (0.6 - bulge)))
        path.closeSubpath()
        return path
    }
}

/// 四角星
struct SparkleShape: Shape {
    var center: CGPoint
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 100
        let o = CGPoint(x: rect.midX - 50 * s, y: rect.midY - 50 * s)
        let c = CGPoint(x: o.x + center.x * s, y: o.y + center.y * s)
        let r = radius * s, w = r * 0.18
        var path = Path()
        path.move(to: CGPoint(x: c.x, y: c.y - r))
        path.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: CGPoint(x: c.x + w, y: c.y - w))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: CGPoint(x: c.x + w, y: c.y + w))
        path.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: CGPoint(x: c.x - w, y: c.y + w))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: CGPoint(x: c.x - w, y: c.y - w))
        path.closeSubpath()
        return path
    }
}

/// 土丘：上緣拱起的弧形
struct MoundShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 100
        let o = CGPoint(x: rect.midX - 50 * s, y: rect.midY - 50 * s)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }
        var path = Path()
        path.move(to: p(16, 78))
        path.addQuadCurve(to: p(84, 78), control: p(50, 56))
        path.addQuadCurve(to: p(16, 78), control: p(50, 69))
        path.closeSubpath()
        return path
    }
}

/// 莖
struct StemShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 100
        let o = CGPoint(x: rect.midX - 50 * s, y: rect.midY - 50 * s)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }
        var path = Path()
        path.move(to: p(50.5, 68))
        path.addQuadCurve(to: p(49.5, 55), control: p(51.2, 61))
        return path.strokedPath(StrokeStyle(lineWidth: 2.6 * s, lineCap: .round))
    }
}

/// 完整標誌（可放大縮小，正方形）
struct BrandMark: View {
    var showStar = true

    var body: some View {
        ZStack {
            MoundShape().fill(Color.sand)
            StemShape().fill(Color.terracotta.opacity(0.9))
            LeafShape(base: CGPoint(x: 49.5, y: 58), tip: CGPoint(x: 18, y: 31), width: 18, bulge: 0.3)
                .fill(Color.terracotta)
            LeafShape(base: CGPoint(x: 50, y: 60), tip: CGPoint(x: 80, y: 37), width: 12, bulge: 0.15)
                .fill(Color.sage)
            if showStar {
                SparkleShape(center: CGPoint(x: 76, y: 14), radius: 8).fill(Color.gold)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// 文字商標「gather.」
struct Wordmark: View {
    var size: CGFloat = 44
    var body: some View {
        Text("gather.")
            .font(.system(size: size, weight: .semibold, design: .serif))
            .foregroundStyle(Color.cocoa)
    }
}

#Preview {
    VStack(spacing: 20) {
        BrandMark().frame(width: 220)
        Wordmark()
    }
    .padding()
    .background(Color.oat)
}
