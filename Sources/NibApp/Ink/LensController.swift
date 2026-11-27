import AppKit
import CoreImage
import NibInk
import ScreenCaptureKit

/// A round magnifier that follows the pen. It streams the screen with ScreenCaptureKit (needs the
/// Screen Recording permission), leaving its own window out of the capture.
final class LensController: NSObject, SCStreamOutput, SCStreamDelegate {
    static let diameter: CGFloat = 240
    var zoom: Double = 2 { didSet { publish(); renderLatest() } }

    private var panel: NSPanel?
    private let imageLayer = CALayer()
    private var stream: SCStream?
    private var screen = CGRect.zero
    private var pointer = CGPoint.zero
    private let queue = DispatchQueue(label: "laxpen.lens")
    private let context = CIContext(options: [.cacheIntermediates: false])
    /// Latest captured frame. Read and written on `queue` only.
    private var latest: CIImage?
    private var running = false
    /// Copy of pointer, screen and zoom for the capture queue.
    private var shared = (pointer: CGPoint.zero, screen: CGRect.zero, zoom: 2.0)
    private let lock = NSLock()

    private func publish() {
        lock.lock()
        shared = (pointer, screen, zoom)
        lock.unlock()
    }

    /// Starts the lens on a display (global CG frame). `onMessage` explains anything that blocks it.
    func start(on screen: CGRect, zoom: Double, at point: CGPoint?, onMessage: @escaping (String) -> Void) {
        guard !running else { return }
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            onMessage("For the zoom lens, allow Lax Pen in System Settings › Privacy & Security › Screen Recording, then choose the lens again.")
            return
        }
        running = true
        self.screen = screen
        self.zoom = zoom
        pointer = point ?? CGPoint(x: screen.midX, y: screen.midY)
        publish()
        let panel = self.panel ?? makePanel()
        self.panel = panel
        place()
        panel.orderFrontRegardless()

        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { [weak self] content, error in
            DispatchQueue.main.async {
                guard let self, self.running else { return }
                guard let content else {
                    onMessage("The zoom lens could not see the screen: \(error?.localizedDescription ?? "unknown error").")
                    self.stop()
                    return
                }
                self.startStream(content, onMessage: onMessage)
            }
        }
    }

    func stop() {
        running = false
        panel?.orderOut(nil)
        stream?.stopCapture { _ in } // Stopping is best effort; the stream is discarded either way.
        stream = nil
        queue.async { self.latest = nil }
    }

    func move(to point: CGPoint) {
        guard running else { return }
        pointer = point
        publish()
        place()
        renderLatest()
    }

    private func startStream(_ content: SCShareableContent, onMessage: @escaping (String) -> Void) {
        guard let display = content.displays.first(where: { CGDisplayBounds($0.displayID).equalTo(screen) })
                ?? content.displays.first else {
            onMessage("The zoom lens found no display to magnify.")
            stop()
            return
        }
        let own = content.windows.filter { $0.windowID == CGWindowID(panel?.windowNumber ?? 0) }
        let filter = SCContentFilter(display: display, excludingWindows: own)
        let config = SCStreamConfiguration()
        let scale = NSScreen.screens.first(where: { InkOverlayController.cgRect($0.frame).equalTo(screen) })?.backingScaleFactor ?? 2
        config.width = Int(screen.width * scale)
        config.height = Int(screen.height * scale)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        config.queueDepth = 3
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        do {
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        } catch {
            onMessage("The zoom lens could not start: \(error.localizedDescription)")
            stop()
            return
        }
        self.stream = stream
        stream.startCapture { [weak self] error in
            guard let error else { return }
            DispatchQueue.main.async {
                onMessage("The zoom lens could not start: \(error.localizedDescription)")
                self?.stop()
            }
        }
    }

    // MARK: Testing

    /// Captures one frame of a display and returns what the lens would show at `point`, without
    /// showing the lens. Used by the developer snapshot mode to check the capture and crop.
    func captureOnce(screen: CGRect, point: CGPoint, zoom: Double, completion: @escaping (CGImage?, String?) -> Void) {
        self.screen = screen
        self.pointer = point
        self.zoom = zoom
        publish()
        onceCompletion = completion
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { [weak self] content, error in
            DispatchQueue.main.async {
                guard let self, let content else {
                    completion(nil, error?.localizedDescription ?? "no shareable content")
                    return
                }
                self.running = true
                self.startStream(content) { message in completion(nil, message) }
            }
        }
    }

    private var onceCompletion: ((CGImage?, String?) -> Void)?

    // MARK: Frames

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid, let buffer = sampleBuffer.imageBuffer else { return }
        latest = CIImage(cvPixelBuffer: buffer)
        render()
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { self.stop() }
    }

    private func renderLatest() {
        queue.async { self.render() }
    }

    /// Crops the region around the pen from the latest frame. Runs on `queue`.
    private func render() {
        guard let image = latest else { return }
        lock.lock()
        let (point, screen, zoom) = shared
        lock.unlock()
        let rect = LensGeometry.cropRect(point: point, screen: screen, imageSize: image.extent.size,
                                         diameter: Self.diameter, zoom: zoom)
        guard let cg = context.createCGImage(image, from: rect.offsetBy(dx: image.extent.minX, dy: image.extent.minY)) else { return }
        DispatchQueue.main.async {
            if let once = self.onceCompletion {
                self.onceCompletion = nil
                self.stop()
                once(cg, nil)
                return
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.imageLayer.contents = cg
            CATransaction.commit()
        }
    }

    // MARK: Window

    private func makePanel() -> NSPanel {
        let size = Self.diameter
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: size, height: size),
                            styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 4)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        let view = NSView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        view.wantsLayer = true
        view.layer?.cornerRadius = size / 2
        view.layer?.masksToBounds = true
        view.layer?.borderWidth = 3
        view.layer?.borderColor = NSColor.white.withAlphaComponent(0.9).cgColor
        view.layer?.backgroundColor = NSColor(white: 0.1, alpha: 1).cgColor
        imageLayer.frame = view.bounds
        imageLayer.contentsGravity = .resizeAspectFill
        view.layer?.addSublayer(imageLayer)
        panel.contentView = view
        return panel
    }

    /// Centres the lens on the pen.
    private func place() {
        guard let panel else { return }
        let h = NSScreen.screens.first?.frame.height ?? 0
        let d = Self.diameter
        panel.setFrameOrigin(NSPoint(x: pointer.x - d / 2, y: h - pointer.y - d / 2))
    }
}
