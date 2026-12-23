import SwiftUI

enum Light: String {
    case dawn = "Dawn", morning = "Morning", amber = "Amber"
    case dusk = "Dusk", moon = "Moon", midnight = "Midnight"

    init(hour: Int) {
        switch hour {
        case 5..<8: self = .dawn
        case 8..<12: self = .morning
        case 12..<17: self = .amber
        case 17..<20: self = .dusk
        case 20..<24: self = .moon
        default: self = .midnight
        }
    }

    var color: SIMD3<Float> {
        switch self {
        case .dawn: return [1, 0.79, 0.7]
        case .morning: return [1, 0.85, 0.59]
        case .amber: return [1, 0.54, 0.21]
        case .dusk: return [1, 0.55, 0.32]
        case .moon, .midnight: return [0.40, 0.63, 1]
        }
    }

    var power: Float {
        switch self {
        case .dawn, .dusk: return 0.50
        case .morning: return 0.73
        case .amber: return 0.86
        case .moon: return 0.68
        case .midnight: return 0.38
        }
    }
}

struct Wallpaper: View {
    let light: Light
    var body: some View {
        GeometryReader { frame in
            if light == .midnight {
                LinearGradient(colors: [.black, Color(red: 0.008, green: 0.025, blue: 0.057)],
                               startPoint: .top, endPoint: .bottom)
            } else {
                Image(light.rawValue).resizable().scaledToFill()
                    .frame(width: frame.size.width, height: frame.size.height)
                    .overlay(Color.black.opacity(light == .morning ? 0.18 : 0.05))
                    .clipped()
            }
        }
    }
}

struct WallClock: View {
    let time: String
    let light: Light
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { frame in
            let h = frame.size.height * 0.22
            let dim = light == .midnight
            let ink = dim ? Color(red: 0.69, green: 0.79, blue: 0.92) : Color.white
            let drift = reduceMotion ? 0 : sin(Double(Int(time.suffix(2)) ?? 0) * .pi / 15)
            ClockFace(time: time)
                .fill(LinearGradient(colors: [ink, ink.opacity(dim ? 0.48 : 0.94), ink],
                                     startPoint: .top, endPoint: .bottom),
                      style: FillStyle(eoFill: true))
                .frame(width: frame.size.width, height: h)
                .shadow(color: ink.opacity(dim ? 0.27 : 0.5), radius: h * 0.046)
                .shadow(color: .black.opacity(0.29), radius: h * 0.068, y: 2)
                .position(x: frame.size.width * (0.5 + 0.007 * drift),
                          y: frame.size.height * (0.456 + 0.01 * drift))
                .id(time)
                .transition(.opacity)
                .animation(reduceMotion ? nil : .easeInOut(duration: 1), value: time)
        }
        .accessibilityLabel(Text(time))
    }
}

// Custom high-contrast numerals on a 100-unit cap height. Optical spacing
// keeps the colon centred even with narrow 1s on one side of the clock.
private struct ClockFace: Shape {
    let time: String
    func path(in rect: CGRect) -> Path {
        var face = Path()
        let scale = rect.height / 100
        var x: CGFloat = rect.midX
        for (index, char) in time.enumerated() {
            let width: CGFloat = char == "1" ? 39 : 69
            if char == ":" {
                for y in [31.0, 69.0] {
                    face.addEllipse(in: CGRect(x: rect.midX - 3.15 * scale, y: (y-3.15)*scale,
                                               width: 6.3*scale, height: 6.3*scale))
                }
                x = rect.midX + 26 * scale
                continue
            }
            if index == 0 {
                x -= (26 + width + 11 + (time.dropFirst().first == "1" ? 39 : 69)) * scale
            }
            let transform = CGAffineTransform(translationX: x, y: 0).scaledBy(x: scale, y: scale)
            face.addPath(glyph(char), transform: transform)
            x += (width + 11) * scale
        }
        return face
    }

    private func glyph(_ digit: Character) -> Path {
        var p = Path()
        func m(_ x: CGFloat, _ y: CGFloat) { p.move(to: CGPoint(x: x, y: y)) }
        func l(_ x: CGFloat, _ y: CGFloat) { p.addLine(to: CGPoint(x: x, y: y)) }
        func c(_ a: CGFloat,_ b: CGFloat,_ d: CGFloat,_ e: CGFloat,_ x: CGFloat,_ y: CGFloat) {
            p.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: a, y: b), control2: CGPoint(x: d, y: e))
        }
        switch digit {
        case "0":
            p.addEllipse(in: CGRect(x: 0, y: -1, width: 69, height: 102))
            p.addEllipse(in: CGRect(x: 5.4, y: 0.7, width: 58.2, height: 98.6))
        case "1":
            m(1,15); c(10,13,17,8,24,0); l(25,0); l(25,87)
            c(25,98,27,98,38,99); l(38,100); l(5,100); l(5,99)
            c(17,98,19,98,19,87); l(19,10); c(13,14,7,16,1,16.5)
        case "2":
            m(4,23); c(10,7,22,-1,36,-1); c(53,-1,64,9,64,24)
            c(64,42,47,54,35,66); l(7,95); l(51,95)
            c(61,95,64,93,68,84); l(69,84); l(65,100); l(0,100)
            l(0,99); l(32,65); c(47,49,58,37,58,24)
            c(58,10,50,1,36,1); c(24,1,14,7,7,25)
        case "3":
            m(5,12); c(13,3,23,-1,34,-1); c(52,-1,61,8,61,20)
            c(61,34,50,42,38,45); c(54,45,67,54,67,70)
            c(67,89,52,101,32,101); c(18,101,6,96,0,84)
            l(3,82); c(10,94,18,99,32,99); c(49,99,61,87,61,70)
            c(61,52,47,44,24,47); l(24,45); c(45,44,55,36,55,20)
            c(55,8,47,1,34,1); c(23,1,14,5,7,15)
        case "4":
            m(49,0); l(51,0); l(51,68); l(68,68); l(68,71); l(51,71)
            l(51,100); l(45,100); l(45,71); l(0,71); l(0,69); p.closeSubpath()
            m(3,68); l(45,68); l(45,9)
        case "5":
            m(18,0); l(63,0); l(60,5); l(18,5); l(7,43)
            c(14,37,24,34,34,34); c(54,34,67,47,67,66)
            c(67,86,51,101,31,101); c(16,101,6,95,0,83); l(3,81)
            c(9,94,18,99,31,99); c(49,99,61,84,61,66)
            c(61,48,49,37,33,37); c(22,37,12,40,5,47); l(4,46)
        case "6", "9":
            m(62,-3); c(34,11,10,34,6,57); c(12,43,23,36,35,36)
            c(54,36,68,49,68,68); c(68,87,54,101,34,101)
            c(13,101,0,85,0,64); c(0,36,29,10,62,-4); p.closeSubpath()
            p.addEllipse(in: CGRect(x: 6, y: 38, width: 56, height: 61))
            if digit == "9" { return p.applying(CGAffineTransform(a: -1,b: 0,c: 0,d: -1,tx: 68,ty: 100)) }
        case "7":
            m(4,0); l(69,0); l(69,1); l(21,100); l(15,100); l(65,5)
            l(19,5); c(8,5,5,7,1,17); l(0,17)
        default:
            m(42,46); c(58,38,63,31,63,21); c(63,8,51,-1,35,-1)
            c(17,-1,5,9,5,22); c(5,33,12,42,26,49)
            c(9,56,0,65,0,77); c(0,91,14,101,34,101)
            c(54,101,68,90,68,75); c(68,62,59,54,42,46); p.closeSubpath()
            m(39,45); c(17,35,10,29,10,19); c(10,9,21,1,35,1)
            c(50,1,59,10,59,21); c(59,30,53,38,39,45); p.closeSubpath()
            m(29,50); c(52,61,63,67,63,79); c(63,90,51,99,34,99)
            c(16,99,5,90,5,77); c(5,66,12,57,29,50)
        }
        p.closeSubpath()
        return p
    }
}
