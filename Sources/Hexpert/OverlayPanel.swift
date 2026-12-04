import AppKit
import HexpertCore
import SwiftUI

/// A floating panel that doesn't activate the app, so the call keeps focus. It only becomes key when the ask
/// field is clicked. Dragging the bar moves it, and letting go snaps it to the nearest corner or edge center.
final class OverlayPanel: NSPanel {
    private var position: OverlayPosition
    private var screenForPosition: NSScreen?
    private let moved: (OverlayPosition) -> Void
    private var dragging = false
    private lazy var guide = SnapGuide()

    init(coordinator: Coordinator, openSettings: @escaping () -> Void, moved: @escaping (OverlayPosition) -> Void) {
        position = coordinator.config.position
        self.moved = moved
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 64),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        level = .floating
        hidesOnDeactivate = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        let host = NSHostingController(rootView: OverlayView(coordinator: coordinator, openSettings: openSettings))
        host.sizingOptions = [.preferredContentSize]
        contentViewController = host
        apply(coordinator.config)
        snap(animate: false)
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func apply(_ config: OverlayConfig) {
        sharingType = config.hideFromSharing ? .none : .readOnly
        collectionBehavior = config.allSpaces ? [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle] : [.ignoresCycle]
        if config.position != position {
            position = config.position
            snap(animate: true)
        }
    }

    /// Keeps the snapped corner or edge in place when the content grows or shrinks.
    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        guard frameRect.size != frame.size, !dragging else { return super.setFrame(frameRect, display: flag) }
        guard frame.width > 0 else {
            let visible = (screenForPosition ?? NSScreen.main)?.visibleFrame
            let placed = visible.map { Self.frame(of: frameRect.size, at: position, in: $0) } ?? frameRect
            return super.setFrame(placed, display: flag)
        }
        var anchored = frameRect
        anchored.origin.x =
            switch position.column {
            case .left: frame.minX
            case .center: frame.midX - frameRect.width / 2
            case .right: frame.maxX - frameRect.width
            }
        anchored.origin.y = position.isTop ? frame.maxY - frameRect.height : frame.minY
        super.setFrame(anchored, display: flag)
    }

    static func frame(of size: NSSize, at position: OverlayPosition, in visible: NSRect) -> NSRect {
        let margins = OverlayView.margins
        let gap = OverlayView.screenGap
        let x =
            switch position.column {
            case .left: visible.minX + gap - margins.leading
            case .center: visible.midX - size.width / 2
            case .right: visible.maxX - gap + margins.trailing - size.width
            }
        let y = position.isTop ? visible.maxY - gap + margins.top - size.height : visible.minY + gap - margins.bottom
        return NSRect(origin: NSPoint(x: x, y: y), size: size)
    }

    // MARK: - Dragging

    /// `collapsedBar` is the bar's frame in window coordinates while the answers are hidden, so the snap targets
    /// match what's on screen instead of the whole window.
    func drag(from event: NSEvent, collapsedBar: NSRect?) {
        let start = NSEvent.mouseLocation
        let origin = frame.origin
        var didMove = false
        dragging = true
        trackEvents(matching: [.leftMouseDragged, .leftMouseUp], timeout: .infinity, mode: .eventTracking) { event, stop in
            guard let event else { return }
            if event.type == .leftMouseUp {
                stop.pointee = true
                return
            }
            let now = NSEvent.mouseLocation
            didMove = didMove || hypot(now.x - start.x, now.y - start.y) > 3
            guard didMove else { return }
            setFrameOrigin(NSPoint(x: origin.x + now.x - start.x, y: origin.y + now.y - start.y))
            if let (screen, nearest) = nearestPosition(of: collapsedBar) {
                guide.show(on: screen, size: frame.size, collapsedBar: collapsedBar, nearest: nearest, below: self)
            }
        }
        dragging = false
        guide.hide()
        guard didMove, let (screen, nearest) = nearestPosition(of: collapsedBar) else { return }
        screenForPosition = screen
        if nearest == position { snap(animate: true) } else { moved(nearest) }
    }

    private func nearestPosition(of collapsedBar: NSRect?) -> (NSScreen, OverlayPosition)? {
        let center = collapsedBar.map { NSPoint(x: frame.minX + $0.midX, y: frame.minY + $0.midY) } ?? NSPoint(x: frame.midX, y: frame.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? screen ?? NSScreen.main else {
            return nil
        }
        let visible = screen.visibleFrame
        let column: OverlayPosition.Column =
            center.x < visible.minX + visible.width / 3 ? .left : center.x > visible.maxX - visible.width / 3 ? .right : .center
        return (screen, OverlayPosition(column: column, top: center.y > visible.midY))
    }

    private func snap(animate: Bool) {
        let screen = screenForPosition.flatMap { NSScreen.screens.contains($0) ? $0 : nil } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let target = Self.frame(of: frame.size, at: position, in: visible)
        guard animate else { return setFrameOrigin(target.origin) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
            animator().setFrame(target, display: true)
        }
    }

    @objc private func screensChanged() {
        snap(animate: false)
    }
}

/// The area of the bar that moves the overlay. SwiftUI content doesn't count as window background,
/// so dragging needs a real view underneath.
struct OverlayDragArea: NSViewRepresentable {
    let collapsed: Bool

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) { view.collapsed = collapsed }

    final class DragView: NSView {
        var collapsed = false
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            (window as? OverlayPanel)?.drag(from: event, collapsedBar: collapsed ? convert(bounds, to: nil) : nil)
        }
    }
}

// MARK: - Snap guide

@Observable
private final class SnapTargets {
    var frames: [OverlayPosition: CGRect] = [:]
    var nearest: OverlayPosition?
}

/// Outlines where the overlay can snap while it's dragged, highlighting the spot it will land on.
private final class SnapGuide: NSPanel {
    private let targets = SnapTargets()
    private var shownFor: (visible: NSRect, size: NSSize)?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        contentView = NSHostingView(rootView: SnapGuideView(targets: targets))
    }

    func show(on screen: NSScreen, size: NSSize, collapsedBar: NSRect?, nearest: OverlayPosition, below panel: NSWindow) {
        let visible = screen.visibleFrame
        if shownFor?.visible != visible || shownFor?.size != size {
            shownFor = (visible, size)
            setFrame(visible, display: false)
            let margins = OverlayView.margins
            targets.frames = Dictionary(uniqueKeysWithValues: OverlayPosition.allCases.map { position in
                let window = OverlayPanel.frame(of: size, at: position, in: visible)
                let content = CGRect(
                    x: window.minX - visible.minX + margins.leading, y: visible.maxY - window.maxY + margins.top,
                    width: window.width - margins.leading - margins.trailing, height: window.height - margins.top - margins.bottom)
                guard let bar = collapsedBar else { return (position, content) }
                let barOutline = CGRect(
                    x: content.minX + bar.minX - margins.leading, y: position.isTop ? content.minY : content.maxY - bar.height,
                    width: bar.width, height: bar.height)
                return (position, barOutline)
            })
        }
        withAnimation(.easeOut(duration: 0.15)) { targets.nearest = nearest }
        guard !isVisible else { return }
        sharingType = panel.sharingType
        alphaValue = 0
        order(.below, relativeTo: panel.windowNumber)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            animator().alphaValue = 1
        }
    }

    func hide() {
        shownFor = nil
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.orderOut(nil) }
        }
    }
}

private struct SnapGuideView: View {
    let targets: SnapTargets

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(OverlayPosition.allCases, id: \.self) { position in
                if let frame = targets.frames[position] {
                    let nearest = targets.nearest == position
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(nearest ? Color.accentColor.opacity(0.25) : .black.opacity(0.25))
                        .strokeBorder(
                            nearest ? Color.accentColor : .white.opacity(0.55),
                            style: StrokeStyle(lineWidth: 2, dash: nearest ? [] : [6, 5]))
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
