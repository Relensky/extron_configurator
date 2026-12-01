import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    // The app is laid out for a full desktop window. The first time it opens
    // most of the screen; after that macOS puts it back where it was left.
    if let screen = NSScreen.main?.visibleFrame {
      let w = screen.width * 0.9, h = screen.height * 0.9
      self.setFrame(
        NSRect(x: screen.midX - w / 2, y: screen.midY - h / 2, width: w, height: h),
        display: true)
    }
    self.minSize = NSSize(width: 900, height: 600)
    self.setFrameAutosaveName("RoomConfigBuilderMainWindow")

    RegisterGeneratedPlugins(registry: flutterViewController)
    // [MAC APP LINKS]: the other CTS apps' requests (AppDelegate.swift).
    AppLinksPlugin.register(
      with: flutterViewController.registrar(forPlugin: "AppLinksPlugin"))

    super.awakeFromNib()
  }
}
