import SthmuxCore
import UserNotifications

struct Banner: Equatable {
  let item: ItemID
  let title, subtitle, body: String
}

protocol Notifier: AnyObject {
  func prepare()
  func send(_ banner: Banner)
  func withdraw(_ items: Set<ItemID>)
}

final class MacNotifier: NSObject, Notifier, UNUserNotificationCenterDelegate {
  private let center = UNUserNotificationCenter.current()
  private let onOpen: (ItemID) -> Void
  private var wanted: Set<String> = []
  private var hasAsked = false

  init(onOpen: @escaping (ItemID) -> Void) {
    self.onOpen = onOpen
    super.init()
    center.delegate = self
    center.removeAllDeliveredNotifications()
  }

  func prepare() {
    guard !hasAsked else { return }
    hasAsked = true
    center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
  }

  func send(_ banner: Banner) {
    let id = banner.item.uuidString, content = UNMutableNotificationContent()
    (content.title, content.subtitle, content.body, content.sound) = (banner.title, banner.subtitle, banner.body, .default)
    wanted.insert(id)
    center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) { [weak self] _ in
      DispatchQueue.main.async {
        guard let self, !self.wanted.contains(id) else { return }
        self.remove([id])
      }
    }
  }

  func withdraw(_ items: Set<ItemID>) {
    let ids = items.map(\.uuidString)
    wanted.subtract(ids)
    remove(ids)
  }

  private func remove(_ ids: [String]) {
    center.removePendingNotificationRequests(withIdentifiers: ids)
    center.removeDeliveredNotifications(withIdentifiers: ids)
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                              withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
    done([.banner, .list, .sound])
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                              withCompletionHandler done: @escaping () -> Void) {
    let item = ItemID(uuidString: response.notification.request.identifier)
    DispatchQueue.main.async {
      if response.actionIdentifier == UNNotificationDefaultActionIdentifier, let item { self.onOpen(item) }
      done()
    }
  }
}
