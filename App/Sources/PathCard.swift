#if os(tvOS)
import BlinkengraphsCore
import SwiftUI

/// The Path (spec rules/path.md): this device, the Gateway, the ISP and the target in one line.
/// Each segment takes the color of the stop it reaches, so where the loss starts shows where
/// the fault is.
struct PathCard: View {
    /// Nil until a Probe past the Gateway reports. The card is there from the start, or it would
    /// push the Latency chart down a second after launch (ADR 0030).
    let line: PathLine?
    /// The Link the line runs on, under this device's name.
    let link: String?
    @Environment(\.palette) private var palette

    var body: some View {
        Card(title: "Path", accent: palette.color("color.section.network")) {
            VStack(spacing: 6) {
                let stops = line?.stops ?? []
                let dot = 5 * Platform.textScale
                Canvas { ctx, size in
                    let x = { (i: Int) in size.width * (CGFloat(i) + 0.5) / CGFloat(stops.count) }
                    let y = size.height / 2
                    for i in stops.indices.dropFirst() {
                        var p = Path()
                        p.move(to: CGPoint(x: x(i - 1), y: y))
                        p.addLine(to: CGPoint(x: x(i), y: y))
                        ctx.stroke(p, with: .color(palette.severity(stops[i].severity).opacity(0.6)), lineWidth: 2 * Platform.textScale)
                    }
                    if stops.isEmpty {
                        ctx.fill(Path(CGRect(x: 0, y: y - Platform.textScale, width: size.width, height: 2 * Platform.textScale)),
                                 with: .color(palette.textWeak.opacity(0.2)))
                    }
                    for (i, s) in stops.enumerated() {
                        let r = CGRect(x: x(i) - dot, y: y - dot, width: dot * 2, height: dot * 2)
                        ctx.fill(Path(ellipseIn: r), with: .color(palette.severity(s.severity)))
                    }
                }
                .frame(height: dot * 2 + 2)
                HStack(alignment: .top, spacing: 4) {
                    if stops.isEmpty {
                        // Both lines of a stop, so the card keeps its height when they arrive.
                        VStack(spacing: 2) {
                            Text("Measuring…").font(.caption.weight(.semibold))
                            Text(" ").font(.caption2)
                        }
                        .foregroundStyle(palette.textWeak)
                        .frame(maxWidth: .infinity)
                    }
                    ForEach(Array(stops.enumerated()), id: \.offset) { _, s in
                        VStack(spacing: 2) {
                            Text(name(s)).font(.caption.weight(.semibold)).foregroundStyle(palette.text)
                            Text(detail(s)).font(.caption2).monospacedDigit().foregroundStyle(palette.textWeak)
                        }
                        .lineLimit(1).minimumScaleFactor(0.8).truncationMode(.middle)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(line.map { $0.stops.map { "\(name($0)) \(detail($0))" }.joined(separator: ", ") } ?? "Measuring")
        }
    }

    /// Whether the card shows: with a Path, or while one is on its way.
    static func shows(_ line: PathLine?, on d: Dashboard) -> Bool {
        line != nil || d.live && d.path.satisfied && !d.diagnosticsOff
            && d.layout.entries.contains { $0.role?.isInternet == true }
    }

    private func name(_ s: PathLine.Stop) -> String {
        switch s.kind {
        case .device: Platform.deviceName
        case .gateway: "Gateway"
        case .isp: "ISP"
        case .target: s.label ?? "Internet"
        }
    }

    private func detail(_ s: PathLine.Stop) -> String {
        guard let loss = s.loss else { return link ?? "" }
        return "\(s.rttMs.map { "\(RTT.display($0)) ms" } ?? "—") · \(percent(loss))"
    }
}
#endif
