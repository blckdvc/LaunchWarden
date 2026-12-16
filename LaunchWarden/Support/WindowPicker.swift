import AppKit

/// « Viseur » : survoler une fenêtre à l'écran pour trouver le processus qui la possède.
/// Utilise CGWindowList (PID et cadre des fenêtres), qui ne demande pas l'autorisation d'enregistrement d'écran.
@MainActor
final class WindowPicker {
    static let shared = WindowPicker()

    struct Candidate {
        let pid: Int32
        let owner: String
        let bounds: CGRect
    }

    private var overlays: [PickerWindow] = []
    private var completion: ((Int32?) -> Void)?
    private var timer: Timer?
    private var keyMonitor: Any?

    var isActive: Bool { !overlays.isEmpty }

    func start(completion: @escaping (Int32?) -> Void) {
        guard overlays.isEmpty else { return }
        self.completion = completion
        for screen in NSScreen.screens {
            let window = PickerWindow(screen: screen, picker: self)
            window.orderFrontRegardless()
            overlays.append(window)
        }
        NSApp.activate()
        overlays.first?.makeKey()
        NSCursor.crosshair.push()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { self?.finish(nil); return nil }  // Échap
            return event
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        update()
    }

    func finish(_ pid: Int32?) {
        guard !overlays.isEmpty else { return }
        timer?.invalidate()
        timer = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        NSCursor.pop()
        overlays.forEach { $0.orderOut(nil) }
        overlays = []
        let done = completion
        completion = nil
        done?(pid)
    }

    func pickUnderMouse() { finish(candidate(at: NSEvent.mouseLocation)?.pid) }

    /// Fenêtre la plus en avant sous le point (coordonnées AppKit globales).
    func candidate(at point: NSPoint) -> Candidate? {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let cgPoint = CGPoint(x: point.x, y: primaryHeight - point.y)
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        let me = getpid()
        for w in list {
            guard let pid = w[kCGWindowOwnerPID as String] as? Int32, pid != me,
                  let layer = w[kCGWindowLayer as String] as? Int, layer < 1000,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
                  let dict = w[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: dict),
                  rect.width > 4, rect.height > 4, rect.contains(cgPoint) else { continue }
            return Candidate(pid: pid, owner: w[kCGWindowOwnerName as String] as? String ?? "?", bounds: rect)
        }
        return nil
    }

    static func appKitRect(_ r: CGRect) -> NSRect {
        let h = NSScreen.screens.first?.frame.height ?? 0
        return NSRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height)
    }

    private func update() {
        let c = candidate(at: NSEvent.mouseLocation)
        overlays.forEach { $0.show(c) }
    }
}

final class PickerWindow: NSWindow {
    private weak var picker: WindowPicker?
    private let pickerView = PickerView()

    init(screen: NSScreen, picker: WindowPicker) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        self.picker = picker
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .screenSaver
        ignoresMouseEvents = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        contentView = pickerView
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override func mouseDown(with event: NSEvent) { picker?.pickUnderMouse() }
    override func rightMouseDown(with event: NSEvent) { picker?.finish(nil) }

    func show(_ c: WindowPicker.Candidate?) {
        if let c {
            let global = WindowPicker.appKitRect(c.bounds)
            pickerView.highlight = NSRect(x: global.minX - frame.minX, y: global.minY - frame.minY,
                                          width: global.width, height: global.height)
            pickerView.label = "\(c.owner)  ·  PID \(c.pid)"
        } else {
            pickerView.highlight = nil
            pickerView.label = nil
        }
        pickerView.needsDisplay = true
    }
}

final class PickerView: NSView {
    var highlight: NSRect?
    var label: String?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.06).setFill()
        bounds.fill()
        let hint = String(localized: "Click a window to find its process · Esc to cancel") as NSString
        let hintAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white]
        let hintSize = hint.size(withAttributes: hintAttrs)
        let hintRect = NSRect(x: bounds.midX - hintSize.width / 2 - 12, y: bounds.maxY - 80, width: hintSize.width + 24, height: hintSize.height + 10)
        NSColor.black.withAlphaComponent(0.7).setFill()
        NSBezierPath(roundedRect: hintRect, xRadius: 8, yRadius: 8).fill()
        hint.draw(at: NSPoint(x: hintRect.minX + 12, y: hintRect.minY + 5), withAttributes: hintAttrs)

        guard let r = highlight, r.intersects(bounds) else { return }
        NSColor.controlAccentColor.withAlphaComponent(0.15).setFill()
        NSBezierPath(rect: r).fill()
        let border = NSBezierPath(roundedRect: r.insetBy(dx: 1.5, dy: 1.5), xRadius: 8, yRadius: 8)
        border.lineWidth = 3
        NSColor.controlAccentColor.setStroke()
        border.stroke()

        guard let label else { return }
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 13), .foregroundColor: NSColor.white]
        let text = label as NSString
        let size = text.size(withAttributes: attrs)
        let y = min(r.maxY - size.height - 14, bounds.maxY - size.height - 14)
        let pill = NSRect(x: max(r.minX + 8, 4), y: max(y, 4), width: size.width + 16, height: size.height + 8)
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: pill, xRadius: 6, yRadius: 6).fill()
        text.draw(at: NSPoint(x: pill.minX + 8, y: pill.minY + 4), withAttributes: attrs)
    }
}
