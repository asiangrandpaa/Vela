import AVFoundation
import EventKitUI
import MessageUI
import UIKit

@MainActor final class PhoneActions: NSObject, @MainActor EKEventEditViewDelegate {
  private let store = EKEventStore()
  func cancel() {}
  func run(_ text: String) async throws -> String {
    guard UIApplication.shared.applicationState == .active,
      UIApplication.shared.isProtectedDataAvailable,
      let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(
        where: { $0.activationState == .foregroundActive }),
      let root = scene.keyWindow?.rootViewController
    else {
      return "Open Vela on your unlocked iPhone first."
    }
    guard let action = PhoneAction.parse(text) else {
      return "Try “Open Maps” or “Run shortcut” followed by a name."
    }
    func open(_ url: URL?, _ name: String) async -> String {
      guard let url, await UIApplication.shared.open(url) else {
        return "Couldn’t open \(name). Check that the app is installed."
      }
      return "Opened \(name)."
    }
    switch action {
    case .open(let url, let title): return await open(url, title)
    case .shortcut(let name, _): return await open(action.shortcutURL, "Shortcuts for \(name)")
    case .settings:
      return await open(URL(string: UIApplication.openSettingsURLString), "Vela settings")
    case .brightness(let amount):
      scene.screen.brightness = CGFloat(amount) / 100
      return "Brightness set to \(amount)%."
    case .flashlight(let on):
      guard let camera = AVCaptureDevice.default(for: .video), camera.hasTorch,
        camera.isTorchAvailable
      else {
        return "The flashlight isn’t available right now."
      }
      try camera.lockForConfiguration()
      defer { camera.unlockForConfiguration() }
      camera.torchMode = on ? .on : .off
      return on ? "Flashlight on." : "Flashlight off."
    case .battery:
      let device = UIDevice.current
      let wasMonitoring = device.isBatteryMonitoringEnabled
      device.isBatteryMonitoringEnabled = true
      defer { device.isBatteryMonitoringEnabled = wasMonitoring }
      guard device.batteryLevel >= 0 else { return "Battery level unavailable on this device." }
      return "Battery at \(Int((device.batteryLevel*100).rounded()))%."
    case .copy(let value):
      UIPasteboard.general.setItems(
        [["public.utf8-plain-text": value]], options: [.localOnly: true])
      return "Copied to this iPhone."
    case .event(let title):
      let edit = EKEventEditViewController()
      edit.eventStore = store
      edit.editViewDelegate = self
      let event = EKEvent(eventStore: store)
      event.title = title
      event.startDate = Date().addingTimeInterval(3600)
      event.endDate = event.startDate.addingTimeInterval(3600)
      edit.event = event
      root.present(edit, animated: true)
      return "Review the time and save in Calendar."
    case .message(let value):
      guard MFMessageComposeViewController.canSendText() else { return "Messages is unavailable." }
      let edit = MFMessageComposeViewController()
      edit.messageComposeDelegate = self
      edit.body = value
      root.present(edit, animated: true)
      return "Opened a message draft."
    case .email(let value):
      guard MFMailComposeViewController.canSendMail() else {
        return "Set up Mail to compose a draft."
      }
      let edit = MFMailComposeViewController()
      edit.mailComposeDelegate = self
      edit.setMessageBody(value, isHTML: false)
      root.present(edit, animated: true)
      return "Opened an email draft."
    case .define(let term):
      root.present(UIReferenceLibraryViewController(term: term), animated: true)
      return "Looked up “\(term)”."
    case .explain(let message): return message
    }
  }

  func eventEditViewController(
    _ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction
  ) {
    controller.dismiss(animated: true)
  }
}
extension PhoneActions: @MainActor MFMailComposeViewControllerDelegate,
  @MainActor MFMessageComposeViewControllerDelegate
{
  func mailComposeController(
    _ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult,
    error: Error?
  ) {
    controller.dismiss(animated: true)
  }
  func messageComposeViewController(
    _ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult
  ) {
    controller.dismiss(animated: true)
  }
}
