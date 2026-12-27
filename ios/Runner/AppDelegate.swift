import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = registrar(forPlugin: "SafeLensDevice") {
      FlutterMethodChannel(name: "safelens/device", binaryMessenger: registrar.messenger()).setMethodCallHandler { call, result in
        switch call.method {
        // « iPhone · iOS 18.2 » : affiché dans la liste des appareils connectés.
        case "name":
          result("\(UIDevice.current.model) · iOS \(UIDevice.current.systemVersion)")
        // Ouvre l'application d'authentification du téléphone, et rien d'autre.
        case "openAuthenticator":
          let text = (call.arguments as? [String: Any])?["url"] as? String ?? ""
          guard let url = URL(string: text), url.scheme == "otpauth" else { return result(false) }
          UIApplication.shared.open(url, options: [:]) { opened in result(opened) }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
