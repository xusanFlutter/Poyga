import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()

    self.isRestorable = false
    self.title = "Poyga"
    self.minSize = NSSize(width: 720, height: 480)
    self.setContentSize(NSSize(width: 1200, height: 750))
    self.center()
  }
}
