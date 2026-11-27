import Foundation
@testable import NibDriver

/// Reads the recordings in fixtures/. Line format: `<seconds> <tag> <hex bytes>`.
enum Fixtures {
    struct Line {
        let time: Double
        let tag: String
        let bytes: [UInt8]
    }

    static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("fixtures")

    static let guided = "capture-2026-11-27-guided.log"
    static let confirm = "capture-2026-11-27-confirm.log"

    /// - Parameter range: zero-based line numbers, matching the marks used during the capture session.
    static func lines(_ file: String, _ range: Range<Int>? = nil) throws -> [Line] {
        let text = try String(contentsOf: directory.appendingPathComponent(file), encoding: .utf8)
        var all = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if let range { all = Array(all[range.clamped(to: 0..<all.count)]) }
        return all.compactMap { line in
            let parts = line.split(separator: " ")
            guard parts.count > 2, let time = Double(parts[0]) else { return nil }
            let bytes = parts.dropFirst(2).compactMap { UInt8($0, radix: 16) }
            return Line(time: time, tag: String(parts[1]), bytes: bytes)
        }
    }

    /// Runs vendor reports through the pipeline and returns strokes (tip-down runs) as frame lists.
    static func strokes(_ lines: [Line], settings: DriverSettings = DriverSettings()) -> [[PenFrame]] {
        var pipeline = PenPipeline(settings: settings,
                                   mapper: AreaMapper(screen: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                                      keepAspectRatio: true))
        var strokes: [[PenFrame]] = []
        var current: [PenFrame] = []
        for line in lines where line.tag == "VND" {
            switch DecoV2.parse(line.bytes) {
            case let .pen(sample):
                let frame = pipeline.process(sample, at: line.time)
                if frame.tipDown {
                    current.append(frame)
                } else if !current.isEmpty {
                    strokes.append(current)
                    current = []
                }
            case .penLeft:
                pipeline.reset()
                if !current.isEmpty { strokes.append(current); current = [] }
            default:
                break
            }
        }
        if !current.isEmpty { strokes.append(current) }
        return strokes
    }
}
