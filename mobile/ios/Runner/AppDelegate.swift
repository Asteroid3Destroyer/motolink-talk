import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var audioChannel: FlutterMethodChannel?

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
      configureAudioSession(useSpeaker: useSpeaker)
      result(true)
    case "updateCallStatus":
      result(true)
    case "stopCallService":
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
        options: [.allowBluetooth, .allowBluetoothA2DP, .mixWithOthers]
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
}
