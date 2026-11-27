import Foundation
import NibDriver

/// Developer testing aid. When NIB_REPLAY names a script file, its tablet reports are fed through
/// the driver as if they came from the tablet. Script lines:
///   wait <milliseconds>
///   report <hex bytes>          a raw tablet report, for example "02 a1 ..."
///   mark <text>                 prints "NIB-MARK <text>" to stdout, for test scripts to sync on
/// Blank lines and lines starting with # are ignored.
enum ReplayRunner {
    static func runIfRequested(driver: Driver) {
        guard let path = ProcessInfo.processInfo.environment["NIB_REPLAY"] else { return }
        let lines: [String]
        do {
            lines = try String(contentsOfFile: path, encoding: .utf8).components(separatedBy: .newlines)
        } catch {
            print("NIB-MARK replay-error \(error.localizedDescription)")
            return
        }
        var delay = 1.0 // let the app finish launching
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            switch parts[0] {
            case "wait":
                delay += (Double(parts.count > 1 ? parts[1] : "0") ?? 0) / 1000
            case "report":
                let bytes = (parts.count > 1 ? parts[1] : "").split(separator: " ").compactMap { UInt8($0, radix: 16) }
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { driver.inject(bytes, at: Clock.now()) }
            case "mark":
                let text = parts.count > 1 ? parts[1] : ""
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    print("NIB-MARK \(text)")
                    fflush(stdout)
                }
            default:
                print("NIB-MARK replay-error unknown line: \(line)")
            }
        }
    }
}
