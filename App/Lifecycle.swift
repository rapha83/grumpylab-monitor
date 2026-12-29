import UIKit

// The preference survives a relaunch. The idle timer override never does.
@MainActor enum ScreenAwake {
  private static let key = "keepScreenAwake"
  private static var active = false
  static var enabled: Bool {
    get { UserDefaults.standard.bool(forKey: key) }
    set {
      UserDefaults.standard.set(newValue, forKey: key)
      apply()
    }
  }

  static func setActive(_ value: Bool) {
    active = value
    apply()
  }

  private static func apply() {
    UIApplication.shared.isIdleTimerDisabled = active && enabled
  }
}

@main final class AppDelegate: UIResponder, UIApplicationDelegate {}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?
  private let dashboard = DashboardController()

  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    guard let scene = scene as? UIWindowScene else { return }
    let window = UIWindow(windowScene: scene)
    #if compiler(>=6.4)
    if #available(iOS 27.1, macCatalyst 27.1, *), window.traitCollection.userInterfaceIdiom == .phone {
      window.rootViewController = DashboardTabs(dashboard)
    } else {
      window.rootViewController = dashboard
    }
    #else
    window.rootViewController = dashboard
    #endif
    self.window = window
    window.makeKeyAndVisible()
  }

  private func setActive(_ value: Bool) {
    ScreenAwake.setActive(value)
    (dashboard.systemTabs?.current ?? dashboard).setActive(value)
  }

  func sceneDidBecomeActive(_ scene: UIScene) { setActive(true) }
  func sceneWillResignActive(_ scene: UIScene) { setActive(false) }
  func sceneDidEnterBackground(_ scene: UIScene) { ScreenAwake.setActive(false) }
  func sceneDidDisconnect(_ scene: UIScene) { setActive(false) }
}
