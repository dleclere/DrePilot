import SwiftUI

extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double((hex >> 16) & 255) / 255,
                  green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255, opacity: 1)
    }
    static let ember = Color(hex: 0xff9257)
}

struct Mark: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "heat.waves").font(.system(size: 22, weight: .bold)).foregroundStyle(Color.copper)
            Text("DrePilot").font(.system(size: 22, weight: .semibold, design: .rounded))
        }.foregroundStyle(Color.ink)
    }
}

struct HeaterArt: View {
    var body: some View {
        ZStack {
            ForEach(0..<5) { index in
                Circle().stroke(Color(hex: 0xb85c2f).opacity(0.11), lineWidth: 1)
                    .frame(width: 208 + CGFloat(index * 51))
            }
            Ellipse().fill(.black.opacity(0.19)).blur(radius: 10).frame(width: 155, height: 21).offset(y: 121)
            ZStack {
                RoundedRectangle(cornerRadius: 31).fill(Color(hex: 0x35332e)).frame(width: 135, height: 52).offset(y: 96)
                RoundedRectangle(cornerRadius: 35)
                    .fill(LinearGradient(colors: [0x906a42,0xdcb388,0xffe5bd,0xdbaf76,0xa17141,0x6c4527].map(Color.init(hex:)),
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: 154, height: 226).offset(y: 3)
                RoundedRectangle(cornerRadius: 30)
                    .fill(LinearGradient(colors: [0x282522,0x59554d,0x38352e,0x211e1b].map(Color.init(hex:)),
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: 142, height: 197).offset(y: 12)
                Canvas { context, size in
                    for y in 0...37 {
                        for x in 0...26 {
                            let p = CGPoint(x: CGFloat(5*x) + (y.isMultiple(of: 2) ? 0 : 2.5), y: CGFloat(5*y))
                            let distance = hypot(p.x - size.width/2, p.y - size.height/2)
                            let shade = Color(hex: 0x150f0a)
                            context.fill(Path(ellipseIn: CGRect(origin: p, size: .init(width: 3.9, height: 3.9))), with: .color(shade))
                            context.fill(Path(ellipseIn: CGRect(x: p.x+0.4, y: p.y+0.3, width: 3, height: 3)),
                                         with: .color(.ember.opacity(max(0, 1 - distance / 76))))
                        }
                    }
                }.frame(width: 134, height: 188).clipShape(RoundedRectangle(cornerRadius: 26)).offset(y: 12)
                Capsule().fill(.black.opacity(0.9)).frame(width: 146, height: 38).offset(y: -97)
                HStack(spacing: 15) {
                    ForEach(["power", "minus", "plus", "clock"], id: \.self) {
                        Image(systemName: $0).foregroundStyle(.white.opacity(0.84)).font(.system(size: 10))
                    }
                }.scaleEffect(x: 1, y: 0.7).offset(y: -97)
                Text("21°").font(.system(size: 17, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white).frame(width: 52, height: 30).background(.black.opacity(0.87), in: Capsule()).offset(y: -52)
            }.shadow(color: Color(hex: 0x572709).opacity(0.13), radius: 9, y: 10)
        }.frame(width: 275, height: 290).accessibilityHidden(true)
    }
}

struct Dial: View {
    var value: String
    var caption: String
    var fraction: Double
    var bright: Bool
    var diameter: CGFloat = 231
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        ZStack {
            Canvas { context, size in
                let r = size.width / 2
                let tickColor = Color.primary.opacity(contrast == .increased ? 0.42 : 0.17)
                let hot = scheme == .dark ? Color.ember : Color(hex: 0xe3651b)
                let center = CGPoint(x: r, y: r)
                let fraction = max(0, min(1, fraction))
                for i in 0...72 {
                    let progress = Double(i)/72
                    let angle = (135 + 270 * progress) * Double.pi / 180
                    func point(_ distance: CGFloat) -> CGPoint {
                        .init(x: center.x + cos(angle)*distance, y: center.y + sin(angle)*distance)
                    }
                    var tick = Path()
                    tick.move(to: point(r - (i.isMultiple(of: 6) ? 21 : 14)))
                    tick.addLine(to: point(r - 5))
                    let active = progress <= fraction && bright
                    context.stroke(tick, with: .color(active ? hot : tickColor),
                                   style: .init(lineWidth: i.isMultiple(of: 6) ? 3 : 2, lineCap: .round))
                }
                if bright {
                    let a = (135 + 270 * fraction) * Double.pi / 180
                    let dot = CGRect(x: r + cos(a)*(r-12)-5, y: r + sin(a)*(r-12)-5, width: 10, height: 10)
                    context.fill(Path(ellipseIn: dot.insetBy(dx:-3,dy:-3)), with: .color(hot))
                    context.fill(Path(ellipseIn: dot), with: .color(.white))
                }
            }
            VStack(spacing: 6) {
                Text(caption).font(.system(size: min(16, max(12, diameter * 0.055)), weight: .medium)).foregroundStyle(.secondary)
                Text(value).font(.system(size: diameter * 0.235, weight: .medium, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).frame(width: diameter * 0.68)
                    .foregroundStyle(.primary).contentTransition(.numericText())
            }.offset(y: -4)
        }.frame(width: diameter, height: diameter)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(caption)
            .accessibilityValue(value)
    }
}
