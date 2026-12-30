import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var pushChannel: FlutterMethodChannel?
  private var deepLinkChannel: FlutterMethodChannel?
  private var pendingInitialDeepLink: String?
  private var pendingStagingTap: [String: Any]?
  private var lastStagingTapId: String?
  private var supportsBridgeTaps: Bool {
    let bundle = Bundle.main.bundleIdentifier
    return bundle == "com.andalus.aqar.staging" ||
      (bundle == "com.andalus.aqar" &&
        Bundle.main.object(forInfoDictionaryKey: "AqarPushBridgeCandidate") as? Bool == true)
  }

  private func isSupportedDeepLink(_ url: URL) -> Bool {
    let scheme = url.scheme?.lowercased() ?? ""
    if scheme == "aqar" {
      return true
    }
    let host = url.host?.lowercased() ?? ""
    if scheme == "https",
       host == "aqarat-alanbar.web.app",
       (url.path == "/ref" ||
         url.path.hasPrefix("/ref/") ||
         url.path.hasPrefix("/referral") ||
         url.path.hasPrefix("/property/") ||
         url.path.hasPrefix("/office/") ||
         url.path.hasPrefix("/project/") ||
         url.path.hasPrefix("/booking/")) {
      return true
    }
    if scheme == "https",
       host == "aysar93.github.io",
       (url.path == "/aqar-anbar/ref" ||
         url.path.hasPrefix("/aqar-anbar/ref/") ||
         url.path.hasPrefix("/aqar-pages/")) {
      return true
    }
    return false
  }

  @discardableResult
  func receiveDeepLink(_ url: URL) -> Bool {
    guard isSupportedDeepLink(url) else { return false }
    let link = url.absoluteString
    let deliver = { [weak self] in
      guard let self = self else { return }
      if let channel = self.deepLinkChannel {
        channel.invokeMethod("onLink", arguments: link)
      } else {
        self.pendingInitialDeepLink = link
      }
    }
    if Thread.isMainThread {
      deliver()
    } else {
      DispatchQueue.main.async(execute: deliver)
    }
    return true
  }

  func receiveStagingNotificationTap(_ userInfo: [AnyHashable: Any]) {
    if !Thread.isMainThread {
      DispatchQueue.main.async { [weak self] in
        self?.receiveStagingNotificationTap(userInfo)
      }
      return
    }
    guard supportsBridgeTaps,
          let messageId = userInfo["gcm.message_id"] as? String else { return }
    guard lastStagingTapId != messageId else { return }
    lastStagingTapId = messageId
    var payload: [String: Any] = [:]
    for (key, value) in userInfo {
      guard let key = key as? String,
            key != "aps", !key.hasPrefix("google."), !key.hasPrefix("gcm.") else { continue }
      payload[key] = value
    }
    pendingStagingTap = payload
    // Dart drains the pending value. If its handler isn't ready, startup drains it.
    pushChannel?.invokeMethod("notificationTapAvailable", arguments: nil)
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    receiveStagingNotificationTap(response.notification.request.content.userInfo)
    super.userNotificationCenter(center, didReceive: response, withCompletionHandler: completionHandler)
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let launchUrl = launchOptions?[.url] as? URL {
      _ = receiveDeepLink(launchUrl)
    }
    // UIScene creates the Flutter engine after this launch callback. Install
    // the lifecycle forwarding delegate early so system notification taps reach
    // the registered messaging plugin. Limit this migration to the test bundle.
    if supportsBridgeTaps {
      UNUserNotificationCenter.current().delegate = self
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if receiveDeepLink(url) {
      return true
    }
    return super.application(app, open: url, options: options)
  }

  override func application(
    _ application: UIApplication,
    continue userActivity: NSUserActivity,
    restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void
  ) -> Bool {
    if userActivity.activityType == NSUserActivityTypeBrowsingWeb,
       let url = userActivity.webpageURL,
       receiveDeepLink(url) {
      return true
    }
    return super.application(application, continue: userActivity, restorationHandler: restorationHandler)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()

    let channel = FlutterMethodChannel(
      name: "aqar/push_privacy",
      binaryMessenger: messenger
    )
    pushChannel = channel
    if supportsBridgeTaps {
      UNUserNotificationCenter.current().delegate = self
    }
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "getPendingNotificationTap",
         self?.supportsBridgeTaps == true {
        let payload = self?.pendingStagingTap
        self?.pendingStagingTap = nil
        result(payload)
        return
      }
      guard call.method == "clearDeliveredNotifications" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let center = UNUserNotificationCenter.current()
      center.removeAllDeliveredNotifications()
      center.removeAllPendingNotificationRequests()
      self?.pendingStagingTap = nil
      result(nil)
    }

    let linkChannel = FlutterMethodChannel(
      name: "app/deeplink",
      binaryMessenger: messenger
    )
    deepLinkChannel = linkChannel
    linkChannel.setMethodCallHandler { [weak self] call, result in
      if call.method == "getInitialLink" {
        let link = self?.pendingInitialDeepLink
        self?.pendingInitialDeepLink = nil
        result(link)
        return
      }
      result(FlutterMethodNotImplemented)
    }
  }
}
