import AVFoundation
import Flutter
import UIKit

public class SwiftFlutterAudioOutputPlugin: NSObject, FlutterPlugin {
  var channel: FlutterMethodChannel?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "flutter_audio_output_plus", binaryMessenger: registrar.messenger())
    let instance = SwiftFlutterAudioOutputPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
    instance.channel = channel
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "getCurrentOutput" {
      result(getCurrentOutput())
    } else if call.method == "getAvailableInputs" {
      result(getAvailableInputs())
    } else if call.method == "changeToSpeaker" {
      result(changeToSpeaker())
    } else if call.method == "changeToReceiver" {
      result(changeToReceiver())
    } else if call.method == "changeToHeadphones" {
      result(changeToHeadphones())
    } else if call.method == "changeToBluetooth" {
      result(changeToBluetooth())
    } else if call.method == "setSpeakerOutputWithMicInput" {
      result(setSpeakerOutputWithMicInput())
    } else if call.method == "getPlatformVersion" {
      result("iOS " + UIDevice.current.systemVersion)
    } else {
      result(FlutterMethodNotImplemented)
    }
  }
  func getCurrentOutput() -> [String] {
    let currentRoute = AVAudioSession.sharedInstance().currentRoute
    //        print("hello \(currentRoute.outputs)")
    for output in currentRoute.outputs {
      return getInfo(output)
    }
    return ["unknown", "0"]
  }

  func getAvailableInputs() -> [[String]] {
    var arr = [[String]]()
    if let inputs = AVAudioSession.sharedInstance().availableInputs {
      //            print("availableInputs \(inputs.count)")
      for input in inputs {
        arr.append(getInfo(input))
      }
    }
    return arr
  }

  func getInfo(_ input: AVAudioSessionPortDescription) -> [String] {
    //        print(input.portType)
    var type = "0"
    let port = AVAudioSession.Port.self
    switch input.portType {
    case port.builtInReceiver, port.builtInMic:
      type = "1"
      break
    case port.builtInSpeaker:
      type = "2"
      break
    case port.headsetMic, port.headphones:
      type = "3"
      break
    case port.bluetoothA2DP, port.bluetoothLE, port.bluetoothHFP:
      type = "4"
      break
    default:
      type = "0"
    }
    return [input.portName, type]
  }

  func changeToSpeaker() -> Bool {
    do {
      let audioSession = AVAudioSession.sharedInstance()

      // 临时设置音频会话类别，禁用蓝牙以强制使用扬声器
      try audioSession.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
      try audioSession.setActive(true)

      // 强制使用扬声器输出
      try audioSession.overrideOutputAudioPort(AVAudioSession.PortOverride.speaker)

      // 等待一小段时间确保设置生效
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
        // 恢复原始音频会话设置（允许蓝牙），但保持扬声器输出
        do {
          try audioSession.setCategory(
            .playAndRecord, mode: .default,
            options: [.allowBluetooth, .allowBluetoothA2DP, .defaultToSpeaker])
          try audioSession.setActive(true)
        } catch {
          print("Error restoring audio session: \(error)")
        }
      }

      print("Successfully switched to speaker")
      return true
    } catch {
      print("Error changing to speaker: \(error)")
      return false
    }
  }

  func changeToReceiver() -> Bool {
    do {
      try AVAudioSession.sharedInstance().overrideOutputAudioPort(AVAudioSession.PortOverride.none)
      return true
    } catch {
      print("Error changing to receiver: \(error)")
      return false
    }
  }

  func changeToHeadphones() -> Bool {
    return changeByPortType([AVAudioSession.Port.headsetMic])
  }

  func changeToBluetooth() -> Bool {
    let arr = [
      AVAudioSession.Port.bluetoothLE, AVAudioSession.Port.bluetoothHFP,
      AVAudioSession.Port.bluetoothA2DP,
    ]
    return changeByPortType(arr)
  }

  func changeByPortType(_ ports: [AVAudioSession.Port]) -> Bool {
    let currentRoute = AVAudioSession.sharedInstance().currentRoute
    for output in currentRoute.outputs {
      if ports.firstIndex(of: output.portType) != nil {
        return true
      }
    }
    if let inputs = AVAudioSession.sharedInstance().availableInputs {
      for input in inputs {
        if ports.firstIndex(of: input.portType) != nil {
          try? AVAudioSession.sharedInstance().setPreferredInput(input)
          return true
        }
      }
    }
    return false
  }

  /// 设置混合音频路由：扬声器输出 + 麦克风输入
  /// 即使蓝牙耳机已连接，也强制使用扬声器播放和内置麦克风录音
  func setSpeakerOutputWithMicInput() -> Bool {
    do {
      let audioSession = AVAudioSession.sharedInstance()

      print("Setting speaker output with mic input mode")

      // 设置音频会话类别，允许录音和播放，但优先使用内置设备
      try audioSession.setCategory(
        .playAndRecord,
        mode: .default,
        options: [.allowBluetooth, .defaultToSpeaker, .allowBluetoothA2DP])

      // 激活音频会话
      try audioSession.setActive(true)

      // 强制输出到扬声器
      try audioSession.overrideOutputAudioPort(.speaker)

      // 尝试设置首选输入为内置麦克风
      if let availableInputs = audioSession.availableInputs {
        for input in availableInputs {
          // 寻找内置麦克风
          if input.portType == .builtInMic {
            try audioSession.setPreferredInput(input)
            print("Successfully set built-in microphone as preferred input")
            break
          }
        }
      }

      // 验证当前路由
      let currentRoute = audioSession.currentRoute
      var speakerFound = false
      var micFound = false

      for output in currentRoute.outputs {
        if output.portType == .builtInSpeaker {
          speakerFound = true
          print("Output: Built-in speaker active")
        }
      }

      for input in currentRoute.inputs {
        if input.portType == .builtInMic {
          micFound = true
          print("Input: Built-in microphone active")
        }
      }

      print("Mixed mode result - Speaker: \(speakerFound), Built-in Mic: \(micFound)")

      return speakerFound || micFound  // 至少有一个设置成功就算成功

    } catch {
      print("Error setting speaker output with mic input: \(error)")
      return false
    }
  }

  public override init() {
    super.init()
    setupAudioSession()
    registerAudioRouteChangeBlock()
  }

  func setupAudioSession() {
    do {
      let audioSession = AVAudioSession.sharedInstance()
      try audioSession.setCategory(
        .playAndRecord, mode: .default, options: [.allowBluetooth, .allowBluetoothA2DP])
      try audioSession.setActive(true)
    } catch {
      print("Error setting up audio session: \(error)")
    }
  }

  func registerAudioRouteChangeBlock() {
    NotificationCenter.default.addObserver(
      forName: AVAudioSession.routeChangeNotification, object: AVAudioSession.sharedInstance(),
      queue: nil
    ) { [weak self] notification in
      guard let self = self,
        let userInfo = notification.userInfo,
        let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
        let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue)
      else {
        return
      }
      print("registerAudioRouteChangeBlock \(reason)")
      self.channel?.invokeMethod("inputChanged", arguments: 1)
    }
  }
}
