import AVFoundation
import Flutter
import MediaPlayer
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var audioChannel: FlutterMethodChannel?
  private var isCallSessionActive = false
  private var activeRoomCode = ""
  private var callStartedAt: Date?
  private var remoteCommandsRegistered = false
  private static let callNotificationId = "motolink_call_status"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()
    let channel = FlutterMethodChannel(
      name: "jp.motolink.motolink_talk/audio_service",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handleAudioCall(call, result: result)
    }
    self.audioChannel = channel
  }

  private func handleAudioCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "startCallService":
      let args = call.arguments as? [String: Any]
      let useSpeaker = (args?["useSpeaker"] as? Bool) ?? false
      let roomCode = (args?["roomCode"] as? String) ?? ""
      let statusText = (args?["statusText"] as? String) ?? "通話接続中..."
      isCallSessionActive = true
      activeRoomCode = roomCode
      callStartedAt = Date()
      configureAudioSession(useSpeaker: useSpeaker)
      activateLockScreenIndicators(statusText: statusText, roomCode: roomCode)
      result(true)
    case "updateCallStatus":
      let args = call.arguments as? [String: Any]
      let statusText = (args?["statusText"] as? String) ?? "通話中"
      if let roomCode = args?["roomCode"] as? String, !roomCode.isEmpty {
        activeRoomCode = roomCode
      }
      if isCallSessionActive {
        updateLockScreenNowPlaying(statusText: statusText, roomCode: activeRoomCode)
        postOrUpdateCallNotification(statusText: statusText, roomCode: activeRoomCode, isInitial: false)
      }
      result(true)
    case "stopCallService":
      isCallSessionActive = false
      activeRoomCode = ""
      callStartedAt = nil
      clearLockScreenIndicators()
      deactivateAudioSession()
      result(true)
    case "setAudioRoute":
      let args = call.arguments as? [String: Any]
      let useSpeaker = (args?["useSpeaker"] as? Bool) ?? false
      configureAudioSession(useSpeaker: useSpeaker)
      result(true)
    case "isBluetoothIntercomConnected":
      result(isBluetoothConnected())
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func configureAudioSession(useSpeaker: Bool) {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(
        .playAndRecord,
        mode: .voiceChat,
        options: [.allowBluetooth, .allowBluetoothA2DP]
      )
      try session.setActive(true)
      if useSpeaker {
        try session.overrideOutputAudioPort(.speaker)
      } else {
        try session.overrideOutputAudioPort(.none)
      }
    } catch {
      NSLog("MotoLink AVAudioSession error: \(error.localizedDescription)")
    }
  }

  private func deactivateAudioSession() {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.overrideOutputAudioPort(.none)
      try session.setActive(false, options: .notifyOthersOnDeactivation)
    } catch {
      NSLog("MotoLink AVAudioSession deactivate error: \(error.localizedDescription)")
    }
  }

  private func isBluetoothConnected() -> Bool {
    let session = AVAudioSession.sharedInstance()
    return session.currentRoute.outputs.contains { output in
      output.portType == .bluetoothHFP ||
        output.portType == .bluetoothA2DP ||
        output.portType == .bluetoothLE
    }
  }

  private func activateLockScreenIndicators(statusText: String, roomCode: String) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, self.isCallSessionActive else { return }
      UIApplication.shared.beginReceivingRemoteControlEvents()
      self.setupRemoteCommandsIfNeeded()
      self.updateLockScreenNowPlaying(statusText: statusText, roomCode: roomCode)
    }

    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert, .badge]) { [weak self] granted, _ in
      guard let self = self, granted, self.isCallSessionActive else { return }
      self.postOrUpdateCallNotification(statusText: statusText, roomCode: roomCode, isInitial: true)
    }
  }

  private func setupRemoteCommandsIfNeeded() {
    guard !remoteCommandsRegistered else { return }
    remoteCommandsRegistered = true
    let center = MPRemoteCommandCenter.shared()
    center.playCommand.isEnabled = true
    center.pauseCommand.isEnabled = true
    center.togglePlayPauseCommand.isEnabled = true
    center.playCommand.addTarget { [weak self] _ in
      self?.audioChannel?.invokeMethod("onRemoteMuteToggle", arguments: nil)
      return .success
    }
    center.pauseCommand.addTarget { [weak self] _ in
      self?.audioChannel?.invokeMethod("onRemoteMuteToggle", arguments: nil)
      return .success
    }
    center.togglePlayPauseCommand.addTarget { [weak self] _ in
      self?.audioChannel?.invokeMethod("onRemoteMuteToggle", arguments: nil)
      return .success
    }
  }

  private func teardownRemoteCommands() {
    guard remoteCommandsRegistered else { return }
    let center = MPRemoteCommandCenter.shared()
    center.playCommand.removeTarget(nil)
    center.pauseCommand.removeTarget(nil)
    center.togglePlayPauseCommand.removeTarget(nil)
    center.playCommand.isEnabled = false
    center.pauseCommand.isEnabled = false
    center.togglePlayPauseCommand.isEnabled = false
    remoteCommandsRegistered = false
  }

  private func loadAppIconImage() -> UIImage? {
    if let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any],
       let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
       let files = primary["CFBundleIconFiles"] as? [String],
       let last = files.last,
       let img = UIImage(named: last) {
      return img
    }
    return UIImage(named: "AppIcon60x60") ?? UIImage(named: "AppIcon")
  }

  private func updateLockScreenNowPlaying(statusText: String, roomCode: String) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, self.isCallSessionActive else { return }
      let title = statusText.isEmpty ? "MotoLink Talk 通話中" : statusText
      let subtitle = roomCode.isEmpty ? "MotoLink Talk" : "ROOM \(roomCode)"
      var info: [String: Any] = [
        MPMediaItemPropertyTitle: title,
        MPMediaItemPropertyArtist: subtitle,
        MPMediaItemPropertyAlbumTitle: "MotoLink Talk",
        MPNowPlayingInfoPropertyIsLiveStream: true,
        MPNowPlayingInfoPropertyPlaybackRate: 1.0,
        MPNowPlayingInfoPropertyElapsedPlaybackTime: Date().timeIntervalSince(self.callStartedAt ?? Date()),
      ]
      if let icon = self.loadAppIconImage() {
        info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: icon.size) { _ in icon }
      }
      let center = MPNowPlayingInfoCenter.default()
      center.nowPlayingInfo = info
      center.playbackState = .playing
    }
  }

  private func postOrUpdateCallNotification(statusText: String, roomCode: String, isInitial: Bool) {
    let center = UNUserNotificationCenter.current()
    center.getNotificationSettings { [weak self] settings in
      guard let self = self, self.isCallSessionActive else { return }
      guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
        return
      }
      let content = UNMutableNotificationContent()
      content.title = roomCode.isEmpty ? "MotoLink Talk 通話中" : "MotoLink Talk（ROOM \(roomCode)）"
      content.body = "\(statusText) ・ バックグラウンド動作中"
      content.sound = nil
      if #available(iOS 15.0, *) {
        content.interruptionLevel = isInitial ? .active : .passive
      }
      let req = UNNotificationRequest(
        identifier: AppDelegate.callNotificationId,
        content: content,
        trigger: nil
      )
      center.add(req, withCompletionHandler: nil)
    }
  }

  private func clearLockScreenIndicators() {
    DispatchQueue.main.async { [weak self] in
      let nowPlaying = MPNowPlayingInfoCenter.default()
      nowPlaying.nowPlayingInfo = nil
      nowPlaying.playbackState = .stopped
      UIApplication.shared.endReceivingRemoteControlEvents()
      self?.teardownRemoteCommands()
    }
    let center = UNUserNotificationCenter.current()
    center.removeDeliveredNotifications(withIdentifiers: [AppDelegate.callNotificationId])
    center.removePendingNotificationRequests(withIdentifiers: [AppDelegate.callNotificationId])
  }
}
