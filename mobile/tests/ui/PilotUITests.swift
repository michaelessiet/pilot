// Drives Pilot Trial, already installed on a booted simulator, with real touches and typing, as Xcode's UI
// tests can without Simulator.app. uni draws the app itself, so the system sees one view: what is pressed is a
// place, in points from the top left, and what came of it is in the pictures. The steps are a script
// (run.sh says how to run one); each line is one step:
//
//     tap X Y                       hold X Y SECONDS             drag X1 Y1 X2 Y2 [SECONDS]
//     type TEXT                     key delete|return|space [N]  keyboard LABEL (a key or word of the keyboard's)
//     keys TEXT                     (tapped on the keyboard key by key, `_` for space: corrections happen so)
//     caret DX [SECONDS]            (holds space and moves the caret DX points, as on a phone)
//     pinch SCALE                   turn left|right|up           home    back (to the app)
//     shot NAME                     wait SECONDS                 tree (what the system sees, on the output)
//     value (the text the system is told is in the box, on the output)
//     press NAME (what VoiceOver calls NAME, wherever it is)    see NAME | gone NAME (waits 10 seconds for it); NAME* is what begins so
//     mark WORDS (with the time in microseconds since 1970, on the output, to set beside the app's own lines)
//     tell WORDS (into TOLD, for whoever runs it)               until FILE (waits for it, up to a minute)
import XCTest

final class PilotUITests: XCTestCase {
    func testScript() throws {
        let env = ProcessInfo.processInfo.environment
        let script = try String(contentsOfFile: env["SCRIPT"] ?? "", encoding: .utf8)
        let shots = URL(fileURLWithPath: env["SHOTS"] ?? NSTemporaryDirectory())
        let told = env["TOLD"].map { URL(fileURLWithPath: $0) }
        // APP=host types into the host's plain text view, to compare.
        let app = env["APP"] == "host" ? XCUIApplication() : XCUIApplication(bundleIdentifier: "dev.uni.examples.pilot.phone")
        if env["APP"] == "host" { app.launch() }
        app.activate()
        let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        func at(_ x: Double, _ y: Double) -> XCUICoordinate { origin.withOffset(CGVector(dx: x, dy: y)) }
        func named(_ name: String) -> XCUIElement {
            // A heading over a field may have its name: the field, then a button, is what is meant.
            let wanted = name.hasSuffix("*") ? NSPredicate(format: "label BEGINSWITH %@", String(name.dropLast())) : NSPredicate(format: "label == %@", name)
            for kind in [XCUIElement.ElementType.textField, .button] {
                let it = app.descendants(matching: kind).matching(wanted).firstMatch
                if it.exists { return it }
            }
            return app.descendants(matching: .any).matching(wanted).firstMatch
        }

        for raw in script.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            let word = parts[0]
            let rest = parts.count > 1 ? parts[1] : ""
            let n = rest.split(separator: " ").compactMap { Double($0) }
            print("STEP \(line)")
            switch word {
            case "tap": at(n[0], n[1]).tap()
            case "hold": at(n[0], n[1]).press(forDuration: n[2])
            case "drag": at(n[0], n[1]).press(forDuration: n.count > 4 ? n[4] : 0.1, thenDragTo: at(n[2], n[3]))
            case "type": app.typeText(rest.replacingOccurrences(of: "\\n", with: "\n"))
            case "key":
                let k = rest.split(separator: " ")
                let times = k.count > 1 ? Int(k[1]) ?? 1 : 1
                let text = k[0] == "delete" ? XCUIKeyboardKey.delete.rawValue : k[0] == "return" ? "\n" : " "
                app.typeText(String(repeating: text, count: times))
            case "keys":
                // Letter by letter on the keyboard itself, where corrections and predictions happen; `_` is space.
                for ch in rest {
                    let label = ch == "_" ? "space" : String(ch)
                    let key = app.keyboards.keys[label].exists ? app.keyboards.keys[label] : app.keyboards.keys[label.uppercased()]
                    if key.waitForExistence(timeout: 3) { key.tap() } else { print("NOKEY \(label)") }
                }
            case "keyboard":
                // On the keyboard, or in its bar of words and candidates, which the system shows beside it.
                let on = app.keyboards.descendants(matching: .any).matching(NSPredicate(format: "label == %@", rest)).firstMatch
                let key = on.waitForExistence(timeout: 2) ? on : app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", rest)).firstMatch
                if key.waitForExistence(timeout: 3) { key.tap() } else { print("NOKEY \(rest)") }
            case "caret":
                let space = app.keyboards.keys["space"]
                if space.waitForExistence(timeout: 5) {
                    let from = space.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                    from.press(forDuration: n.count > 1 ? n[1] : 1, thenDragTo: from.withOffset(CGVector(dx: n[0], dy: 0)))
                } else { print("NOKEY space") }
            case "pinch": app.pinch(withScale: n[0], velocity: n[0] > 1 ? 2 : -2)
            case "turn":
                XCUIDevice.shared.orientation = rest == "left" ? .landscapeLeft : rest == "right" ? .landscapeRight : .portrait
            case "home": XCUIDevice.shared.press(.home)
            case "back": app.activate()
            case "shot":
                let png = XCUIScreen.main.screenshot().pngRepresentation
                try png.write(to: shots.appendingPathComponent("\(rest).png"))
            case "wait": Thread.sleep(forTimeInterval: n[0])
            case "tree": print(app.debugDescription)
            case "mark": print("MARK \(rest) \(Int64(Date().timeIntervalSince1970 * 1_000_000))")
            case "value":
                // The box is a text field to the system since uni names what it draws, and was a text view before.
                let box = named("Message").exists ? named("Message") : app.textViews.firstMatch
                print("VALUE \((box.value as? String ?? "").debugDescription)")
            case "press":
                _ = named(rest).waitForExistence(timeout: 10)
                let it = named(rest)
                // What covers the whole screen, as the shade behind a sheet ("Close"), is pressed near its top: its
                // middle is under the sheet.
                let whole = it.exists && it.frame.height > 600
                if it.exists { it.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: whole ? 0.06 : 0.5)).tap() } else { XCTFail("not there: \(rest)") }
            case "see":
                if !named(rest).waitForExistence(timeout: 10) { XCTFail("not there: \(rest)") }
            case "gone":
                let end = Date().addingTimeInterval(10)
                while named(rest).exists && Date() < end { Thread.sleep(forTimeInterval: 0.2) }
                if named(rest).exists { XCTFail("still there: \(rest)") }
            case "tell":
                if let f = told {
                    let h = (try? FileHandle(forWritingTo: f)) ?? { FileManager.default.createFile(atPath: f.path, contents: nil); return try! FileHandle(forWritingTo: f) }()
                    h.seekToEndOfFile()
                    h.write((rest + "\n").data(using: .utf8)!)
                    try h.close()
                }
            case "until":
                let end = Date().addingTimeInterval(60)
                while !FileManager.default.fileExists(atPath: rest) && Date() < end { Thread.sleep(forTimeInterval: 0.2) }
            default: XCTFail("unknown step: \(line)")
            }
        }
    }
}
