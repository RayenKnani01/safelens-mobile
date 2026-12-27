import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let alerts = AlertCenter()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = registrar(forPlugin: "SafeLensDevice") {
      let channel = FlutterMethodChannel(name: "safelens/device", binaryMessenger: registrar.messenger())
      let alerts = self.alerts
      alerts.start(channel)
      channel.setMethodCallHandler { call, result in
        switch call.method {
        // « iPhone · iOS 18.2 » : affiché dans la liste des appareils connectés.
        case "name":
          result("\(UIDevice.current.model) · iOS \(UIDevice.current.systemVersion)")
        // Ouvre l'application d'authentification du téléphone, et rien d'autre.
        case "openAuthenticator":
          let text = (call.arguments as? [String: Any])?["url"] as? String ?? ""
          guard let url = URL(string: text), url.scheme == "otpauth" else { return result(false) }
          UIApplication.shared.open(url, options: [:]) { opened in result(opened) }
        // Lien https vers le site de ntfy ou l'App Store.
        case "openLink":
          let text = (call.arguments as? [String: Any])?["url"] as? String ?? ""
          guard let url = URL(string: text), url.scheme == "https" else { return result(false) }
          UIApplication.shared.open(url, options: [:]) { opened in result(opened) }
        case "alertsAllowed":
          alerts.ask(result)
        case "alert":
          alerts.show(call.arguments as? [String: Any] ?? [:])
          result(nil)
        case "clearAlerts":
          alerts.clear()
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}

/// Bannières d'iOS envoyées par l'application elle-même (sans serveur Apple, donc sans compte payant).
final class AlertCenter: NSObject, UNUserNotificationCenterDelegate {
  private var channel: FlutterMethodChannel?

  func start(_ channel: FlutterMethodChannel) {
    self.channel = channel
    UNUserNotificationCenter.current().delegate = self
  }

  func ask(_ result: @escaping FlutterResult) {
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { allowed, _ in
      DispatchQueue.main.async { result(allowed) }
    }
  }

  func show(_ arguments: [String: Any]) {
    let content = UNMutableNotificationContent()
    content.title = arguments["title"] as? String ?? "SafeLens"
    content.body = arguments["body"] as? String ?? ""
    content.sound = .default
    let id = arguments["id"] as? String ?? UUID().uuidString
    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
  }

  func clear() {
    UNUserNotificationCenter.current().removeAllDeliveredNotifications()
  }

  /// Application ouverte : la bannière s'affiche quand même.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }

  /// Bannière touchée : l'application montre l'onglet Alertes.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    channel?.invokeMethod("alertTapped", arguments: response.notification.request.identifier)
    completionHandler()
  }
}
