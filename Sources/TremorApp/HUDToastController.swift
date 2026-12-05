import AppKit
import TremorCore

/// Sleek non-activating floating HUD warning banner anchored just beneath the menu bar.
@MainActor
final class HUDToastController {
    private var panel: NSPanel?
    private var dismissTask: Task<Void, Never>?

    func show(event: AlertEvent, soundEnabled: Bool) {
        dismissTask?.cancel()

        let (title, subtitle, state): (String, String, SignalState)
        switch event {
        case .dropImminent(let prediction):
            title = "Heads up — signal fading"
            let reason = prediction.reasons.first ?? "Latency rising fast"
            subtitle = "\(reason) · save your work before drop"
            state = .dropImminent

        case .connectionLost:
            title = "Signal dropped"
            subtitle = "You're offline · Tremor will watch for recovery"
            state = .offline

        case .connectionRestored(let currentMs):
            title = "Back online!"
            subtitle = "Connection settled at \(Int(currentMs.rounded())) ms"
            state = .stable

        case .roomAnomaly(let alert):
            title = "Unusual drop in \(alert.roomName)"
            subtitle = alert.summary
            state = .tremor

        case .appUpdated(let version):
            title = "Updated to Tremor v\(version)"
            subtitle = "Restarted cleanly with the latest release"
            state = .stable

        case .updateAvailable(let version):
            title = "Tremor v\(version) ready"
            subtitle = "Will restart when idle or click Restart in Settings"
            state = .stable
        }

        if soundEnabled {
            let soundName: NSSound.Name = (state == .stable) ? "Glass" : "Tink"
            NSSound(named: soundName)?.play()
        }

        let width: CGFloat = 356
        let minHeight: CGFloat = 64
        let panel = ensurePanel(width: width, height: minHeight)
        let finalHeight = rebuildContent(panel: panel, title: title, subtitle: subtitle, state: state, width: width, minHeight: minHeight)

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let targetOrigin = CGPoint(
                x: visible.maxX - width - 14,
                y: visible.maxY - finalHeight - 10
            )
            panel.setFrame(NSRect(origin: targetOrigin, size: CGSize(width: width, height: finalHeight)), display: true)
        }

        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            panel.animator().alphaValue = 1.0
        }

        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_800_000_000)
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }

    func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        guard let panel, panel.isVisible else { return }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.20
            panel.animator().alphaValue = 0.0
        }, completionHandler: {
            Task { @MainActor in
                panel.orderOut(nil)
            }
        })
    }

    private func ensurePanel(width: CGFloat, height: CGFloat) -> NSPanel {
        if let existing = panel {
            return existing
        }

        let newPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.isFloatingPanel = true
        newPanel.level = .statusBar
        newPanel.backgroundColor = .clear
        newPanel.isOpaque = false
        newPanel.hasShadow = true
        newPanel.ignoresMouseEvents = false
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel = newPanel
        return newPanel
    }

    @discardableResult
    private func rebuildContent(
        panel: NSPanel,
        title: String,
        subtitle: String,
        state: SignalState,
        width: CGFloat,
        minHeight: CGFloat
    ) -> CGFloat {
        let textMaxWidth = width - (12 + 34 + 10 + 8 + 16 + 10) // 266pt

        let effectView = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: minHeight))
        effectView.material = .hudWindow
        effectView.state = .active
        effectView.blendingMode = .behindWindow
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = 14
        effectView.layer?.masksToBounds = true
        effectView.layer?.borderWidth = 1.0
        effectView.layer?.borderColor = VectorIcons.statusColor(for: state).withAlphaComponent(0.38).cgColor

        // Left state icon pill
        let badge = NSView()
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 9
        badge.layer?.backgroundColor = VectorIcons.badgeBackgroundColor(for: state).cgColor
        badge.translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView(image: VectorIcons.headerMarkImage(for: state, size: CGSize(width: 18, height: 18)))
        iconView.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(iconView)

        // Text stack
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.preferredMaxLayoutWidth = textMaxWidth
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let subtitleLabel = NSTextField(wrappingLabelWithString: subtitle)
        subtitleLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.maximumNumberOfLines = 2
        subtitleLabel.lineBreakMode = .byWordWrapping
        subtitleLabel.cell?.wraps = true
        subtitleLabel.cell?.truncatesLastVisibleLine = true
        subtitleLabel.preferredMaxLayoutWidth = textMaxWidth
        subtitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let textStack = NSStackView(views: [titleLabel, subtitleLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        // Close button
        let closeButton = NSButton(title: "", target: self, action: #selector(handleDismissClick))
        closeButton.bezelStyle = .inline
        closeButton.isBordered = false
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Dismiss")
        closeButton.contentTintColor = .tertiaryLabelColor
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.setContentCompressionResistancePriority(.required, for: .horizontal)

        effectView.addSubview(badge)
        effectView.addSubview(textStack)
        effectView.addSubview(closeButton)

        NSLayoutConstraint.activate([
            badge.leadingAnchor.constraint(equalTo: effectView.leadingAnchor, constant: 12),
            badge.centerYAnchor.constraint(equalTo: effectView.centerYAnchor),
            badge.widthAnchor.constraint(equalToConstant: 34),
            badge.heightAnchor.constraint(equalToConstant: 34),

            iconView.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: badge.centerYAnchor),

            textStack.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: 10),
            textStack.centerYAnchor.constraint(equalTo: effectView.centerYAnchor),
            textStack.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -8),

            closeButton.trailingAnchor.constraint(equalTo: effectView.trailingAnchor, constant: -10),
            closeButton.topAnchor.constraint(equalTo: effectView.topAnchor, constant: 10),
            closeButton.widthAnchor.constraint(equalToConstant: 16),
            closeButton.heightAnchor.constraint(equalToConstant: 16)
        ])

        let textHeight = titleLabel.intrinsicContentSize.height + 2 + subtitleLabel.intrinsicContentSize.height
        let finalHeight = max(minHeight, ceil(textHeight + 22))
        effectView.frame = NSRect(x: 0, y: 0, width: width, height: finalHeight)
        panel.contentView = effectView
        return finalHeight
    }

    @objc private func handleDismissClick() {
        dismiss()
    }
}
