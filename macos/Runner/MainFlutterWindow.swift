import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    // 1100×760, never smaller than 760×640, centered.
    self.title = "Neo Authenticator"
    self.backgroundColor = NSColor(red: 7 / 255, green: 4 / 255, blue: 15 / 255, alpha: 1)
    self.contentMinSize = NSSize(width: 760, height: 640)
    self.setContentSize(NSSize(width: 1100, height: 760))
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
