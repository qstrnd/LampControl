// Helper of import_code.py: shows the text on standard input as a QR code.
import AppKit
import CoreImage.CIFilterBuiltins

let text = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)

let filter = CIFilter.qrCodeGenerator()
filter.message = Data(text.utf8)
filter.correctionLevel = "L"
guard let code = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
      let image = CIContext().createCGImage(code, from: code.extent) else {
    print("The code is too long for a QR code.")
    exit(1)
}
let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: nil)
let decoded = detector?.features(in: CIImage(cgImage: image)).first as? CIQRCodeFeature
guard decoded?.messageString == text else {
    print("The QR code could not be read back.")
    exit(1)
}
if CommandLine.arguments.contains("check") {
    print("The QR code can be read back.")
    exit(0)
}

let side: CGFloat = 640
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: side, height: side),
    styleMask: [.titled, .closable], backing: .buffered, defer: false)
window.title = "Scan with the Lamp app, then close this window"
window.backgroundColor = .white
window.sharingType = .none  // not visible in screenshots or screen sharing
let view = NSImageView(frame: NSRect(x: 0, y: 0, width: side, height: side))
view.image = NSImage(cgImage: image, size: NSSize(width: side - 60, height: side - 60))
view.imageScaling = .scaleNone
window.contentView = view
window.center()
window.makeKeyAndOrderFront(nil)
NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: nil) { _ in exit(0) }
Timer.scheduledTimer(withTimeInterval: 180, repeats: false) { _ in exit(0) }
print("Showing the import code in a window.")
app.activate(ignoringOtherApps: true)
app.run()
