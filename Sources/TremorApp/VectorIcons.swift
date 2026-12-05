import AppKit
import CoreGraphics
import TremorCore

enum VectorIcons {
    static func statusColor(for state: SignalState) -> NSColor {
        switch state {
        case .calibrating:
            return NSColor.secondaryLabelColor
        case .stable:
            return NSColor(srgbRed: 0.06, green: 0.73, blue: 0.51, alpha: 1.0) // Emerald #10B981
        case .tremor:
            return NSColor(srgbRed: 0.96, green: 0.62, blue: 0.04, alpha: 1.0) // Amber #F59E0B
        case .dropImminent, .offline:
            return NSColor(srgbRed: 0.94, green: 0.27, blue: 0.27, alpha: 1.0) // Coral #EF4444
        }
    }

    static func badgeBackgroundColor(for state: SignalState) -> NSColor {
        switch state {
        case .calibrating:
            return NSColor.labelColor.withAlphaComponent(0.08)
        case .stable:
            return statusColor(for: .stable).withAlphaComponent(0.15)
        case .tremor:
            return statusColor(for: .tremor).withAlphaComponent(0.17)
        case .dropImminent, .offline:
            return statusColor(for: .dropImminent).withAlphaComponent(0.18)
        }
    }

    /// Vector geometry matching `Assets/TremorIcon.svg` in a 24x24 normalized box.
    static func drawTremorMark(in rect: CGRect, color: NSColor, lineWidth: CGFloat) {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        let ox = rect.minX
        let oy = rect.minY

        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            // Convert SVG top-down coordinates (y=0 top) to AppKit bottom-up coordinates
            CGPoint(x: ox + x * sx, y: oy + (24.0 - y) * sy)
        }

        let path = NSBezierPath()
        path.lineWidth = lineWidth
        path.lineCapStyle = .round
        path.lineJoinStyle = .round

        path.move(to: pt(2.5, 13.0))
        path.line(to: pt(6.5, 13.0))
        path.line(to: pt(8.2, 15.6))
        path.line(to: pt(11.3, 4.8))
        path.line(to: pt(14.4, 18.2))
        path.line(to: pt(16.5, 10.6))
        path.line(to: pt(18.1, 13.0))
        path.line(to: pt(21.5, 13.0))

        color.setStroke()
        path.stroke()

        let dotRadius = 1.45 * min(sx, sy)
        let dotCenter = pt(21.5, 13.0)
        let dotRect = CGRect(
            x: dotCenter.x - dotRadius,
            y: dotCenter.y - dotRadius,
            width: dotRadius * 2,
            height: dotRadius * 2
        )
        color.setFill()
        NSBezierPath(ovalIn: dotRect).fill()
    }

    static func headerMarkImage(for state: SignalState, size: CGSize = CGSize(width: 18, height: 18)) -> NSImage {
        let image = NSImage(size: size, flipped: false) { bounds in
            let color = VectorIcons.statusColor(for: state)
            VectorIcons.drawTremorMark(in: bounds.insetBy(dx: 0.5, dy: 0.5), color: color, lineWidth: 1.8)
            return true
        }
        image.isTemplate = false
        return image
    }

    static func menuBarImage(
        samples: [ProbeSample],
        state: SignalState,
        mode: MenuBarDisplayMode
    ) -> NSImage {
        switch mode {
        case .iconAndMs, .iconOnly:
            let size = CGSize(width: 18, height: 18)
            let useTemplate = (state == .calibrating || state == .stable)
            let image = NSImage(size: size, flipped: false) { bounds in
                let color: NSColor = useTemplate ? .black : VectorIcons.statusColor(for: state)
                VectorIcons.drawTremorMark(in: bounds.insetBy(dx: 0.5, dy: 0.5), color: color, lineWidth: 1.65)
                return true
            }
            image.isTemplate = useTemplate
            return image

        case .sparklineAndMs:
            let recent = Array(samples.suffix(18))
            let size = CGSize(width: 34, height: 18)
            let useTemplate = (state == .calibrating || state == .stable)

            let image = NSImage(size: size, flipped: false) { bounds in
                if recent.count < 2 {
                    let color: NSColor = useTemplate ? .black : VectorIcons.statusColor(for: state)
                    VectorIcons.drawTremorMark(
                        in: CGRect(x: 8, y: 0, width: 18, height: 18),
                        color: color,
                        lineWidth: 1.6
                    )
                    return true
                }

                let inset = bounds.insetBy(dx: 1.5, dy: 2.5)
                let validRtts = recent.compactMap(\.rttMs)
                let maxCeiling = max(80.0, (validRtts.max() ?? 80.0) * 1.15)
                let stepX = inset.width / CGFloat(max(1, recent.count - 1))

                let waveColor: NSColor = useTemplate ? .black : VectorIcons.statusColor(for: state)
                let dropColor: NSColor = useTemplate
                    ? NSColor.black.withAlphaComponent(0.45)
                    : VectorIcons.statusColor(for: .dropImminent)

                // Draw baseline micro-guide
                let guidePath = NSBezierPath()
                guidePath.move(to: CGPoint(x: inset.minX, y: inset.minY + 1))
                guidePath.line(to: CGPoint(x: inset.maxX, y: inset.minY + 1))
                guidePath.lineWidth = 0.6
                waveColor.withAlphaComponent(0.22).setStroke()
                guidePath.stroke()

                var segmentPath = NSBezierPath()
                segmentPath.lineWidth = 1.5
                segmentPath.lineCapStyle = .round
                segmentPath.lineJoinStyle = .round
                var segmentHasPoint = false
                var lastValidPoint: CGPoint?

                for (idx, sample) in recent.enumerated() {
                    let x = inset.minX + CGFloat(idx) * stepX
                    if let rtt = sample.rttMs {
                        let normalized = min(1.0, max(0.0, rtt / maxCeiling))
                        let y = inset.minY + CGFloat(normalized) * inset.height
                        let pt = CGPoint(x: x, y: y)
                        if !segmentHasPoint {
                            segmentPath.move(to: pt)
                            segmentHasPoint = true
                        } else {
                            segmentPath.line(to: pt)
                        }
                        lastValidPoint = pt
                    } else {
                        if segmentHasPoint {
                            waveColor.setStroke()
                            segmentPath.stroke()
                            segmentPath = NSBezierPath()
                            segmentPath.lineWidth = 1.5
                            segmentPath.lineCapStyle = .round
                            segmentPath.lineJoinStyle = .round
                            segmentHasPoint = false
                        }
                        // Draw small vertical loss tick
                        let tick = NSBezierPath()
                        tick.lineWidth = 1.4
                        tick.lineCapStyle = .round
                        tick.move(to: CGPoint(x: x, y: inset.minY + 1))
                        tick.line(to: CGPoint(x: x, y: inset.maxY - 1))
                        dropColor.setStroke()
                        tick.stroke()
                    }
                }

                if segmentHasPoint {
                    waveColor.setStroke()
                    segmentPath.stroke()
                }

                if let dot = lastValidPoint {
                    let r: CGFloat = 1.8
                    let dotRect = CGRect(x: dot.x - r, y: dot.y - r, width: r * 2, height: r * 2)
                    waveColor.setFill()
                    NSBezierPath(ovalIn: dotRect).fill()
                }

                return true
            }
            image.isTemplate = useTemplate
            return image
        }
    }
}
