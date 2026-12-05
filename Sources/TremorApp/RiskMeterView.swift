import AppKit
import TremorCore

/// Compact horizontal drop-risk gauge + primary diagnostic reason caption.
@MainActor
final class RiskMeterView: NSView {
    private var prediction: DropPrediction = .initial

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(prediction: DropPrediction) {
        self.prediction = prediction
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let accentColor = VectorIcons.statusColor(for: prediction.state)
        let scoreAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: prediction.state == .calibrating ? NSColor.secondaryLabelColor : accentColor
        ]

        "Drop Risk".draw(at: CGPoint(x: 0, y: 0), withAttributes: titleAttrs)

        let scoreString = "\(prediction.riskScore)%"
        let scoreSize = scoreString.size(withAttributes: scoreAttrs)
        scoreString.draw(at: CGPoint(x: bounds.width - scoreSize.width, y: 0), withAttributes: scoreAttrs)

        // Bar track
        let barRect = CGRect(x: 0, y: 17, width: bounds.width, height: 6)
        let trackPath = NSBezierPath(roundedRect: barRect, xRadius: 3, yRadius: 3)
        NSColor.labelColor.withAlphaComponent(0.10).setFill()
        trackPath.fill()

        let fillFraction = CGFloat(max(0, min(100, prediction.riskScore))) / 100.0
        if fillFraction > 0 {
            let fillWidth = max(6.0, barRect.width * fillFraction)
            let fillRect = CGRect(x: 0, y: barRect.minY, width: fillWidth, height: barRect.height)
            let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: 3, yRadius: 3)
            ctx.saveGState()
            fillPath.addClip()
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let startCol = VectorIcons.statusColor(for: .stable).cgColor
            let midCol = VectorIcons.statusColor(for: .tremor).cgColor
            let endCol = VectorIcons.statusColor(for: .dropImminent).cgColor
            if let gradient = CGGradient(
                colorsSpace: colorSpace,
                colors: [startCol, midCol, endCol] as CFArray,
                locations: [0.0, 0.50, 1.0]
            ) {
                ctx.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: 0),
                    end: CGPoint(x: barRect.width, y: 0),
                    options: []
                )
            }
            ctx.restoreGState()
        }

        let reason = prediction.reasons.first ?? "Monitoring signal"
        let reasonAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.5, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        (reason as NSString).draw(
            in: CGRect(x: 0, y: 27, width: bounds.width, height: 15),
            withAttributes: reasonAttrs
        )
    }
}
