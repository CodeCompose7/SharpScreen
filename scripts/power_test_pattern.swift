// Full-screen test pattern for the USB power measurements (scripts/measure_usb_power.sh).
//
//   swiftc -O -o /tmp/power_test_pattern scripts/power_test_pattern.swift
//   /tmp/power_test_pattern <white|black> <motion|busy|static>
//
// Covers the display named "SharpScreen" (never the Mac's own screens) with a solid
// background, above the menu bar, until killed:
//   motion  one 240 px box moves every frame: full frame rate at under 1 Mbps
//   busy    600 small blocks move across the screen: full frame rate at 30-60+ Mbps
//           (they cover about a third of the screen, so less of it is lit white)
//   static  nothing moves: the stream drops to a few frames per second
import AppKit

let bgWhite = CommandLine.arguments.count > 1 && CommandLine.arguments[1] == "white"
let motion = !(CommandLine.arguments.count > 2 && CommandLine.arguments[2] == "static")
let busy = CommandLine.arguments.count > 2 && CommandLine.arguments[2] == "busy"

final class PatternView: NSView {
    var t: CGFloat = 0
    override func draw(_ dirtyRect: NSRect) {
        (bgWhite ? NSColor.white : NSColor.black).setFill()
        bounds.fill()
        guard motion else { return }
        if busy {
            // Many small text-like blocks scattered over the whole screen, all moving:
            // a stand-in for scrolling a busy page, so the encoder produces a real bitrate.
            for i in 0..<600 {
                let fi = CGFloat(i)
                let x = (sin(t * 1.3 + fi * 0.37) * 0.5 + 0.5) * (bounds.width - 120)
                let y = (fi / 600) * bounds.height + sin(t * 2 + fi) * 20
                NSColor(white: (bgWhite ? 0 : 1) * (0.3 + 0.7 * (fi.truncatingRemainder(dividingBy: 7) / 7)), alpha: 1).setFill()
                NSRect(x: x, y: y, width: 40 + fi.truncatingRemainder(dividingBy: 80), height: 10).fill()
            }
            return
        }
        let size: CGFloat = 240
        let x = (sin(t) * 0.5 + 0.5) * (bounds.width - size)
        let y = (cos(t * 0.7) * 0.5 + 0.5) * (bounds.height - size)
        (bgWhite ? NSColor.black : NSColor.white).setFill()
        NSRect(x: x, y: y, width: size, height: size).fill()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
guard let screen = NSScreen.screens.first(where: { $0.localizedName == "SharpScreen" }) else {
    FileHandle.standardError.write("SharpScreen display not found\n".data(using: .utf8)!)
    exit(1)
}
let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
window.level = .screenSaver
window.collectionBehavior = [.canJoinAllSpaces, .stationary]
let view = PatternView(frame: NSRect(origin: .zero, size: screen.frame.size))
window.contentView = view
window.setFrame(screen.frame, display: true)
window.orderFrontRegardless()

if motion {
    let timer = Timer(timeInterval: 1.0 / 240.0, repeats: true) { _ in
        view.t += 0.02
        view.needsDisplay = true
    }
    RunLoop.main.add(timer, forMode: .common)
}
app.run()
