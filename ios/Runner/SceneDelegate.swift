import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    let appDelegate = UIApplication.shared.delegate as? AppDelegate
    if let response = connectionOptions.notificationResponse {
      appDelegate?.receiveStagingNotificationTap(
        response.notification.request.content.userInfo
      )
    }
    for activity in connectionOptions.userActivities {
      if activity.activityType == NSUserActivityTypeBrowsingWeb,
         let url = activity.webpageURL {
        _ = appDelegate?.receiveDeepLink(url)
      }
    }
    for context in connectionOptions.urlContexts {
      _ = appDelegate?.receiveDeepLink(context.url)
    }
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  override func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
    if userActivity.activityType == NSUserActivityTypeBrowsingWeb,
       let url = userActivity.webpageURL {
      _ = (UIApplication.shared.delegate as? AppDelegate)?.receiveDeepLink(url)
    }
    super.scene(scene, continue: userActivity)
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    let appDelegate = UIApplication.shared.delegate as? AppDelegate
    for context in URLContexts {
      _ = appDelegate?.receiveDeepLink(context.url)
    }
    super.scene(scene, openURLContexts: URLContexts)
  }
}
