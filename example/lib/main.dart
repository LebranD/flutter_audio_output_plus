import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_audio_output_plus/flutter_audio_output_plus.dart';
import 'dart:async';
import 'package:just_audio/just_audio.dart';
import 'package:record/record.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter Audio Output Example',
      theme: ThemeData(
        primarySwatch: Colors.blue,
        useMaterial3: true,
      ),
      home: const AudioOutputExample(),
    );
  }
}

class AudioOutputExample extends StatefulWidget {
  const AudioOutputExample({super.key});

  @override
  State<AudioOutputExample> createState() => _AudioOutputExampleState();
}

class _AudioOutputExampleState extends State<AudioOutputExample> {
  late AudioPlayer _audioPlayer;
  AudioInput? _currentOutput;
  List<AudioInput> _availableDevices = [];
  bool _isPlaying = false;
  bool _isLoading = false;
  String? _errorMessage;
  String? _platformVersion;

  AudioRecorder _audioRecorder = AudioRecorder();
  StreamSubscription<Uint8List>? _audioStreamSubscription;
  StreamSubscription<RecordState>? _audioRecorderSubscription;

  @override
  void initState() {
    super.initState();
    _initializeAudioPlayer();
    _initializeAudioOutput();

    _startRecording();
  }

  Future<void> _startRecording() async {
    final isPermissionGranted = await _audioRecorder.hasPermission();
    if (!isPermissionGranted) {
      return;
    }

    const recordConfig = RecordConfig(
      encoder: AudioEncoder.pcm16bits, // PCM格式支持流式录音
      sampleRate: 16000, // 采样率
      numChannels: 1, // 单声道
      audioInterruption: AudioInterruptionMode.none, // 避免被其他音频中断
      echoCancel: true, // 回声消除
      androidConfig: AndroidRecordConfig(
        audioSource: AndroidAudioSource.voiceCommunication, // 安卓回声消除需设置
      ),
    );
    _audioRecorder = AudioRecorder();
    final stream = await _audioRecorder.startStream(recordConfig);
    _audioStreamSubscription = stream.listen((chunk) async {
      print('chunk: ${chunk.length}');
    });

    _audioRecorderSubscription = _audioRecorder.onStateChanged().listen((state) {
      print('state: $state');
    });
  }

  @override
  void dispose() {
    _audioPlayer.dispose();
    FlutterAudioOutput.removeListener();
    _audioStreamSubscription?.cancel();
    _audioRecorderSubscription?.cancel();
    _audioRecorder.dispose();
    super.dispose();
  }

  Future<void> _initializeAudioPlayer() async {
    _audioPlayer = AudioPlayer();

    // Listen to player state changes
    _audioPlayer.playerStateStream.listen((state) {
      if (mounted) {
        setState(() {
          _isPlaying = state.playing;
        });
      }
    });

    try {
      await _audioPlayer.setAudioSource(AudioSource.uri(
        Uri.parse('asset:///assets/Sunflower.mp3'),
      ));
    } catch (e) {
      _showError('Failed to load audio: $e');
    }
  }

  Future<void> _initializeAudioOutput() async {
    try {
      // Get platform version
      _platformVersion = await FlutterAudioOutput.getPlatformVersion();

      // Set up listener for audio device changes
      FlutterAudioOutput.setListener(() async {
        await _refreshAudioDevices();
        _showSnackBar('Audio device changed');
      });

      // Initial load of audio devices
      await _refreshAudioDevices();
    } catch (e) {
      _showError('Failed to initialize audio output: $e');
    }
  }

  Future<void> _refreshAudioDevices() async {
    if (!mounted) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final current = await FlutterAudioOutput.getCurrentOutput();
      final available = await FlutterAudioOutput.getAvailableInputs();

      if (mounted) {
        setState(() {
          _currentOutput = current;
          _availableDevices = available;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _switchToDevice(AudioPort port) async {
    try {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });

      bool success = false;
      String deviceName = '';

      switch (port) {
        case AudioPort.receiver:
          success = await FlutterAudioOutput.changeToReceiver();
          deviceName = 'Receiver';
          break;
        case AudioPort.speaker:
          success = await _forceSwitchToSpeaker();
          deviceName = 'Speaker';
          break;
        case AudioPort.headphones:
          success = await FlutterAudioOutput.changeToHeadphones();
          deviceName = 'Headphones';
          break;
        case AudioPort.bluetooth:
          success = await FlutterAudioOutput.changeToBluetooth();
          deviceName = 'Bluetooth';
          break;
        default:
          _showError('Unsupported audio port: $port');
          return;
      }

      if (success) {
        _showSnackBar('Successfully switched to $deviceName');
        await _refreshAudioDevices();
      } else {
        _showError('Failed to switch to $deviceName');
      }
    } catch (e) {
      _showError('Error switching to ${port.name}: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  /// 强制切换到扬声器，即使蓝牙已连接
  Future<bool> _forceSwitchToSpeaker() async {
    try {
      // 检查当前是否为蓝牙输出
      // final currentOutput = await FlutterAudioOutput.getCurrentOutput();

      // if (currentOutput.port == AudioPort.bluetooth) {
      //   // 如果当前是蓝牙，先强制断开蓝牙连接
      //   _showSnackBar('Disconnecting Bluetooth to enable Speaker...');
      //   await FlutterAudioOutput.forceDisconnectBluetooth();

      //   // 等待一小段时间让断开生效
      //   await Future<void>.delayed(const Duration(milliseconds: 300));
      // }

      // 然后切换到扬声器
      final success = await FlutterAudioOutput.changeToSpeaker();

      if (success) {
        _showSnackBar('Successfully forced switch to Speaker');
      }

      return success;
    } catch (e) {
      _showError('Error in force switch to speaker: $e');
      return false;
    }
  }

  /// 设置混合音频路由：扬声器播放 + 麦克风录音
  Future<void> _setSpeakerOutputWithMicInput() async {
    try {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });

      _showSnackBar('🔧 正在设置混合音频模式...');

      // 先显示当前状态
      final currentOutput = await FlutterAudioOutput.getCurrentOutput();
      _showSnackBar('当前输出: ${currentOutput.name} (${currentOutput.port.name})');

      // 尝试设置混合模式
      final success = await FlutterAudioOutput.setSpeakerOutputWithMicInput();

      if (success) {
        _showSnackBar('✅ 混合模式已启用：扬声器播放 + 麦克风录音');

        // 等待一下再检查状态
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await _refreshAudioDevices();

        // 再次确认状态
        final newOutput = await FlutterAudioOutput.getCurrentOutput();
        _showSnackBar('新输出状态: ${newOutput.name} (${newOutput.port.name})');
      } else {
        _showError('❌ 混合模式设置失败 - 请检查日志获取详细信息');

        // 显示调试信息
        await _showDetailedAudioStatus();
      }
    } catch (e) {
      _showError('设置混合模式时出错: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  /// 显示详细的音频状态信息用于调试
  Future<void> _showDetailedAudioStatus() async {
    try {
      final currentOutput = await FlutterAudioOutput.getCurrentOutput();
      final availableDevices = await FlutterAudioOutput.getAvailableInputs();

      String debugInfo = '🔍 调试信息:\n';
      debugInfo += '当前输出: ${currentOutput.name} (${currentOutput.port.name})\n';
      debugInfo += '可用设备数量: ${availableDevices.length}\n';

      for (final device in availableDevices) {
        debugInfo += '- ${device.name} (${device.port.name})\n';
      }

      _showSnackBar(debugInfo);
      print('=== 详细音频状态 ===');
      print(debugInfo);
      print('=====================');
    } catch (e) {
      print('获取详细状态失败: $e');
    }
  }

  void _showError(String message) {
    if (mounted) {
      setState(() {
        _errorMessage = message;
      });
      _showSnackBar(message, isError: true);
    }
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? Colors.red : Colors.green,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  IconData _getIconForPort(AudioPort port) {
    switch (port) {
      case AudioPort.receiver:
        return Icons.phone;
      case AudioPort.speaker:
        return Icons.volume_up;
      case AudioPort.headphones:
        return Icons.headphones;
      case AudioPort.bluetooth:
        return Icons.bluetooth;
      default:
        return Icons.device_unknown;
    }
  }

  Color _getColorForPort(AudioPort port) {
    switch (port) {
      case AudioPort.receiver:
        return Colors.blue;
      case AudioPort.speaker:
        return Colors.orange;
      case AudioPort.headphones:
        return Colors.purple;
      case AudioPort.bluetooth:
        return Colors.indigo;
      default:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Flutter Audio Output'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _refreshAudioDevices,
            tooltip: 'Refresh Devices',
          ),
        ],
      ),
      body: Column(
        children: [
          // Platform version info
          if (_platformVersion != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              color: Colors.grey[100],
              child: Text(
                'Platform: $_platformVersion',
                style: Theme.of(context).textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            ),

          // Error message display
          if (_errorMessage != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              color: Colors.red[100],
              child: Row(
                children: [
                  const Icon(Icons.error, color: Colors.red),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                ],
              ),
            ),

          // Audio controls
          Container(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text(
                  'Audio Controls',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _isPlaying ? null : () => _audioPlayer.play(),
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Play'),
                    ),
                    ElevatedButton.icon(
                      onPressed: _isPlaying ? () => _audioPlayer.pause() : null,
                      icon: const Icon(Icons.pause),
                      label: const Text('Pause'),
                    ),
                    ElevatedButton.icon(
                      onPressed: () => _audioPlayer.stop(),
                      icon: const Icon(Icons.stop),
                      label: const Text('Stop'),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const Divider(),

          // Current output display
          if (_currentOutput != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Current Output Device',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            _getIconForPort(_currentOutput!.port),
                            color: _getColorForPort(_currentOutput!.port),
                            size: 32,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _currentOutput!.name,
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                Text(
                                  _currentOutput!.port.name.toUpperCase(),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // Available devices list
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Available Audio Devices',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  if (_isLoading)
                    const Center(
                      child: CircularProgressIndicator(),
                    )
                  else if (_availableDevices.isEmpty)
                    const Center(
                      child: Text('No audio devices available'),
                    )
                  else
                    Expanded(
                      child: ListView.builder(
                        itemCount: _availableDevices.length,
                        itemBuilder: (context, index) {
                          final device = _availableDevices[index];
                          final isCurrentDevice =
                              _currentOutput != null && device.name == _currentOutput!.name && device.port == _currentOutput!.port;

                          return Card(
                            color: isCurrentDevice ? _getColorForPort(device.port).withOpacity(0.1) : null,
                            child: ListTile(
                              leading: Icon(
                                _getIconForPort(device.port),
                                color: _getColorForPort(device.port),
                                size: 32,
                              ),
                              title: Text(device.name),
                              subtitle: Text(
                                device.port.name.toUpperCase(),
                                style: TextStyle(
                                  color: _getColorForPort(device.port),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              trailing: isCurrentDevice
                                  ? const Icon(
                                      Icons.check_circle,
                                      color: Colors.green,
                                    )
                                  : const Icon(Icons.arrow_forward_ios),
                              onTap: isCurrentDevice ? null : () => _switchToDevice(device.port),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),

          // Quick action buttons
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text(
                  'Quick Actions',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 16),
                Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _isLoading ? null : () => _switchToDevice(AudioPort.receiver),
                            icon: const Icon(Icons.phone),
                            label: const Text('Receiver'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.blue.withOpacity(0.1),
                              foregroundColor: Colors.blue,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _isLoading ? null : () => _switchToDevice(AudioPort.speaker),
                            icon: const Icon(Icons.volume_up),
                            label: const Text('Speaker'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.orange.withOpacity(0.1),
                              foregroundColor: Colors.orange,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // SizedBox(
                    //   width: double.infinity,
                    //   child: ElevatedButton.icon(
                    //     onPressed: _isLoading ? null : _forceSwitchToSpeaker,
                    //     icon: const Icon(Icons.volume_up, color: Colors.white),
                    //     label: const Text('Force Speaker', style: TextStyle(color: Colors.white)),
                    //     style: ElevatedButton.styleFrom(
                    //       backgroundColor: Colors.red,
                    //       foregroundColor: Colors.white,
                    //     ),
                    //   ),
                    // ),
                    // const SizedBox(height: 8),
                    // SizedBox(
                    //   width: double.infinity,
                    //   child: ElevatedButton.icon(
                    //     onPressed: _isLoading ? null : _setSpeakerOutputWithMicInput,
                    //     icon: const Icon(Icons.speaker_phone, color: Colors.white),
                    //     label: const Text('扬声器播放+麦克风录音', style: TextStyle(color: Colors.white)),
                    //     style: ElevatedButton.styleFrom(
                    //       backgroundColor: Colors.green,
                    //       foregroundColor: Colors.white,
                    //     ),
                    //   ),
                    // ),
                    // const SizedBox(height: 8),
                    // SizedBox(
                    //   width: double.infinity,
                    //   child: ElevatedButton.icon(
                    //     onPressed: _isLoading ? null : _showDetailedAudioStatus,
                    //     icon: const Icon(Icons.bug_report, color: Colors.white),
                    //     label: const Text('显示调试信息', style: TextStyle(color: Colors.white)),
                    //     style: ElevatedButton.styleFrom(
                    //       backgroundColor: Colors.purple,
                    //       foregroundColor: Colors.white,
                    //     ),
                    //   ),
                    // ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
