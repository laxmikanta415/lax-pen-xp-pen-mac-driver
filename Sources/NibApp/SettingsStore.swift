import Foundation
import NibDriver

/// Reads and writes settings as JSON in ~/Library/Application Support/Lax Pen/settings.json.
final class SettingsStore {
    let fileURL: URL
    private var pendingSave: DispatchWorkItem?

    init(directory: URL? = nil) throws {
        let base = try directory ?? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                             appropriateFor: nil, create: true)
            .appendingPathComponent("Lax Pen", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent("settings.json")
    }

    /// Returns saved settings, or defaults when there is no file yet. A file that cannot be read is
    /// kept aside as settings.unreadable.json so nothing is silently lost, and the error is returned.
    func load() -> (DriverSettings, Error?) {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return (DriverSettings(), nil) }
        do {
            return (try DriverSettings.decode(Data(contentsOf: fileURL)), nil)
        } catch {
            let aside = fileURL.deletingLastPathComponent().appendingPathComponent("settings.unreadable.json")
            try? FileManager.default.removeItem(at: aside) // Replacing an older unreadable copy is intended.
            do {
                try FileManager.default.moveItem(at: fileURL, to: aside)
            } catch let moveError {
                return (DriverSettings(), moveError)
            }
            return (DriverSettings(), error)
        }
    }

    /// Saves shortly after the last change, so dragging a slider writes once.
    func scheduleSave(_ settings: DriverSettings, onError: @escaping (Error) -> Void) {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [fileURL] in
            do {
                try settings.encoded().write(to: fileURL, options: .atomic)
            } catch {
                onError(error)
            }
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// Writes any pending change immediately (on quit).
    func flush() {
        guard let work = pendingSave, !work.isCancelled else { return }
        work.perform()
        work.cancel()
        pendingSave = nil
    }
}
