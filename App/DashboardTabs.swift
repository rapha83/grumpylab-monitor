import UIKit

/// Keep one controller per native tab. Switching tabs should never move a large
/// Auto Layout hierarchy between windows or start a second collection loop.
final class DashboardTabs: UITabBarController, UITabBarControllerDelegate {
  private var dashboards: [DashboardController] = []
  private(set) var current: DashboardController

  init(_ dashboard: DashboardController) {
    current = dashboard
    super.init(nibName: nil, bundle: nil)
    delegate = self
    let controllers = DashboardController.sections.enumerated().map { i, item in
      let page = i == 0 ? dashboard : DashboardController()
      page.attach(to: self, sharing: dashboard, page: i)
      dashboards.append(page)
      page.title = item.title
      let navigation = UINavigationController(rootViewController: page)
      navigation.tabBarItem = UITabBarItem(title: item.title, image: UIImage(systemName: item.symbol), tag: i)
      return navigation
    }
    setViewControllers(controllers, animated: false)
    view.tintColor = Palette.mint
  }
  required init?(coder: NSCoder) { fatalError() }

  private func activate(_ index: Int) {
    guard dashboards.indices.contains(index) else { return }
    let next = dashboards[index]
    guard current !== next else { return }
    let previous = current
    current = next
    next.resume(from: previous)
  }

  func tabBarController(_ tabBarController: UITabBarController,
                        shouldSelect viewController: UIViewController) -> Bool {
    if let index = viewControllers?.firstIndex(of: viewController) { activate(index) }
    return true
  }

  func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
    activate(selectedIndex)
  }

  func showPage(_ index: Int) {
    guard dashboards.indices.contains(index) else { return }
    if selectedIndex == index { current.selectPage(index); return }
    activate(index)
    selectedIndex = index
  }

  func discardInactivePages() {
    for page in dashboards where page !== current { page.discardContent() }
  }

  override func didReceiveMemoryWarning() {
    super.didReceiveMemoryWarning()
    discardInactivePages()
  }
}
