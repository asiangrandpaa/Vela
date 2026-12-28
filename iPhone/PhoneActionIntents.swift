#if os(iOS)
  import AppIntents
  import Combine
  import UIKit

  /// A cold launch can deliver an intent before SwiftUI attaches its subscriber.
  /// Keep only the most recent request in memory and expire it on backgrounding.
  @MainActor
  final class PhoneIntentInbox: ObservableObject {
    enum Request {
      case listen
      case command(String)
    }

    static let shared = PhoneIntentInbox()
    @Published private(set) var request: Request?
    private var delivery: Task<Void, Never>?
    private var backgroundObserver: AnyCancellable?

    private init() {
      backgroundObserver = NotificationCenter.default.publisher(
        for: UIApplication.didEnterBackgroundNotification
      )
      .sink { [weak self] _ in self?.consume() }
    }

    func submit(_ next: Request) {
      delivery?.cancel()
      request = nil
      delivery = Task { [weak self] in
        // Siri may still be relinquishing focus and audio when perform() returns.
        let deadline = ContinuousClock.now + .seconds(10)
        repeat {
          do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
          guard ContinuousClock.now < deadline else { return }
          guard UIApplication.shared.applicationState == .active,
            UIApplication.shared.isProtectedDataAvailable
          else { continue }
          self?.request = next
          return
        } while !Task.isCancelled
      }
    }

    func consume() {
      delivery?.cancel()
      delivery = nil
      // @Published emits during willSet. Clear on the next turn to avoid replay.
      Task { [weak self] in self?.request = nil }
    }
  }

  struct ListenWithVelaIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Listening"
    static let description = IntentDescription("Open Vela and listen for a command on this iPhone.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static let openAppWhenRun = true
    @available(iOS 26, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @MainActor
    func perform() async throws -> some IntentResult {
      PhoneIntentInbox.shared.submit(.listen)
      return .result()
    }
  }

  struct CommandWithVelaIntent: AppIntent {
    static let title: LocalizedStringResource = "Run an iPhone Command"
    static let description = IntentDescription(
      "Open Vela to run a local iPhone action, such as opening Maps.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static let openAppWhenRun = true
    @available(iOS 26, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "Command", requestValueDialog: "What would you like to do on this iPhone?")
    var command: String

    @MainActor
    func perform() async throws -> some IntentResult {
      PhoneIntentInbox.shared.submit(.command(command))
      return .result()
    }
  }

  struct VelaPhoneShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
      AppShortcut(
        intent: ListenWithVelaIntent(),
        phrases: ["Start listening with \(.applicationName)", "Talk to \(.applicationName)"],
        shortTitle: "Start Listening", systemImageName: "waveform"
      )
      AppShortcut(
        intent: CommandWithVelaIntent(),
        phrases: ["Run a command with \(.applicationName)", "Ask \(.applicationName)"],
        shortTitle: "Run iPhone Command", systemImageName: "iphone"
      )
    }
  }
#endif
