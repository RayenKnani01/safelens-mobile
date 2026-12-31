import AVFoundation
import BackgroundTasks
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let alerts = AlertCenter()
  private let sync = BackgroundSync()
  private let alarm = AlarmSound()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = registrar(forPlugin: "SafeLensDevice") {
      let channel = FlutterMethodChannel(name: "safelens/device", binaryMessenger: registrar.messenger())
      let alerts = self.alerts
      alerts.start(channel)
      let sync = self.sync
      sync.start(channel)
      let alarm = self.alarm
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
        // Numéro d'urgence : iOS demande de confirmer l'appel.
        case "call":
          let number = (call.arguments as? [String: Any])?["number"] as? String ?? ""
          guard !number.isEmpty, let url = URL(string: "tel:\(number)") else { return result(false) }
          UIApplication.shared.open(url, options: [:]) { opened in result(opened) }
        // « Réduire la transparence » : les surfaces de verre deviennent pleines.
        case "reduceTransparency":
          result(UIAccessibility.isReduceTransparencyEnabled)
        case "alertsAllowed":
          alerts.ask(result)
        case "alert":
          alerts.show(call.arguments as? [String: Any] ?? [:])
          result(nil)
        case "badge":
          alerts.badge((call.arguments as? [String: Any])?["count"] as? Int ?? 0)
          result(nil)
        case "syncLater":
          sync.schedule()
          result(nil)
        case "alarm":
          let asset = (call.arguments as? [String: Any])?["asset"] as? String ?? ""
          result(alarm.start(registrar.lookupKey(forAsset: asset)))
        case "alarmStop":
          alarm.stop()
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
    content.title = arguments["title"] as? String ?? "DerrickSafe"
    content.body = arguments["body"] as? String ?? ""
    content.sound = .default
    let id = arguments["id"] as? String ?? UUID().uuidString
    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
  }

  /// Nombre d'alertes non lues sur l'icône.
  func badge(_ count: Int) {
    if #available(iOS 16.0, *) {
      UNUserNotificationCenter.current().setBadgeCount(count, withCompletionHandler: nil)
    } else {
      UIApplication.shared.applicationIconBadgeNumber = count
    }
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

  /// Bannière touchée : l'application ouvre ce dont elle parle.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    channel?.invokeMethod("alertTapped", arguments: response.notification.request.identifier)
    completionHandler()
  }
}

/// Alarme d'évacuation : elle sonne même si l'iPhone est en silencieux, et garde l'écran allumé.
final class AlarmSound {
  private var player: AVAudioPlayer?

  func start(_ key: String) -> Bool {
    stop()
    guard let path = Bundle.main.path(forResource: key, ofType: nil) else { return false }
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, mode: .default, options: [])
      try session.setActive(true)
      let sound = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: path))
      sound.numberOfLoops = -1
      sound.volume = 1
      player = sound
      UIApplication.shared.isIdleTimerDisabled = true
      return sound.play()
    } catch {
      stop()
      return false
    }
  }

  func stop() {
    guard let sound = player else { return }
    sound.stop()
    player = nil
    UIApplication.shared.isIdleTimerDisabled = false
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }
}

/// Rapports écrits sans réseau : l'iPhone réveille l'application pour les envoyer, écran éteint compris.
/// Apple choisit le moment ; ouvrir DerrickSafe reste le moyen immédiat.
final class BackgroundSync {
  /// Mêmes noms que BGTaskSchedulerPermittedIdentifiers dans Info.plist.
  private let refresh = "tn.etap.safelens.refresh"
  private let upload = "tn.etap.safelens.upload"
  private var channel: FlutterMethodChannel?
  private var hold = UIBackgroundTaskIdentifier.invalid

  /// À appeler avant la fin du lancement : Apple refuse les inscriptions tardives.
  func start(_ channel: FlutterMethodChannel) {
    self.channel = channel
    for name in [refresh, upload] {
      BGTaskScheduler.shared.register(forTaskWithIdentifier: name, using: DispatchQueue.main) { [weak self] task in
        self?.run(task)
      }
    }
  }

  func schedule() {
    // Quelques secondes de plus pour finir un envoi en cours quand l'application se ferme.
    release()
    hold = UIApplication.shared.beginBackgroundTask(withName: "safelens.outbox") { [weak self] in self?.release() }
    channel?.invokeMethod("syncNow", arguments: nil) { [weak self] _ in self?.release() }
    submit()
  }

  private func release() {
    guard hold != .invalid else { return }
    UIApplication.shared.endBackgroundTask(hold)
    hold = .invalid
  }

  private func submit() {
    let soon = BGAppRefreshTaskRequest(identifier: refresh)
    soon.earliestBeginDate = Date(timeIntervalSinceNow: 10 * 60)
    try? BGTaskScheduler.shared.submit(soon)
    let online = BGProcessingTaskRequest(identifier: upload)
    online.requiresNetworkConnectivity = true
    online.requiresExternalPower = false
    try? BGTaskScheduler.shared.submit(online)
  }

  private func run(_ task: BGTask) {
    var waiting = true
    let finish: (Bool) -> Void = { success in
      if waiting {
        waiting = false
        task.setTaskCompleted(success: success)
      }
    }
    task.expirationHandler = { DispatchQueue.main.async { finish(false) } }
    channel?.invokeMethod("syncNow", arguments: nil) { [weak self] reply in
      // Vrai : tout est parti. Faux : il en reste, on redemande un passage.
      // Pas de réponse : iOS vient de relancer l'application, le code Dart démarre et envoie de lui-même.
      let empty = reply as? Bool
      if empty != true { self?.submit() }
      DispatchQueue.main.asyncAfter(deadline: .now() + (empty == nil ? 20 : 0)) { finish(true) }
    }
  }
}
