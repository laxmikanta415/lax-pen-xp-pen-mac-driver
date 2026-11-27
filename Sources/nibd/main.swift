import AppKit
import NibDriver

// Command-line runner for the Nib driver, used for testing before the menu-bar app exists.
// Usage: nibd [--press N] [--curve G] [--full F] [--smooth 0...1] [--display I] [--no-aspect] [--left-handed] [--verbose]

setvbuf(stdout, nil, _IOLBF, 0)
var verbose = false

func parseSettings(_ args: [String]) -> DriverSettings {
    var settings = DriverSettings()
    var i = 0
    func value() -> String {
        i += 1
        guard i < args.count else { fatalError("missing value for \(args[i - 1])") }
        return args[i]
    }
    func number(_ text: String) -> Double {
        guard let n = Double(text) else { fatalError("not a number: \(text)") }
        return n
    }
    while i < args.count {
        switch args[i] {
        case "--press": settings.tipThreshold = Int(number(value()))
        case "--curve": settings.pressureCurve = number(value())
        case "--full": settings.fullPressureAt = number(value())
        case "--smooth": settings.smoothing = number(value())
        case "--display": settings.displayIndex = Int(number(value()))
        case "--no-aspect": settings.keepAspectRatio = false
        case "--left-handed": settings.leftHanded = true
        case "--verbose": verbose = true
        default: fatalError("unknown option \(args[i])")
        }
        i += 1
    }
    return settings
}

let settings = parseSettings(Array(CommandLine.arguments.dropFirst()))
print("nibd: press \(settings.tipThreshold), release \(settings.tipReleaseThreshold), curve \(settings.pressureCurve), full at \(settings.fullPressureAt), smoothing \(settings.smoothing)")

guard Driver.hasAccessibilityPermission(prompt: true) else {
    print("nibd: Accessibility permission is missing. Allow this app in System Settings > Privacy & Security > Accessibility, then run again.")
    exit(2)
}

let driver = Driver(settings: settings)
driver.onLog = { print("nibd: \($0)") }
driver.onStatusChange = { print("nibd: status \($0)") }
driver.onKeys = { mask in print("nibd: keys \(String(mask, radix: 2))") }
if verbose { driver.onTransition = { print("nibd: \($0)") } }
driver.start()

// Release the pen cleanly on Ctrl-C or kill.
var signalSources: [DispatchSourceSignal] = []
for sig in [SIGINT, SIGTERM] {
    signal(sig, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    source.setEventHandler {
        driver.stop()
        print("nibd: stopped. The tablet is back in standard mode.")
        exit(0)
    }
    source.resume()
    signalSources.append(source)
}

RunLoop.main.run()
