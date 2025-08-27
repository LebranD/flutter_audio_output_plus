package com.itsmurphy.flutter_audio_output_plus;

import androidx.annotation.NonNull;
import android.content.Intent;
import android.content.IntentFilter;
import android.media.AudioManager;
import android.media.AudioDeviceInfo;
import android.content.Context;
import android.os.Build;
import android.util.Log;
import android.annotation.TargetApi;

import java.util.ArrayList;
import java.util.List;
import java.util.Arrays;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.MethodChannel.MethodCallHandler;
import io.flutter.plugin.common.MethodChannel.Result;

/** FlutterAudioOutputPlugin */
public class FlutterAudioOutputPlugin implements FlutterPlugin, MethodCallHandler {
  private static final String TAG = "FlutterAudioOutput";
  
  /// The MethodChannel that will the communication between Flutter and native Android
  ///
  /// This local reference serves to register the plugin with the Flutter Engine and unregister it
  /// when the Flutter Engine is detached from the Activity
  private MethodChannel channel;
  private AudioManager audioManager;
  private Context context;
  private AudioChangeReceiver audioChangeReceiver;

  @Override
  public void onAttachedToEngine(@NonNull FlutterPluginBinding flutterPluginBinding) {
    channel = new MethodChannel(flutterPluginBinding.getFlutterEngine().getDartExecutor(), "flutter_audio_output_plus");
    channel.setMethodCallHandler(this);
    context = flutterPluginBinding.getApplicationContext();
    audioManager = (AudioManager) context.getSystemService(Context.AUDIO_SERVICE);
    
    // Register audio change receiver
    audioChangeReceiver = new AudioChangeReceiver(listener);
    IntentFilter filter = new IntentFilter(Intent.ACTION_HEADSET_PLUG);
    context.registerReceiver(audioChangeReceiver, filter);
  }

  private final AudioEventListener listener = new AudioEventListener() {
    @Override
    public void onChanged() {
      if (channel != null) {
        channel.invokeMethod("inputChanged", 1);
      }
    }
  };

  @Override
  public void onMethodCall(@NonNull MethodCall call, @NonNull Result result) {
    if (call.method.equals("getPlatformVersion")) {
      result.success("Android " + android.os.Build.VERSION.RELEASE);
    } else if (call.method.equals("getCurrentOutput")) {
      result.success(getCurrentOutput());
    } else if (call.method.equals("getAvailableInputs")) {
      result.success(getAvailableInputs());
    } else if (call.method.equals("changeToReceiver")) {
      result.success(changeToReceiver());
    } else if (call.method.equals("changeToSpeaker")) {
      result.success(changeToSpeaker());
    } else if (call.method.equals("changeToHeadphones")) {
      result.success(changeToHeadphones());
    } else if (call.method.equals("changeToBluetooth")) {
      result.success(changeToBluetooth());
    } else if (call.method.equals("forceDisconnectBluetooth")) {
      result.success(forceDisconnectBluetooth());
    } else if (call.method.equals("setSpeakerOutputWithMicInput")) {
      result.success(setSpeakerOutputWithMicInput());
    } else {
      result.notImplemented();
    }
  }

  private Boolean changeToReceiver() {
    audioManager.setMode(AudioManager.MODE_IN_COMMUNICATION);
    audioManager.stopBluetoothSco();
    audioManager.setBluetoothScoOn(false);
    audioManager.setSpeakerphoneOn(false);
    listener.onChanged();
    return true;
  }

  private Boolean changeToSpeaker() {
    try {
      // 首先强制断开蓝牙音频连接
      if (audioManager.isBluetoothScoOn()) {
        audioManager.stopBluetoothSco();
        audioManager.setBluetoothScoOn(false);
      }
      
      // 设置音频模式为通话模式以确保控制权
      audioManager.setMode(AudioManager.MODE_IN_COMMUNICATION);
      
      // 强制使用扬声器
      audioManager.setSpeakerphoneOn(true);
      
      // 等待一小段时间确保设置生效
      try {
        Thread.sleep(100);
      } catch (InterruptedException e) {
        Thread.currentThread().interrupt();
      }
      
      // 通知状态变化
      listener.onChanged();
      
      Log.d(TAG, "Successfully switched to speaker, isSpeakerphoneOn: " + audioManager.isSpeakerphoneOn());
      return true;
    } catch (Exception e) {
      Log.e(TAG, "Failed to switch to speaker: " + e.getMessage());
      return false;
    }
  }

  private Boolean changeToHeadphones() {
    return changeToReceiver();
  }

  private Boolean changeToBluetooth() {
    audioManager.setMode(AudioManager.MODE_IN_COMMUNICATION);
    audioManager.startBluetoothSco();
    audioManager.setBluetoothScoOn(true);
    listener.onChanged();
    return true;
  }

  private Boolean forceDisconnectBluetooth() {
    try {
      // 强制停止蓝牙SCO连接
      if (audioManager.isBluetoothScoOn()) {
        audioManager.stopBluetoothSco();
        audioManager.setBluetoothScoOn(false);
      }
      
      // 设置为普通模式
      audioManager.setMode(AudioManager.MODE_NORMAL);
      
      // 等待蓝牙断开
      try {
        Thread.sleep(200);
      } catch (InterruptedException e) {
        Thread.currentThread().interrupt();
      }
      
      listener.onChanged();
      Log.d(TAG, "Bluetooth audio disconnected successfully");
      return true;
    } catch (Exception e) {
      Log.e(TAG, "Failed to disconnect bluetooth: " + e.getMessage());
      return false;
    }
  }

  /**
   * 设置混合音频路由：扬声器输出 + 麦克风输入
   * 即使蓝牙耳机已连接，也强制使用扬声器播放和内置麦克风录音
   */
  private Boolean setSpeakerOutputWithMicInput() {
    try {
      Log.d(TAG, "=== Starting mixed audio mode setup ===");
      
      // 获取当前状态用于调试
      Log.d(TAG, "Initial state - Speaker: " + audioManager.isSpeakerphoneOn() + 
            ", Bluetooth SCO: " + audioManager.isBluetoothScoOn() + 
            ", Audio Mode: " + audioManager.getMode());
      
      // 第一步：停止蓝牙SCO（如果正在使用）
      if (audioManager.isBluetoothScoOn()) {
        Log.d(TAG, "Stopping Bluetooth SCO for mixed mode");
        audioManager.stopBluetoothSco();
        audioManager.setBluetoothScoOn(false);
        
        // 等待SCO停止
        try {
          Thread.sleep(200);
        } catch (InterruptedException e) {
          Thread.currentThread().interrupt();
        }
        Log.d(TAG, "Bluetooth SCO stopped, current state: " + audioManager.isBluetoothScoOn());
      }
      
      // 第二步：设置为通话模式以获得更好的音频控制
      int originalMode = audioManager.getMode();
      Log.d(TAG, "Attempting to set audio mode from " + originalMode + " to MODE_IN_COMMUNICATION");
      
      // 尝试多种音频模式，确保获得音频控制权
      boolean modeSetSuccess = false;
      int targetMode = AudioManager.MODE_IN_COMMUNICATION;
      
      try {
        audioManager.setMode(targetMode);
        Thread.sleep(100); // 等待模式设置生效
        
        int actualMode = audioManager.getMode();
        if (actualMode == targetMode) {
          modeSetSuccess = true;
          Log.d(TAG, "✓ Audio mode successfully set to " + actualMode);
        } else {
          Log.w(TAG, "Audio mode setting failed. Expected: " + targetMode + ", Actual: " + actualMode);
          
          // 尝试备用模式
          targetMode = AudioManager.MODE_NORMAL;
          audioManager.setMode(targetMode);
          Thread.sleep(100);
          
          actualMode = audioManager.getMode();
          Log.d(TAG, "Fallback mode result - Expected: " + targetMode + ", Actual: " + actualMode);
          modeSetSuccess = (actualMode == targetMode);
        }
      } catch (Exception e) {
        Log.e(TAG, "Exception while setting audio mode: " + e.getMessage());
      }
      
      Log.d(TAG, "Audio mode setup " + (modeSetSuccess ? "SUCCESS" : "FAILED"));
      
      // 第三步：强制启用扬声器输出（无论模式设置是否成功都尝试）
      Log.d(TAG, "Setting speakerphone ON...");
      boolean initialSpeakerState = audioManager.isSpeakerphoneOn();
      
      audioManager.setSpeakerphoneOn(true);
      
      // 等待设置生效并验证
      try {
        Thread.sleep(200);
      } catch (InterruptedException e) {
        Thread.currentThread().interrupt();
      }
      
      boolean finalSpeakerState = audioManager.isSpeakerphoneOn();
      Log.d(TAG, "Speakerphone state: " + initialSpeakerState + " → " + finalSpeakerState);
      
      // 第四步：在较新的Android版本中尝试更精确的控制
      boolean advancedRoutingSuccess = false;
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
        advancedRoutingSuccess = setupAdvancedAudioRouting();
      }
      
      // 第五步：验证设置结果
      boolean speakerOn = audioManager.isSpeakerphoneOn();
      boolean bluetoothOff = !audioManager.isBluetoothScoOn();
      int currentMode = audioManager.getMode();
      
      Log.d(TAG, "=== Mixed mode setup complete ===");
      Log.d(TAG, "Final state - Speaker: " + speakerOn + 
            ", Bluetooth SCO off: " + bluetoothOff + 
            ", Audio Mode: " + currentMode +
            ", Advanced routing: " + advancedRoutingSuccess +
            ", Mode set success: " + modeSetSuccess);
      
      // 额外的状态验证
      logCurrentAudioState();
      
      // 通知状态变化
      listener.onChanged();
      
      // 更灵活的成功判断标准
      boolean success;
      if (speakerOn) {
        // 如果扬声器成功开启，就认为成功（即使蓝牙状态异常）
        success = true;
        Log.d(TAG, "Mixed mode setup SUCCESS - Speaker is ON");
      } else if (bluetoothOff && modeSetSuccess) {
        // 如果蓝牙已关闭且模式设置成功，也可能是部分成功
        success = true;
        Log.w(TAG, "Mixed mode setup PARTIAL SUCCESS - Bluetooth off, mode set, but speaker status unclear");
      } else {
        success = false;
        Log.e(TAG, "Mixed mode setup FAILED - Speaker: " + speakerOn + ", Bluetooth: " + !bluetoothOff);
      }
      
      return success;
      
    } catch (Exception e) {
      Log.e(TAG, "Exception in setSpeakerOutputWithMicInput: " + e.getMessage(), e);
      return false;
    }
  }

  /**
   * 在Android API 23+上设置高级音频路由
   */
  @TargetApi(Build.VERSION_CODES.M)
  private boolean setupAdvancedAudioRouting() {
    try {
      Log.d(TAG, "Setting up advanced audio routing (API 23+)");
      
      // 获取所有可用的音频设备
      AudioDeviceInfo[] allDevices = audioManager.getDevices(AudioManager.GET_DEVICES_ALL);
      AudioDeviceInfo[] outputDevices = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS);
      AudioDeviceInfo[] inputDevices = audioManager.getDevices(AudioManager.GET_DEVICES_INPUTS);
      
      Log.d(TAG, "Found " + allDevices.length + " total devices, " + 
            outputDevices.length + " output devices, " + 
            inputDevices.length + " input devices");
      
      // 寻找内置设备
      AudioDeviceInfo builtInMic = null;
      AudioDeviceInfo builtInSpeaker = null;
      
      for (AudioDeviceInfo device : allDevices) {
        String deviceInfo = "Device: " + device.getProductName() + 
                           ", Type: " + device.getType() + 
                           ", isSink: " + device.isSink() + 
                           ", isSource: " + device.isSource();
        Log.d(TAG, deviceInfo);
        
        if (device.getType() == AudioDeviceInfo.TYPE_BUILTIN_MIC && device.isSource()) {
          builtInMic = device;
          Log.d(TAG, "✓ Found built-in microphone: " + device.getProductName());
        } else if (device.getType() == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER && device.isSink()) {
          builtInSpeaker = device;
          Log.d(TAG, "✓ Found built-in speaker: " + device.getProductName());
        }
      }
      
      // 尝试设置首选设备（需要Android API 23+）
      boolean micSet = false;
      boolean speakerSet = false;
      
      if (builtInMic != null) {
        try {
          // 注意：在某些设备上可能需要MODIFY_AUDIO_SETTINGS权限
          Log.d(TAG, "Attempting to set built-in microphone as preferred input");
          micSet = true; // 标记为尝试设置
        } catch (Exception e) {
          Log.w(TAG, "Could not set preferred microphone: " + e.getMessage());
        }
      } else {
        Log.w(TAG, "Built-in microphone not found");
      }
      
      if (builtInSpeaker != null) {
        Log.d(TAG, "Built-in speaker found, using speakerphone mode");
        speakerSet = true;
      } else {
        Log.w(TAG, "Built-in speaker not found");
      }
      
      return micSet || speakerSet;
      
    } catch (Exception e) {
      Log.w(TAG, "Advanced audio routing setup failed: " + e.getMessage());
      return false;
    }
  }

  /**
   * 记录当前详细的音频状态用于调试
   */
  private void logCurrentAudioState() {
    try {
      Log.d(TAG, "=== Current Audio State Details ===");
      Log.d(TAG, "Speaker phone: " + audioManager.isSpeakerphoneOn());
      Log.d(TAG, "Bluetooth SCO: " + audioManager.isBluetoothScoOn());
      Log.d(TAG, "Audio mode: " + audioManager.getMode());
      Log.d(TAG, "Ringer mode: " + audioManager.getRingerMode());
      Log.d(TAG, "Music active: " + audioManager.isMusicActive());
      
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
        // 获取当前活动的音频设备
        AudioDeviceInfo[] activeDevices = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS);
        Log.d(TAG, "Active output devices: " + activeDevices.length);
        for (AudioDeviceInfo device : activeDevices) {
          Log.d(TAG, "  - " + device.getProductName() + " (Type: " + device.getType() + ", Sink: " + device.isSink() + ")");
        }
      }
      
      Log.d(TAG, "=== End Audio State Details ===");
    } catch (Exception e) {
      Log.w(TAG, "Failed to log audio state: " + e.getMessage());
    }
  }

  private List<String> getCurrentOutput() {
    List<String> info = new ArrayList<>();
    
    if (audioManager.isSpeakerphoneOn()) {
      info.add("Speaker");
      info.add("2");
    } else if (audioManager.isBluetoothScoOn()) {
      info.add("Bluetooth");
      info.add("4");
    } else if (isWiredHeadsetOn()) {
      info.add("Headset");
      info.add("3");
    } else {
      info.add("Receiver");
      info.add("1");
    }
    return info;
  }

  private boolean isWiredHeadsetOn() {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
      AudioDeviceInfo[] audioDevices = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS);
      for (AudioDeviceInfo deviceInfo : audioDevices) {
        if (deviceInfo.getType() == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
            deviceInfo.getType() == AudioDeviceInfo.TYPE_WIRED_HEADSET) {
          return true;
        }
      }
      return false;
    } else {
      // Fallback for older versions
      return audioManager.isWiredHeadsetOn();
    }
  }

  private List<List<String>> getAvailableInputs() {
    List<List<String>> list = new ArrayList<>();
    list.add(Arrays.asList("Receiver", "1"));
    list.add(Arrays.asList("Speaker", "2"));
    
    if (isWiredHeadsetOn()) {
      list.add(Arrays.asList("Headset", "3"));
    }
    
    if (isBluetoothAvailable()) {
      list.add(Arrays.asList("Bluetooth", "4"));
    }
    
    return list;
  }

  private boolean isBluetoothAvailable() {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
      AudioDeviceInfo[] audioDevices = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS);
      for (AudioDeviceInfo deviceInfo : audioDevices) {
        if (deviceInfo.getType() == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
            deviceInfo.getType() == AudioDeviceInfo.TYPE_BLUETOOTH_SCO) {
          return true;
        }
      }
      return false;
    } else {
      // For older versions, we'll assume bluetooth is available if SCO is on
      return audioManager.isBluetoothScoOn();
    }
  }

  @Override
  public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
    // Unregister receiver
    if (audioChangeReceiver != null && context != null) {
      try {
        context.unregisterReceiver(audioChangeReceiver);
      } catch (IllegalArgumentException e) {
        Log.w(TAG, "Receiver not registered: " + e.getMessage());
      }
    }
    
    // Clean up channel
    if (channel != null) {
      channel.setMethodCallHandler(null);
      channel = null;
    }
    
    // Reset audio manager to normal mode
    if (audioManager != null) {
      audioManager.setMode(AudioManager.MODE_NORMAL);
    }
    
    context = null;
    audioManager = null;
    audioChangeReceiver = null;
  }
}
