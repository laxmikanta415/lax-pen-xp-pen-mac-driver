import AppKit
import NibDriver
import NibInk
import NibNotebook
import SwiftUI

/// Developer aid. When NIB_SNAPSHOTS names a folder, the app draws its main views off screen into
/// PNG files there and quits, without showing a window or touching the tablet. Used to check
/// the look of the ink, toolbar and windows while someone else is using the Mac.
enum SnapshotRenderer {
    static func runIfRequested(model: AppModel) -> Bool {
        guard let folder = ProcessInfo.processInfo.environment["NIB_SNAPSHOTS"] else { return false }
        let dir = URL(fileURLWithPath: folder, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try renderInk(to: dir.appendingPathComponent("ink-white-board.png"), board: .white, spotlight: nil)
            try renderInk(to: dir.appendingPathComponent("ink-dark-board.png"), board: .dark, spotlight: nil)
            try renderInk(to: dir.appendingPathComponent("ink-spotlight.png"), board: .white, spotlight: CGPoint(x: 600, y: 260))

            let ink = InkOverlayController()
            ink.state.showPaints = true
            ink.state.tool = .shape
            try render(InkToolbar(controller: ink, state: ink.state), to: dir.appendingPathComponent("toolbar-open.png"))
            let closed = InkOverlayController()
            closed.state.penButtonShown = true
            try render(InkToolbar(controller: closed, state: closed.state), to: dir.appendingPathComponent("toolbar.png"))
            try render(HStack(spacing: 20) {
                PenButtonView(active: false, paint: .solid(.red))
                PenButtonView(active: false, paint: InkPaint.gradients[0].paint)
                PenButtonView(active: true, paint: InkPaint.gradients[2].paint)
            }.frame(height: 58).padding(10).background(Color.gray.opacity(0.4)), to: dir.appendingPathComponent("pen-buttons.png"))

            try render(TabletCheckView(model: model.check, done: {}).environmentObject(model),
                       to: dir.appendingPathComponent("tablet-check.png"))
            for pane in [SettingsPane.pen, .keys, .drawAnywhere, .screen] {
                try render(SettingsView(initial: pane).environmentObject(model).frame(width: 820, height: 640),
                           to: dir.appendingPathComponent("settings-\(pane.rawValue).png"))
            }
            try renderNotebook(to: dir.appendingPathComponent("notebook.png"))
            try renderPDF(to: dir.appendingPathComponent("notebook-export.pdf"))
            captureLens(to: dir.appendingPathComponent("lens.png"))
            print("NIB-SNAPSHOTS done \(dir.path)")
        } catch {
            print("NIB-SNAPSHOTS failed: \(error.localizedDescription)")
        }
        return true
    }

    /// A throwaway notebook with two written pages, in a temporary folder.
    private static func sampleNotebook() throws -> NotebookModel {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("laxpen-snapshot-\(UUID().uuidString)")
        let model = NotebookModel(folder: folder)
        if let message = model.errorMessage { throw NotebookStoreError(message: message) }
        func p(_ x: Double, _ y: Double, _ pressure: Double = 0.6) -> InkPoint { InkPoint(x: x, y: y, pressure: pressure) }
        model.edit { doc in
            doc.add(InkStroke(id: doc.makeID(), tool: .text, paint: .solid(.blue), width: 40, text: "Lecture 3: Forces",
                              points: [p(90, 1300)]))
            doc.add(InkStroke(id: doc.makeID(), tool: .pen, paint: .solid(.black), width: 5,
                              points: (0...120).map { i in let t = Double(i) / 120; return p(100 + t * 500, 1150 + 30 * sin(t * 9), 0.3 + 0.6 * t) }))
            doc.add(InkStroke(id: doc.makeID(), tool: .highlighter, paint: .solid(.yellow), width: 20, points: [p(100, 1080), p(600, 1080)]))
            doc.add(InkStroke(id: doc.makeID(), tool: .shape, paint: InkPaint.gradients[2].paint, width: 5, shape: .arrow,
                              points: [p(150, 900), p(450, 1000)]))
            doc.add(InkStroke(id: doc.makeID(), tool: .shape, paint: .solid(.red), width: 4, shape: .ellipse,
                              points: [p(600, 820), p(880, 1020)]))
        }
        model.saveNow()
        model.newPage()
        model.edit { doc in
            doc.add(InkStroke(id: doc.makeID(), tool: .text, paint: .solid(.black), width: 32, text: "Page two", points: [p(90, 1300)]))
        }
        model.saveNow()
        model.goToPage(offset: -1)
        return model
    }

    private static func renderNotebook(to file: URL) throws {
        let model = try sampleNotebook()
        try render(NotebookView(model: model).frame(width: 1100, height: 760), to: file)
        // Lists do not draw off screen, so the page thumbnails get their own picture.
        let thumbs = model.pages.map { model.thumbnail(for: $0) }
        try render(HStack(spacing: 12) {
            ForEach(Array(thumbs.enumerated()), id: \.offset) { Image(nsImage: $0.element).border(.gray) }
        }.padding(12).background(Color.white), to: file.deletingLastPathComponent().appendingPathComponent("notebook-thumbnails.png"))
    }

    private static func renderPDF(to file: URL) throws {
        let model = try sampleNotebook()
        var pages: [(background: InkBackground, strokes: [InkStroke])] = []
        for page in model.pages {
            model.open(page.id)
            pages.append((page.background, model.document.strokes))
        }
        try InkRenderer.pdfData(pages: pages, size: model.pageSize).write(to: file)
    }

    /// One real screen capture through the lens code: the menu bar's left end at 2x.
    private static func captureLens(to file: URL) {
        let lens = LensController()
        var done = false
        let screen = CGDisplayBounds(CGMainDisplayID())
        lens.captureOnce(screen: screen, point: CGPoint(x: 60, y: 12), zoom: 2) { image, message in
            if let image {
                // Errors here only mean the lens picture is missing from the snapshots.
                try? write(NSBitmapImageRep(cgImage: image), to: file)
                print("NIB-SNAPSHOTS lens ok \(image.width)x\(image.height)")
            } else {
                print("NIB-SNAPSHOTS lens failed: \(message ?? "unknown")")
            }
            done = true
        }
        let deadline = Date().addingTimeInterval(8)
        while !done && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        if !done { print("NIB-SNAPSHOTS lens failed: no frame within 8 s") }
    }

    /// A sample page using every ink kind.
    private static func renderInk(to file: URL, board: InkBackground, spotlight: CGPoint?) throws {
        let size = CGSize(width: 900, height: 520)
        let canvas = InkCanvasView(frame: NSRect(origin: .zero, size: size))
        canvas.setBoard(board)
        var strokes: [InkStroke] = []
        func wave(_ y: Double, amplitude: Double, pressure: (Double) -> Double) -> [InkPoint] {
            (0...160).map { i in
                let t = Double(i) / 160
                return InkPoint(x: 60 + t * 380, y: y + amplitude * sin(t * 4 * .pi), pressure: pressure(t))
            }
        }
        func p(_ x: Double, _ y: Double) -> InkPoint { InkPoint(x: x, y: y, pressure: 1) }
        let gradients = Dictionary(uniqueKeysWithValues: InkPaint.gradients.map { ($0.name, $0.paint) })
        strokes.append(InkStroke(id: 1, tool: .pen, paint: .solid(board == .dark ? .white : .black), width: 6,
                                 points: wave(440, amplitude: 22) { 0.15 + 0.85 * $0 }))
        strokes.append(InkStroke(id: 2, tool: .pen, paint: gradients["Rainbow"]!, width: 10,
                                 points: wave(340, amplitude: 30) { _ in 0.9 }))
        strokes.append(InkStroke(id: 3, tool: .highlighter, paint: gradients["Galaxy"]!, width: 22,
                                 points: [p(60, 240), p(440, 240)]))
        strokes.append(InkStroke(id: 4, tool: .pen, paint: .solid(.red), width: 5,
                                 points: wave(150, amplitude: 12) { 0.3 + 0.4 * sin($0 * .pi) }))
        strokes.append(InkStroke(id: 5, tool: .shape, paint: gradients["Ocean"]!, width: 5, shape: .arrow,
                                 points: [p(500, 80), p(700, 200)]))
        strokes.append(InkStroke(id: 6, tool: .shape, paint: .solid(.blue), width: 4, shape: .rectangle,
                                 points: [p(520, 300), p(680, 460)]))
        strokes.append(InkStroke(id: 7, tool: .shape, paint: gradients["Fire"]!, width: 5, shape: .ellipse,
                                 points: [p(710, 290), p(860, 470)]))
        strokes.append(InkStroke(id: 8, tool: .shape, paint: .solid(.green), width: 3, shape: .line,
                                 points: [p(720, 80), p(860, 230)]))
        strokes.append(InkStroke(id: 9, tool: .text, paint: .solid(board == .dark ? .white : .black), width: 30,
                                 text: "Text boxes:\nF = m × a", points: [p(470, 500)]))
        strokes.append(InkStroke(id: 10, tool: .text, paint: gradients["Sunset"]!, width: 40,
                                 text: "Gradient text", points: [p(60, 120)]))
        canvas.show(strokes)
        canvas.showSpotlight(at: spotlight)
        canvas.layout()

        guard let layer = canvas.layer,
              let ctx = CGContext(data: nil, width: Int(size.width) * 2, height: Int(size.height) * 2, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw CocoaError(.fileWriteUnknown)
        }
        // Light grey stands in for whatever is on screen behind a see-through layer.
        ctx.setFillColor(NSColor(white: 0.85, alpha: 1).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: size.width * 2, height: size.height * 2))
        ctx.scaleBy(x: 2, y: 2)
        layer.render(in: ctx)
        guard let image = ctx.makeImage() else { throw CocoaError(.fileWriteUnknown) }
        try write(NSBitmapImageRep(cgImage: image), to: file)
    }

    /// Draws a SwiftUI view in an off-screen window.
    private static func render<V: View>(_ view: V, to file: URL) throws {
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw CocoaError(.fileWriteUnknown) }
        host.cacheDisplay(in: host.bounds, to: rep)
        try write(rep, to: file)
    }

    private static func write(_ rep: NSBitmapImageRep, to file: URL) throws {
        guard let png = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: file)
    }
}
