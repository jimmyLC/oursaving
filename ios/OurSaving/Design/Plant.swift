import SwiftUI

/// 在 100×100 方格裡畫圖的通用形狀
struct UnitShape: Shape {
    nonisolated(unsafe) let draw: (_ p: (CGFloat, CGFloat) -> CGPoint, _ s: CGFloat) -> Path

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 100
        let o = CGPoint(x: rect.midX - 50 * s, y: rect.midY - 50 * s)
        return draw({ CGPoint(x: o.x + $0 * s, y: o.y + $1 * s) }, s)
    }
}

/// 莖：from 到 to，中間往 bend 彎
func stem(from a: CGPoint, to b: CGPoint, bend: CGFloat = 1.5, width: CGFloat = 2.6) -> UnitShape {
    UnitShape { p, s in
        var path = Path()
        path.move(to: p(a.x, a.y))
        path.addQuadCurve(to: p(b.x, b.y), control: p((a.x + b.x) / 2 + bend, (a.y + b.y) / 2))
        return path.strokedPath(StrokeStyle(lineWidth: width * s, lineCap: .round))
    }
}

/// 隨存款進度長大的植物：種子 → 冒芽 → 幼苗 → 茁壯 → 結花苞 → 開花
struct PlantView: View {
    var stage: GrowthStage

    var body: some View {
        ZStack {
            MoundShape().fill(Color.sand)
            switch stage {
            case .seed: seed
            case .sprout: sprout
            case .seedling: seedling
            case .growing: growing(bud: false)
            case .bud: growing(bud: true)
            case .bloom: bloom
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private var seed: some View {
        ZStack {
            Ellipse().fill(Color.terracotta)
                .rotationEffect(.degrees(-20))
                .modifier(UnitPlace(x: 50, y: 63, w: 16, h: 11))
            UnitShape { p, s in
                var path = Path()
                path.move(to: p(46, 62))
                path.addQuadCurve(to: p(53, 59.5), control: p(49, 59))
                return path.strokedPath(StrokeStyle(lineWidth: 1.2 * s, lineCap: .round))
            }
            .fill(Color.oat.opacity(0.6))
        }
    }

    private var sprout: some View {
        ZStack {
            stem(from: CGPoint(x: 50, y: 68), to: CGPoint(x: 50, y: 57), bend: 1).fill(Color.terracotta.opacity(0.9))
            LeafShape(base: CGPoint(x: 50, y: 57), tip: CGPoint(x: 38, y: 48), width: 6, bulge: 0.3).fill(Color.terracotta)
            LeafShape(base: CGPoint(x: 50, y: 57), tip: CGPoint(x: 61, y: 49), width: 5, bulge: 0.2).fill(Color.sage)
        }
    }

    private var seedling: some View {
        ZStack {
            stem(from: CGPoint(x: 50.5, y: 68), to: CGPoint(x: 49.5, y: 55)).fill(Color.terracotta.opacity(0.9))
            LeafShape(base: CGPoint(x: 49.5, y: 58), tip: CGPoint(x: 18, y: 31), width: 18, bulge: 0.3).fill(Color.terracotta)
            LeafShape(base: CGPoint(x: 50, y: 60), tip: CGPoint(x: 80, y: 37), width: 12, bulge: 0.15).fill(Color.sage)
        }
    }

    private func growing(bud: Bool) -> some View {
        ZStack {
            stem(from: CGPoint(x: 50.5, y: 68), to: CGPoint(x: 50, y: bud ? 26 : 32), bend: 2).fill(Color.sage)
            LeafShape(base: CGPoint(x: 50, y: 60), tip: CGPoint(x: 17, y: 46), width: 14, bulge: 0.3).fill(Color.terracotta)
            LeafShape(base: CGPoint(x: 50.5, y: 62), tip: CGPoint(x: 83, y: 49), width: 12, bulge: 0.2).fill(Color.sage)
            LeafShape(base: CGPoint(x: 50.5, y: 46), tip: CGPoint(x: 24, y: 29), width: 11, bulge: 0.3).fill(Color.sage)
            LeafShape(base: CGPoint(x: 50.5, y: 48), tip: CGPoint(x: 78, y: 31), width: 12, bulge: 0.25).fill(Color.terracotta)
            if bud {
                LeafShape(base: CGPoint(x: 50, y: 28), tip: CGPoint(x: 50, y: 12), width: 6, bulge: 0.5).fill(Color.terracotta)
                LeafShape(base: CGPoint(x: 50, y: 28), tip: CGPoint(x: 44, y: 20), width: 2.5).fill(Color.sage)
                LeafShape(base: CGPoint(x: 50, y: 28), tip: CGPoint(x: 56, y: 20), width: 2.5).fill(Color.sage)
            }
        }
    }

    private var bloom: some View {
        ZStack {
            growing(bud: false)
            ForEach(0..<6) { i in
                let angle = Double(i) / 6 * 2 * .pi
                LeafShape(base: CGPoint(x: 50, y: 24),
                          tip: CGPoint(x: 50 + 13 * cos(angle), y: 24 + 13 * sin(angle)),
                          width: 6, bulge: 0.4)
                    .fill(i.isMultiple(of: 2) ? Color.terracotta : Color(hex: 0xD99C7E))
            }
            Circle().fill(Color.gold).modifier(UnitPlace(x: 50, y: 24, w: 8, h: 8))
            SparkleShape(center: CGPoint(x: 80, y: 12), radius: 6).fill(Color.gold)
            SparkleShape(center: CGPoint(x: 20, y: 18), radius: 4).fill(Color.gold.opacity(0.8))
        }
    }
}

/// 把一個 view 放在 100×100 方格裡的某個位置、某個大小
struct UnitPlace: ViewModifier {
    var x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat
    func body(content: Content) -> some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height) / 100
            content
                .frame(width: w * s, height: h * s)
                .position(x: geo.size.width / 2 + (x - 50) * s, y: geo.size.height / 2 + (y - 50) * s)
        }
    }
}

#Preview {
    LazyVGrid(columns: Array(repeating: GridItem(), count: 3)) {
        ForEach(GrowthStage.allCases, id: \.self) { s in
            VStack { PlantView(stage: s).frame(width: 110); Text(s.name) }
        }
    }
    .padding()
    .background(Color.oat)
}
