import XCTest
import NibInk
@testable import NibNotebook

final class NotebookStoreTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("laxpen-tests-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder) // Best-effort cleanup of a temp folder.
    }

    private func store() throws -> NotebookStore {
        try NotebookStore(url: folder.appendingPathComponent("Notebook.sqlite"))
    }

    private func stroke(_ id: Int) -> InkStroke {
        InkStroke(id: id, tool: .pen, paint: InkPaint.gradients[0].paint, width: 4,
                  points: [InkPoint(x: 1, y: 2, pressure: 0.3), InkPoint(x: 30, y: 40, pressure: 0.8)])
    }

    func testNotebookStartsWithOnePageAndStrokesRoundTrip() throws {
        let db = try store()
        let notebook = try db.createNotebook(title: "Physics")
        let pages = try db.pages(in: notebook.id)
        XCTAssertEqual(pages.count, 1)
        XCTAssertEqual(pages[0].background, .ruled)
        let text = InkStroke(id: 9, tool: .text, paint: .solid(.blue), width: 28, text: "F = ma\nline 2",
                             points: [InkPoint(x: 10, y: 500, pressure: 1)])
        try db.save(strokes: [stroke(1), stroke(2), text], page: pages[0].id)
        XCTAssertEqual(try db.strokes(page: pages[0].id), [stroke(1), stroke(2), text])
    }

    func testDataSurvivesReopening() throws {
        var pageID: Int64 = 0
        do {
            let db = try store()
            let notebook = try db.createNotebook(title: "Kept")
            pageID = try db.pages(in: notebook.id)[0].id
            try db.save(strokes: [stroke(1)], page: pageID)
            try db.setBackground(.grid, page: pageID)
        }
        let reopened = try store()
        XCTAssertEqual(try reopened.notebooks().map(\.title), ["Kept"])
        XCTAssertEqual(try reopened.strokes(page: pageID), [stroke(1)])
        XCTAssertEqual(try reopened.pages(in: try reopened.notebooks()[0].id)[0].background, .grid)
    }

    func testPagesInsertAfterAndDeleteCascades() throws {
        let db = try store()
        let notebook = try db.createNotebook(title: "Order")
        let first = try db.pages(in: notebook.id)[0]
        let third = try db.addPage(to: notebook.id, background: .dotted)
        let second = try db.addPage(to: notebook.id, background: .grid, after: first.id)
        XCTAssertEqual(try db.pages(in: notebook.id).map(\.id), [first.id, second.id, third.id])
        try db.deletePage(second.id)
        XCTAssertEqual(try db.pages(in: notebook.id).map(\.id), [first.id, third.id])
        try db.deleteNotebook(notebook.id)
        XCTAssertTrue(try db.notebooks().isEmpty)
        XCTAssertThrowsError(try db.strokes(page: third.id), "pages go with their notebook")
    }

    func testRenameAndOrder() throws {
        let db = try store()
        let a = try db.createNotebook(title: "A")
        _ = try db.createNotebook(title: "B")
        try db.renameNotebook(a.id, to: "Alpha")
        XCTAssertEqual(try db.notebooks().map(\.title), ["Alpha", "B"])
    }

    func testDailyBackupKeepsSeven() throws {
        let db = try store()
        try db.createNotebook(title: "Backed up")
        let backups = folder.appendingPathComponent("Backups")
        let day: TimeInterval = 86_400
        for i in 0..<9 {
            XCTAssertNotNil(try db.backupDaily(into: backups, keep: 7, today: Date(timeIntervalSince1970: 1_800_000_000 + Double(i) * day)))
        }
        XCTAssertNil(try db.backupDaily(into: backups, keep: 7, today: Date(timeIntervalSince1970: 1_800_000_000 + 8 * day)),
                     "one backup per day")
        let files = try FileManager.default.contentsOfDirectory(atPath: backups.path)
        XCTAssertEqual(files.count, 7)
        // A backup is a working database.
        let newest = backups.appendingPathComponent(files.sorted().last!)
        XCTAssertEqual(try NotebookStore(url: newest).notebooks().map(\.title), ["Backed up"])
    }

    func testUnreadablePageReportsAnError() throws {
        let db = try store()
        let notebook = try db.createNotebook(title: "Broken")
        let page = try db.pages(in: notebook.id)[0].id
        // Corrupt the stored strokes directly.
        var handle: OpaquePointer?
        sqlite3_open(db.url.path, &handle)
        sqlite3_exec(handle, "UPDATE pages SET strokes = x'00ff' WHERE id = \(page)", nil, nil, nil)
        sqlite3_close(handle)
        XCTAssertThrowsError(try db.strokes(page: page)) { error in
            XCTAssertTrue(error.localizedDescription.contains("could not be read"))
        }
    }
}

import SQLite3
