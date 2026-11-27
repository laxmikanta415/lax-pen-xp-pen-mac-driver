import AppKit
import Combine
import NibInk
import NibNotebook

/// The notebook: notebooks, pages and the page being written on. Saves on its own.
final class NotebookModel: ObservableObject {
    @Published private(set) var notebooks: [NotebookInfo] = []
    @Published private(set) var pages: [PageInfo] = []
    @Published var notebookID: Int64? { didSet { if notebookID != oldValue { loadPages(select: nil) } } }
    @Published private(set) var pageID: Int64?
    @Published private(set) var background: InkBackground = .ruled
    @Published var errorMessage: String?
    /// Bumped when a page is saved, so thumbnails refresh.
    @Published private(set) var revision = 0

    let state = InkState(defaultsKey: "NotebookInkState")
    private(set) var document = InkDocument()
    private let store: NotebookStore?
    private var pendingSave: DispatchWorkItem?
    private var thumbnails: [Int64: (revision: Int, image: NSImage)] = [:]
    /// The canvas showing the current page, told about page changes.
    weak var canvas: NotebookCanvasView?

    init(folder: URL) {
        do {
            let store = try NotebookStore(url: folder.appendingPathComponent("Notebook.sqlite"))
            self.store = store
            // A failed backup must not stop the notebook from opening; it is reported instead.
            do {
                try store.backupDaily(into: folder.appendingPathComponent("Backups"))
            } catch {
                errorMessage = "Today's notebook backup failed: \(error.localizedDescription)"
            }
        } catch {
            store = nil
            errorMessage = error.localizedDescription
        }
        reload()
    }

    var pageSize: CGSize { NotebookStore.pageSize }
    var pageNumber: Int { (pages.firstIndex { $0.id == pageID } ?? 0) + 1 }

    // MARK: Notebooks

    private func attempt(_ what: String, _ body: (NotebookStore) throws -> Void) {
        guard let store else {
            errorMessage = "The notebook database is not available."
            return
        }
        do {
            try body(store)
        } catch {
            errorMessage = "\(what): \(error.localizedDescription)"
        }
    }

    func reload() {
        attempt("Could not read notebooks") { store in
            notebooks = try store.notebooks()
            if notebooks.isEmpty {
                try store.createNotebook(title: "My Notes")
                notebooks = try store.notebooks()
            }
        }
        if notebookID == nil || !notebooks.contains(where: { $0.id == notebookID }) {
            notebookID = notebooks.first?.id
        }
    }

    func newNotebook() {
        saveNow()
        attempt("Could not create a notebook") { store in
            let created = try store.createNotebook(title: "Notebook \(notebooks.count + 1)")
            notebooks = try store.notebooks()
            notebookID = created.id
        }
    }

    func rename(_ id: Int64, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        attempt("Could not rename the notebook") { store in
            try store.renameNotebook(id, to: trimmed)
            notebooks = try store.notebooks()
        }
    }

    func deleteNotebook(_ id: Int64) {
        if id == notebookID { pendingSave?.cancel(); pendingSave = nil }
        attempt("Could not delete the notebook") { store in
            try store.deleteNotebook(id)
        }
        notebookID = nil
        reload()
    }

    // MARK: Pages

    private func loadPages(select page: Int64?) {
        saveNow()
        guard let notebookID else {
            pages = []
            open(nil)
            return
        }
        attempt("Could not read pages") { store in pages = try store.pages(in: notebookID) }
        open(page ?? pages.first?.id)
    }

    func open(_ id: Int64?) {
        saveNow()
        canvas?.endText()
        pageID = id
        document = InkDocument()
        background = .ruled
        if let id, let page = pages.first(where: { $0.id == id }) {
            background = page.background
            attempt("Could not open the page") { store in document = InkDocument(strokes: try store.strokes(page: id)) }
        }
        syncState()
        canvas?.pageChanged()
    }

    func newPage() {
        guard let notebookID else { return }
        var created: PageInfo?
        attempt("Could not add a page") { store in
            created = try store.addPage(to: notebookID, background: background, after: pageID)
        }
        if let created { loadPages(select: created.id) }
    }

    func deletePage() {
        guard let pageID, let notebookID else { return }
        pendingSave?.cancel()
        pendingSave = nil
        let index = pages.firstIndex { $0.id == pageID } ?? 0
        attempt("Could not delete the page") { store in
            try store.deletePage(pageID)
            if try store.pages(in: notebookID).isEmpty {
                try store.addPage(to: notebookID, background: background)
            }
            pages = try store.pages(in: notebookID)
        }
        open(pages[min(index, pages.count - 1)].id)
    }

    func goToPage(offset: Int) {
        guard let index = pages.firstIndex(where: { $0.id == pageID }) else { return }
        let target = index + offset
        guard pages.indices.contains(target) else { return }
        open(pages[target].id)
    }

    func setBackground(_ background: InkBackground) {
        guard let pageID else { return }
        self.background = background
        attempt("Could not change the page style") { store in
            try store.setBackground(background, page: pageID)
            if let notebookID { pages = try store.pages(in: notebookID) }
        }
        canvas?.pageChanged()
    }

    // MARK: Editing

    /// Call after any change to `document`.
    func documentChanged() {
        syncState()
        canvas?.showStrokes()
        scheduleSave()
    }

    func edit(_ change: (inout InkDocument) -> Void) {
        change(&document)
        documentChanged()
    }

    /// An id for a stroke that is about to be drawn.
    func newStrokeID() -> Int { document.makeID() }

    func beginErase() { document.beginErase() }

    func erase(at point: CGPoint, radius: Double) {
        if !document.erase(x: point.x, y: point.y, radius: radius).isEmpty { documentChanged() }
    }

    func endErase() {
        document.endErase()
        documentChanged()
    }

    private func syncState() {
        state.canUndo = document.canUndo
        state.canRedo = document.canRedo
        state.hasInk = !document.isEmpty
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    /// Writes the current page now, if it has unsaved changes.
    func saveNow() {
        guard let work = pendingSave else { return }
        work.cancel()
        pendingSave = nil
        guard let pageID else { return }
        let strokes = document.strokes
        attempt("Could not save the page") { store in try store.save(strokes: strokes, page: pageID) }
        revision += 1
    }

    // MARK: Thumbnails and export

    func thumbnail(for page: PageInfo) -> NSImage {
        if let cached = thumbnails[page.id], cached.revision == revision { return cached.image }
        let strokes: [InkStroke]
        if page.id == pageID {
            strokes = document.strokes
        } else {
            var loaded: [InkStroke] = []
            attempt("Could not read a page") { store in loaded = try store.strokes(page: page.id) }
            strokes = loaded
        }
        let background = page.id == pageID ? self.background : page.background
        let pageSize = self.pageSize
        let size = CGSize(width: 110, height: 110 * pageSize.height / pageSize.width)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.scaleBy(x: rect.width / pageSize.width, y: rect.height / pageSize.height)
            InkRenderer.drawBackground(background == .off ? .white : background,
                                       in: CGRect(origin: .zero, size: pageSize), context: ctx)
            InkRenderer.draw(strokes, in: ctx)
            return true
        }
        thumbnails[page.id] = (revision, image)
        return image
    }

    /// Asks where to save, then writes the page or the whole notebook as a PDF.
    func exportPDF(wholeNotebook: Bool) {
        saveNow()
        let title = notebooks.first { $0.id == notebookID }?.title ?? "Notebook"
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = wholeNotebook ? "\(title).pdf" : "\(title) - page \(pageNumber).pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var contents: [(background: InkBackground, strokes: [InkStroke])] = []
        if wholeNotebook {
            attempt("Could not read the notebook") { store in
                for page in pages { contents.append((page.background, try store.strokes(page: page.id))) }
            }
        } else {
            contents = [(background, document.strokes)]
        }
        do {
            try InkRenderer.pdfData(pages: contents, size: pageSize).write(to: url, options: .atomic)
        } catch {
            errorMessage = "Could not export the PDF: \(error.localizedDescription)"
        }
    }
}
