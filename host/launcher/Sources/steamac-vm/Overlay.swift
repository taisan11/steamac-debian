import AppKit
import Metal
import QuartzCore

/// Boot / shutdown progress overlay. A flat dark panel with plain AppKit labels and a simple
/// progress bar: no launch animation, shader backdrop, glow or wordmark. The overlay never
/// takes mouse events and has no display link when hidden.
final class OverlayView: NSView {
    private let titleField = NSTextField(labelWithString: "")
    private let detailField = NSTextField(labelWithString: "")
    private let percentField = NSTextField(labelWithString: "")
    private let footerField = NSTextField(labelWithString: "")
    private let track = CALayer()
    /// Clips the fill to the track.
    private let trackClip = CALayer()
    private let fill = CALayer()
    private var state = ProgressState()
    private(set) var shown = false
    private var fading = false
    /// Called with the new `shown` value when the overlay starts showing / starts fading out.
    var onVisibilityChange: ((Bool) -> Void)?
    /// Progress bar track, in view coordinates (self-test pixel checks).
    var barFrame: CGRect { track.frame }
    /// --selftest-overlay: the fill is clipped to the track.
    var fillClippedToTrack: Bool { fill.superlayer === trackClip && trackClip.masksToBounds && trackClip.frame == track.bounds }
    var currentTitle: String { state.title }

    static func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
    }

    private static func nsColor(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
    }

    /// Host Vulkan driver of this boot (VM.start).
    static var vulkanDriver = LauncherSettings.VulkanDriver.kosmickrisp

    static var gpuFooter: String {
        let gpu = MTLCreateSystemDefaultDevice()?.name ?? "Apple GPU"
        let short = gpu.hasPrefix("Apple ") ? String(gpu.dropFirst(6)) : gpu
        return "Debian · Venus → \(vulkanDriver.name) · \(short)"
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer = CALayer()
        layer!.backgroundColor = OverlayView.color(0x0e141c)
        layer!.masksToBounds = true
        autoresizingMask = [.width, .height]

        for f in [titleField, detailField, percentField, footerField] {
            f.isEditable = false
            f.isSelectable = false
            f.isBordered = false
            f.drawsBackground = false
            f.lineBreakMode = .byTruncatingTail
            f.maximumNumberOfLines = 1
            addSubview(f)
        }
        titleField.alignment = .center
        titleField.textColor = OverlayView.nsColor(0xeef3f7)
        detailField.textColor = OverlayView.nsColor(0x9aa6b2)
        percentField.alignment = .right
        percentField.textColor = OverlayView.nsColor(0xc7e6ff)
        footerField.alignment = .center
        footerField.textColor = OverlayView.nsColor(0x8491a4)

        track.backgroundColor = OverlayView.color(0xffffff, 0.14)
        trackClip.masksToBounds = true
        fill.backgroundColor = OverlayView.color(0x1a9fff)
        fill.anchorPoint = CGPoint(x: 0, y: 0.5)
        layer!.addSublayer(track)
        track.addSublayer(trackClip)
        trackClip.addSublayer(fill)
        alphaValue = 0
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var isOpaque: Bool { false }

    // MARK: visibility

    /// Show the overlay (a short alpha fade when `animated`).
    func show(animated: Bool = true) {
        guard !shown || fading else { return }
        shown = true
        onVisibilityChange?(true)
        fading = false
        isHidden = false
        layoutSubtreeIfNeeded()
        apply(state)
        if animated && alphaValue < 1 {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.25
                animator().alphaValue = 1
            }
        } else {
            alphaValue = 1
        }
    }

    /// Fade out, then hide. `launch` is kept for the caller's "Steam is ready" exit.
    func hide(animated: Bool = true, launch: Bool = false, completion: (() -> Void)? = nil) {
        guard shown, !fading else { completion?(); return }
        let finish = { [weak self] in
            guard let self else { return }
            self.fading = false
            guard !self.shown else { return }
            self.alphaValue = 0
            self.isHidden = true
            completion?()
        }
        shown = false
        onVisibilityChange?(false)
        if animated {
            fading = true
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.25
                animator().alphaValue = 0
            }, completionHandler: finish)
        } else {
            alphaValue = 0
            finish()
        }
    }

    /// True when hidden and idle.
    var isIdle: Bool { isHidden && alphaValue == 0 }

    // MARK: content

    func update(_ s: ProgressState) {
        state = s
        guard shown else { return }
        apply(s)
    }

    private var scaleFactor: CGFloat { max(0.55, min(bounds.width / 1280, bounds.height / 800)) }

    private func apply(_ s: ProgressState) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let k = scaleFactor
        titleField.font = .systemFont(ofSize: 24 * k, weight: .semibold)
        detailField.font = .monospacedDigitSystemFont(ofSize: 12.5 * k, weight: .regular)
        percentField.font = .monospacedDigitSystemFont(ofSize: 13 * k, weight: .semibold)
        footerField.font = .systemFont(ofSize: 11.5 * k, weight: .regular)

        titleField.stringValue = s.title
        detailField.stringValue = s.detail
        let failed = s.stageId == "boot-failed"
        track.isHidden = failed
        let showPercent = !s.indeterminate && !failed
        percentField.stringValue = showPercent ? "\(Int((s.fraction * 100).rounded(.down)))%" : ""
        percentField.isHidden = !showPercent

        let bar = track.frame
        let detailFrame = CGRect(x: showPercent ? bar.minX : 40 * k, y: bar.minY - (failed ? 6 : 24) * k,
                                 width: showPercent ? max(0, bar.width - 70 * k) : max(0, bounds.width - 80 * k),
                                 height: 18 * k)
        detailField.frame = detailFrame.integral
        detailField.alignment = showPercent ? .left : .center

        let w = track.bounds.width
        if failed {
            fill.bounds = CGRect(x: 0, y: 0, width: 0, height: track.bounds.height)
        } else if s.indeterminate {
            fill.bounds = CGRect(x: 0, y: 0, width: w * 0.3, height: track.bounds.height)
        } else {
            fill.bounds = CGRect(x: 0, y: 0, width: w * CGFloat(max(0, min(1, s.fraction))), height: track.bounds.height)
        }
        fill.position = CGPoint(x: 0, y: track.bounds.midY)
        footerField.stringValue = OverlayView.gpuFooter
        CATransaction.commit()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let b = bounds
        let k = scaleFactor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let barWidth = min(520 * k, b.width * 0.72)
        let barHeight = max(4, 6 * k)
        let barY = b.midY - 40 * k
        track.frame = CGRect(x: b.midX - barWidth / 2, y: barY, width: barWidth, height: barHeight).integral
        track.cornerRadius = barHeight / 2
        trackClip.frame = track.bounds
        trackClip.cornerRadius = barHeight / 2
        fill.cornerRadius = barHeight / 2
        fill.position = CGPoint(x: 0, y: track.bounds.midY)
        titleField.frame = CGRect(x: 40 * k, y: track.frame.maxY + 14 * k, width: max(0, b.width - 80 * k), height: 34 * k).integral
        percentField.frame = CGRect(x: track.frame.maxX - 70 * k, y: track.frame.minY - 24 * k, width: 70 * k, height: 18 * k).integral
        footerField.frame = CGRect(x: 0, y: 22 * k, width: b.width, height: 18 * k).integral
        CATransaction.commit()
        apply(state)
    }

    /// Composite the overlay over a guest frame for `--selftest-*` and the window dump.
    func renderImage(scale: CGFloat, under background: CGImage?) -> CGImage? {
        let w = Int(bounds.width * scale), h = Int(bounds.height * scale)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        if let background { ctx.draw(background, in: CGRect(x: 0, y: 0, width: w, height: h)) }
        guard !isHidden, alphaValue > 0 else { return ctx.makeImage() }
        ctx.saveGState()
        ctx.setAlpha(alphaValue)
        ctx.setFillColor(OverlayView.color(0x0e141c))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: scale, y: scale)
        if !track.isHidden {
            ctx.setFillColor(track.backgroundColor ?? OverlayView.color(0xffffff, 0.14))
            ctx.fill(track.frame)
            let bar = CGRect(x: track.frame.minX, y: track.frame.minY,
                             width: fill.bounds.width, height: track.frame.height)
            if bar.width > 0 {
                ctx.setFillColor(fill.backgroundColor ?? OverlayView.color(0x1a9fff))
                ctx.fill(bar)
            }
        }
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        for f in [titleField, detailField, percentField, footerField] where !f.isHidden {
            f.attributedStringValue.draw(in: f.frame)
        }
        NSGraphicsContext.current = previous
        ctx.restoreGState()
        return ctx.makeImage()
    }
}
