import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  /// [MAC APP LINKS]: roomconfigbuilder://... - another CTS app asking this one
  /// to open something (a room, a project), the way it does on an iPhone or
  /// iPad. macOS brings the app to the front, starting it if need be.
  override func application(_ application: NSApplication, open urls: [URL]) {
    for url in urls {
      AppLinksPlugin.deliver(url)
    }
  }
}

/// [MAC APP LINKS]: hands the links the app is opened with to Dart
/// (lib/.../app_links.dart) - the ones that arrived before Dart was listening
/// with "takePending", each later one with "open". The same plugin as the
/// iOS app's.
///
/// Channel "rcb/links":
///   takePending -> the links not yet handed over (a list of strings)
class AppLinksPlugin: NSObject, FlutterPlugin {
  private static var channel: FlutterMethodChannel?
  private static var pending: [String] = []
  private static var dartListening = false

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "rcb/links", binaryMessenger: registrar.messenger)
    let instance = AppLinksPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
    AppLinksPlugin.channel = channel
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "takePending":
      AppLinksPlugin.dartListening = true
      let links = AppLinksPlugin.pending
      AppLinksPlugin.pending = []
      result(links)
    default: result(FlutterMethodNotImplemented)
    }
  }

  /// A link the app was opened with: pushed to Dart when it is listening,
  /// else kept for "takePending".
  static func deliver(_ url: URL) {
    let link = url.absoluteString
    if dartListening, let channel = channel {
      channel.invokeMethod("open", arguments: link)
    } else {
      pending.append(link)
    }
  }
}
