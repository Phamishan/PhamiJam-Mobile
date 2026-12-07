import Flutter
import UIKit
import app_links

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
  private var backgroundChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(appDidEnterBackground),
      name: UIApplication.didEnterBackgroundNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(appWillEnterForeground),
      name: UIApplication.willEnterForegroundNotification,
      object: nil
    )
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    AppLinks.shared.defaultUrlHandling = .availability

    // youtube_embed_engine.dart calls "hold" when a song ends or fails while
    // the app is in the background, so it has time to start the next one.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PhamiJamBackground") {
      let channel = FlutterMethodChannel(
        name: "phamijam/background",
        binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { [weak self] call, result in
        guard call.method == "hold" else {
          result(FlutterMethodNotImplemented)
          return
        }
        let seconds = (call.arguments as? NSNumber)?.doubleValue ?? 20
        self?.holdBackground(seconds: seconds)
        result(nil)
      }
      backgroundChannel = channel
    }
  }

  // When the app leaves the screen, WebKit pauses YouTube's player and the
  // app restarts it within a few seconds (see youtube_embed_engine.dart).
  // Ask iOS for a little time so the app isn't suspended before then; once
  // the player is playing again, the audio background mode keeps it running.
  @objc private func appDidEnterBackground() {
    holdBackground(seconds: 15)
  }

  // Starts the new task before ending the old one, so there is no moment
  // without one.
  private func holdBackground(seconds: Double) {
    let previous = backgroundTask
    let task = UIApplication.shared.beginBackgroundTask(withName: "PhamiJamPlayback") {
      [weak self] in
      guard let self = self else { return }
      self.endBackgroundTask(self.backgroundTask)
    }
    guard task != .invalid else { return }
    backgroundTask = task
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
      self?.endBackgroundTask(task)
    }
    if previous != .invalid && previous != task {
      UIApplication.shared.endBackgroundTask(previous)
    }
  }

  @objc private func appWillEnterForeground() {
    endBackgroundTask(backgroundTask)
  }

  // Ends the task only if it is still the current one; one that was replaced
  // has already been ended.
  private func endBackgroundTask(_ task: UIBackgroundTaskIdentifier) {
    guard task != .invalid, task == backgroundTask else { return }
    UIApplication.shared.endBackgroundTask(task)
    backgroundTask = .invalid
  }
}
