import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    // 茶馆：初始 1280×800、最小 960×640。无边框由 window_manager 的
    // TitleBarStyle.hidden 统一设置，并在 macOS 保留红绿灯与顶栏安全区。
    self.title = "茶馆"
    self.setContentSize(NSSize(width: 1280, height: 800))
    self.minSize = NSSize(width: 960, height: 640)
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
