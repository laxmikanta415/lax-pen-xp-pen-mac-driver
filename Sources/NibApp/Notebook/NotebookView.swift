import AppKit
import NibInk
import NibNotebook
import SwiftUI

struct NotebookView: View {
    @ObservedObject var model: NotebookModel
    @State private var renaming: Int64?
    @State private var renameText = ""
    @State private var confirmDeleteNotebook: Int64?
    @State private var confirmDeletePage = false

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
        } detail: {
            VStack(spacing: 0) {
                toolbar
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                Divider()
                PageScrollView(model: model)
            }
        }
        .alert("Notebook", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .confirmationDialog("Delete this notebook and all its pages?",
                            isPresented: Binding(get: { confirmDeleteNotebook != nil }, set: { if !$0 { confirmDeleteNotebook = nil } })) {
            Button("Delete Notebook", role: .destructive) {
                if let id = confirmDeleteNotebook { model.deleteNotebook(id) }
            }
        }
        .confirmationDialog("Delete this page?", isPresented: $confirmDeletePage) {
            Button("Delete Page", role: .destructive) { model.deletePage() }
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        List {
            Section("Notebooks") {
                ForEach(model.notebooks) { notebook in
                    notebookRow(notebook)
                }
                Button { model.newNotebook() } label: { Label("New Notebook", systemImage: "plus") }
                    .buttonStyle(.borderless)
            }
            Section("Pages") {
                ForEach(Array(model.pages.enumerated()), id: \.element.id) { index, page in
                    Button { model.open(page.id) } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(nsImage: model.thumbnail(for: page))
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 70)
                                .overlay(RoundedRectangle(cornerRadius: 3)
                                    .stroke(page.id == model.pageID ? Color.accentColor : Color.secondary.opacity(0.4),
                                            lineWidth: page.id == model.pageID ? 2.5 : 1))
                            Text("Page \(index + 1)").font(.callout)
                        }
                    }
                    .buttonStyle(.plain)
                    .id("\(page.id)-\(model.revision)")
                }
                Button { model.newPage() } label: { Label("New Page", systemImage: "plus") }
                    .buttonStyle(.borderless)
            }
        }
    }

    @ViewBuilder
    private func notebookRow(_ notebook: NotebookInfo) -> some View {
        if renaming == notebook.id {
            TextField("Name", text: $renameText, onCommit: {
                model.rename(notebook.id, to: renameText)
                renaming = nil
            })
        } else {
            Button { model.notebookID = notebook.id } label: {
                Label(notebook.title, systemImage: notebook.id == model.notebookID ? "book.fill" : "book")
                    .fontWeight(notebook.id == model.notebookID ? .semibold : .regular)
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button("Rename…") {
                    renameText = notebook.title
                    renaming = notebook.id
                }
                Button("Delete…", role: .destructive) { confirmDeleteNotebook = notebook.id }
            }
        }
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack {
            InkToolsBar(tools: InkToolsBar<EmptyView>.notebookTools, actions: InkActions(
                select: { model.canvas?.endText(); model.state.tool = $0 },
                selectShape: { model.state.shape = $0; model.state.tool = .shape },
                setPaint: { paint in
                    if ![.pen, .highlighter, .shape, .text].contains(model.state.tool) { model.state.tool = .pen }
                    model.state.paint = paint
                },
                undo: { model.edit { $0.undo() } },
                redo: { model.edit { $0.redo() } },
                clear: { model.edit { $0.clear() } }
            ), state: model.state) {
                Menu {
                    ForEach([InkBackground.white, .ruled, .grid, .dotted, .dark], id: \.self) { style in
                        Button(style.title) { model.setBackground(style) }
                    }
                } label: {
                    Label("Page", systemImage: "doc.richtext")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Page style")
                Menu {
                    Button("Export This Page as PDF…") { model.exportPDF(wholeNotebook: false) }
                    Button("Export Whole Notebook as PDF…") { model.exportPDF(wholeNotebook: true) }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Export")
            }
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                Button { model.goToPage(offset: -1) } label: { Image(systemName: "chevron.left") }
                    .disabled(model.pageNumber <= 1)
                Text("\(model.pageNumber) / \(max(model.pages.count, 1))")
                    .font(.callout.monospacedDigit())
                    .fixedSize()
                    .help("Page \(model.pageNumber) of \(max(model.pages.count, 1))")
                Button { model.goToPage(offset: 1) } label: { Image(systemName: "chevron.right") }
                    .disabled(model.pageNumber >= model.pages.count)
                Button { model.newPage() } label: { Image(systemName: "plus.square") }.help("New page after this one")
                Button { confirmDeletePage = true } label: { Image(systemName: "minus.square") }.help("Delete this page")
            }
            .buttonStyle(.borderless)
        }
    }
}

/// The page in a zoomable scroll view.
struct PageScrollView: NSViewRepresentable {
    let model: NotebookModel

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.allowsMagnification = true
        scroll.minMagnification = 0.3
        scroll.maxMagnification = 4
        scroll.backgroundColor = NSColor.underPageBackgroundColor
        scroll.drawsBackground = true
        let canvas = NotebookCanvasView(model: model)
        let clip = CenteringClipView()
        clip.drawsBackground = false
        scroll.contentView = clip
        scroll.documentView = canvas
        scroll.magnification = 0.7
        // Start at the top of the page.
        DispatchQueue.main.async { canvas.scroll(NSPoint(x: 0, y: canvas.bounds.height)) }
        return scroll
    }

    func updateNSView(_ view: NSScrollView, context: Context) {}
}

/// Keeps the page centred when it is smaller than the window.
final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposed)
        guard let doc = documentView else { return rect }
        if rect.width > doc.frame.width { rect.origin.x = (doc.frame.width - rect.width) / 2 }
        if rect.height > doc.frame.height { rect.origin.y = (doc.frame.height - rect.height) / 2 }
        return rect
    }
}
