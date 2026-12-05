import AppKit
import CoreGraphics
import TremorCore

/// Live CoreGraphics latency seismograph with baseline reference, drop markers, and hover inspection.
@MainActor
final class SeismographView: NSView {
    private var samples: [ProbeSample] = []
    private var prediction: DropPrediction = .initial
    private var hoveredIndex: Int?
    private var trackingArea: NSTrackingArea?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(samples: [ProbeSample], prediction: DropPrediction) {
        self.samples = Array(samples.suffix(60))
        self.prediction = prediction
        if let hoveredIndex, hoveredIndex >= self.samples.count {
            self.hoveredIndex = nil
        }
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        guard !samples.isEmpty else { return }
        let local = convert(event.locationInWindow, from: nil)
        let plot = plotRect()
        guard plot.contains(local), samples.count > 1 else {
            if hoveredIndex != nil {
                hoveredIndex = nil
                needsDisplay = true
            }
            return
        }

        let ratio = (local.x - plot.minX) / plot.width
        let index = max(0, min(samples.count - 1, Int((ratio * CGFloat(samples.count - 1)).rounded())))
        if hoveredIndex != index {
            hoveredIndex = index
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredIndex != nil {
            hoveredIndex = nil
            needsDisplay = true
        }
    }

    private func plotRect() -> CGRect {
        bounds.insetBy(dx: 12, dy: 14)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // Instrument card well background
        let wellPath = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let wellFill = isDark
            ? NSColor(white: 0.08, alpha: 0.55)
            : NSColor(white: 0.96, alpha: 0.78)
        let borderColor = NSColor.separatorColor.withAlphaComponent(isDark ? 0.40 : 0.55)

        wellFill.setFill()
        wellPath.fill()
        borderColor.setStroke()
        wellPath.lineWidth = 1.0
        wellPath.stroke()

        let plot = plotRect()
        guard plot.width > 10, plot.height > 10 else { return }

        // Determine dynamic ceiling
        let validRtts = samples.compactMap(\.rttMs)
        let maxRtt = validRtts.max() ?? 40.0
        let baseline = prediction.baselineMs ?? 25.0
        let ceiling = max(80.0, ceil(max(maxRtt, baseline * 2.0) * 1.18 / 20.0) * 20.0)

        func yFor(_ rttMs: Double) -> CGFloat {
            let clamped = min(1.0, max(0.0, rttMs / ceiling))
            return plot.maxY - CGFloat(clamped) * plot.height
        }

        // Subtle horizontal gridlines
        let gridLevels: [Double] = [0.25, 0.5, 0.75]
        ctx.saveGState()
        for level in gridLevels {
            let y = plot.maxY - CGFloat(level) * plot.height
            let grid = NSBezierPath()
            grid.move(to: CGPoint(x: plot.minX, y: y))
            grid.line(to: CGPoint(x: plot.maxX, y: y))
            grid.lineWidth = 0.75
            NSColor.separatorColor.withAlphaComponent(0.20).setStroke()
            grid.stroke()
        }
        ctx.restoreGState()

        // Scale ceiling label in top-left
        let ceilingText = "\(Int(ceiling)) ms"
        let monoAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .medium),
            .foregroundColor: NSColor.tertiaryLabelColor
        ]
        ceilingText.draw(at: CGPoint(x: plot.minX, y: plot.minY - 8), withAttributes: monoAttrs)

        // Past baseline dashed reference line
        if let base = prediction.baselineMs {
            let baseY = yFor(base)
            ctx.saveGState()
            let baseLine = NSBezierPath()
            baseLine.move(to: CGPoint(x: plot.minX, y: baseY))
            baseLine.line(to: CGPoint(x: plot.maxX, y: baseY))
            baseLine.setLineDash([3.5, 3.5], count: 2, phase: 0)
            baseLine.lineWidth = 1.0
            NSColor.secondaryLabelColor.withAlphaComponent(0.45).setStroke()
            baseLine.stroke()
            ctx.restoreGState()

            let baseTag = "avg \(Int(base.rounded())) ms"
            let tagSize = baseTag.size(withAttributes: monoAttrs)
            let tagY = max(plot.minY - 4, min(plot.maxY - tagSize.height, baseY - tagSize.height - 1))
            baseTag.draw(
                at: CGPoint(x: plot.maxX - tagSize.width, y: tagY),
                withAttributes: monoAttrs
            )
        }

        guard !samples.isEmpty else {
            let emptyText = "Waiting for first packet..."
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
                .foregroundColor: NSColor.secondaryLabelColor
            ]
            let size = emptyText.size(withAttributes: attrs)
            emptyText.draw(
                at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2),
                withAttributes: attrs
            )
            return
        }

        let count = samples.count
        let slotCount = max(1, count - 1)
        let stepX = plot.width / CGFloat(slotCount)
        let strokeColor = VectorIcons.statusColor(for: prediction.state)
        let dropColor = VectorIcons.statusColor(for: .dropImminent)

        // Build continuous waveform segments split by packet timeouts (`rttMs == nil`)
        var segments: [[CGPoint]] = []
        var currentSegment: [CGPoint] = []
        var dropXs: [CGFloat] = []

        for (index, sample) in samples.enumerated() {
            let x = count == 1 ? plot.maxX : plot.minX + CGFloat(index) * stepX
            if let rtt = sample.rttMs {
                currentSegment.append(CGPoint(x: x, y: yFor(rtt)))
            } else {
                if !currentSegment.isEmpty {
                    segments.append(currentSegment)
                    currentSegment = []
                }
                dropXs.append(x)
            }
        }
        if !currentSegment.isEmpty {
            segments.append(currentSegment)
        }

        // Draw drop markers (coral dashed verticals)
        for dropX in dropXs {
            ctx.saveGState()
            let bar = NSBezierPath()
            bar.move(to: CGPoint(x: dropX, y: plot.minY + 4))
            bar.line(to: CGPoint(x: dropX, y: plot.maxY))
            bar.lineWidth = 1.6
            bar.setLineDash([2.5, 2.5], count: 2, phase: 0)
            dropColor.withAlphaComponent(0.70).setStroke()
            bar.stroke()
            ctx.restoreGState()
        }

        // Draw gradient fill + smooth waveform for each valid segment
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        for seg in segments where seg.count >= 2 {
            let fillPath = NSBezierPath()
            fillPath.move(to: CGPoint(x: seg.first!.x, y: plot.maxY))
            for pt in seg {
                fillPath.line(to: pt)
            }
            fillPath.line(to: CGPoint(x: seg.last!.x, y: plot.maxY))
            fillPath.close()

            ctx.saveGState()
            fillPath.addClip()
            let topColor = strokeColor.withAlphaComponent(0.28).cgColor
            let bottomColor = strokeColor.withAlphaComponent(0.0).cgColor
            if let gradient = CGGradient(
                colorsSpace: colorSpace,
                colors: [topColor, bottomColor] as CFArray,
                locations: [0.0, 1.0]
            ) {
                ctx.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: plot.minY),
                    end: CGPoint(x: 0, y: plot.maxY),
                    options: []
                )
            }
            ctx.restoreGState()

            let line = NSBezierPath()
            line.lineWidth = 2.0
            line.lineCapStyle = .round
            line.lineJoinStyle = .round
            line.move(to: seg[0])
            for pt in seg.dropFirst() {
                line.line(to: pt)
            }
            strokeColor.setStroke()
            line.stroke()
        }

        // Live trailing phosphor dot
        if let lastSample = samples.last, let lastRtt = lastSample.rttMs {
            let endPt = CGPoint(x: plot.maxX, y: yFor(lastRtt))
            let haloRect = CGRect(x: endPt.x - 5.5, y: endPt.y - 5.5, width: 11, height: 11)
            strokeColor.withAlphaComponent(0.26).setFill()
            NSBezierPath(ovalIn: haloRect).fill()

            let coreRect = CGRect(x: endPt.x - 2.8, y: endPt.y - 2.8, width: 5.6, height: 5.6)
            strokeColor.setFill()
            NSBezierPath(ovalIn: coreRect).fill()
        }

        // Hover crosshair + compact readout pill
        if let hoveredIndex, hoveredIndex < samples.count {
            let sample = samples[hoveredIndex]
            let hx = count == 1 ? plot.maxX : plot.minX + CGFloat(hoveredIndex) * stepX

            let crosshair = NSBezierPath()
            crosshair.move(to: CGPoint(x: hx, y: plot.minY))
            crosshair.line(to: CGPoint(x: hx, y: plot.maxY))
            crosshair.lineWidth = 1.0
            NSColor.labelColor.withAlphaComponent(0.32).setStroke()
            crosshair.stroke()

            if let rtt = sample.rttMs {
                let hy = yFor(rtt)
                let ring = CGRect(x: hx - 3.5, y: hy - 3.5, width: 7, height: 7)
                NSColor.controlBackgroundColor.setFill()
                NSBezierPath(ovalIn: ring).fill()
                strokeColor.setStroke()
                let ringPath = NSBezierPath(ovalIn: ring)
                ringPath.lineWidth = 1.8
                ringPath.stroke()
            }

            let ageSeconds = max(0, Int(Date().timeIntervalSince(sample.timestamp).rounded()))
            let ageLabel = ageSeconds == 0 ? "now" : "-\(ageSeconds)s"
            let labelText: String
            if let rtt = sample.rttMs {
                if let base = prediction.baselineMs {
                    let diff = rtt - base
                    let sign = diff >= 0 ? "+" : ""
                    labelText = "\(Int(rtt.rounded())) ms (\(sign)\(Int(diff.rounded()))) · \(ageLabel)"
                } else {
                    labelText = "\(Int(rtt.rounded())) ms · \(ageLabel)"
                }
            } else {
                labelText = "Timeout · \(ageLabel)"
            }

            let pillAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold),
                .foregroundColor: NSColor.labelColor
            ]
            let textSize = labelText.size(withAttributes: pillAttrs)
            let pillWidth = textSize.width + 12
            let pillHeight = textSize.height + 6
            let preferredX = hx - pillWidth / 2
            let pillX = max(plot.minX, min(plot.maxX - pillWidth, preferredX))
            let pillRect = CGRect(x: pillX, y: 6, width: pillWidth, height: pillHeight)

            let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 5, yRadius: 5)
            NSColor.controlBackgroundColor.withAlphaComponent(0.92).setFill()
            pillPath.fill()
            NSColor.separatorColor.withAlphaComponent(0.6).setStroke()
            pillPath.lineWidth = 0.8
            pillPath.stroke()

            labelText.draw(
                at: CGPoint(x: pillRect.minX + 6, y: pillRect.minY + 3),
                withAttributes: pillAttrs
            )
        }
    }
}
