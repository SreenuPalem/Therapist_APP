import 'dart:async';

import 'package:flutter/material.dart';

import 'package:flutter_tts/flutter_tts.dart';

import 'package:speech_to_text/speech_to_text.dart' as stt;

import 'package:speech_to_text/speech_recognition_result.dart';

import '../services/ble_link.dart';

import 'free_mode_screen.dart';
import 'bluetooth_screen.dart';

import 'package:permission_handler/permission_handler.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';

class VoiceAssistantScreen extends StatefulWidget {

  const VoiceAssistantScreen({super.key});

  @override

  State<VoiceAssistantScreen> createState() => _VoiceAssistantScreenState();

}

class _VoiceAssistantScreenState extends State<VoiceAssistantScreen> {

  final stt.SpeechToText _speech = stt.SpeechToText();

  final FlutterTts _tts = FlutterTts();

  final BleLink _ble = BleLink.instance;

  bool _speechAvailable = false;

  bool _voiceControlEnabled = false;

  bool _isListening = false;

  bool _isProcessing = false;

  bool _isSpeaking = false;

  String _recognizedText = '';

  String _statusText = 'Voice control is OFF';

  Timer? _restartTimer;
  Timer? _finalizeTimer;
  String _pendingRecognizedText = '';
  bool _sessionCommandConsumed = false;
  bool _commandInFlight = false;

  bool _bluetoothRouteOpen = false;

  @override

  void initState() {

    super.initState();

    _initializeVoice();

  }

  @override

  void dispose() {

    _restartTimer?.cancel();
    _finalizeTimer?.cancel();

    _speech.stop();

    _tts.stop();

    super.dispose();

  }

  // ============================================================

  // INITIALIZE VOICE

  // ============================================================

  Future<void> _initializeVoice() async {

    try {

      await _tts.setLanguage('en-IN');
      await _tts.awaitSpeakCompletion(true);
      await _tts.setSpeechRate(0.48);

      await _tts.setVolume(1.0);

      await _tts.setPitch(1.0);

      _tts.setStartHandler(() {

        if (!mounted) return;

        setState(() {

          _isSpeaking = true;

        });

      });

      _tts.setCompletionHandler(() {

        if (!mounted) return;

        setState(() {

          _isSpeaking = false;

        });

        if (_voiceControlEnabled) {

          _scheduleListening();

        }

      });

      _tts.setCancelHandler(() {

        if (!mounted) return;

        setState(() {

          _isSpeaking = false;

        });

      });

      _tts.setErrorHandler((message) {

        if (!mounted) return;

        setState(() {

          _isSpeaking = false;

        });

        if (_voiceControlEnabled) {

          _scheduleListening();

        }

      });

      _speechAvailable = await _speech.initialize(

        onStatus: _onSpeechStatus,

        onError: _onSpeechError,

      );

      if (!mounted) return;

      setState(() {

        _statusText = _speechAvailable

            ? 'Voice control is OFF'

            : 'Speech recognition unavailable';

      });

    } catch (e) {

      debugPrint('Voice initialization error: $e');

      if (!mounted) return;

      setState(() {

        _speechAvailable = false;

        _statusText = 'Voice initialization failed';

      });

    }

  }

  // ============================================================

  // VOICE CONTROL ON / OFF

  // ============================================================

  Future<void> _toggleVoiceControl(bool enabled) async {

    if (enabled) {

      final microphoneStatus = await Permission.microphone.request();

      if (!microphoneStatus.isGranted) {

        if (microphoneStatus.isPermanentlyDenied) {

          _showMessage(

            'Microphone permission is permanently denied. '

            'Please enable it in app settings.',

          );

          await openAppSettings();

        } else {

          _showMessage(

            'Microphone permission is required for Voice Control.',

          );

        }

        return;

      }

      if (!_speechAvailable) {

        await _initializeVoice();

      }

      if (!_speechAvailable) {

        _showMessage('Speech recognition is not available');

        return;

      }

      setState(() {

        _voiceControlEnabled = true;

        _statusText = 'Starting voice control...';

      });

      await _speak('Voice control enabled');

      if (_voiceControlEnabled) {

        _startListening();

      }

    } else {

      _voiceControlEnabled = false;

      _restartTimer?.cancel();

      await _speech.stop();

      if (mounted) {

        setState(() {

          _isListening = false;

          _isProcessing = false;

          _statusText = 'Voice control is OFF';

        });

      }

      await _tts.stop();

      if (mounted) {

        setState(() {

          _isSpeaking = false;

        });

      }

    }

  }

  // ============================================================

  // START LISTENING

  // ============================================================

  Future<void> _startListening() async {
    if (!_voiceControlEnabled || !_speechAvailable) return;
    if (_isSpeaking || _isProcessing || _commandInFlight || _isListening) return;

    try {
      _restartTimer?.cancel();
      _finalizeTimer?.cancel();
      _pendingRecognizedText = '';
      _sessionCommandConsumed = false;

      if (mounted) {
        setState(() {
          _isListening = true;
          _statusText = 'Listening...';
          _recognizedText = '';
        });
      }

      await _speech.listen(
        onResult: _onSpeechResult,
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 3),
        partialResults: true,
        localeId: 'en_IN',
        cancelOnError: false,
        listenMode: stt.ListenMode.confirmation,
      );
    } catch (e) {
      debugPrint('Start listening error: $e');
      if (mounted) {
        setState(() {
          _isListening = false;
          _statusText = 'Restarting microphone...';
        });
      }
      if (_voiceControlEnabled) _scheduleListening();
    }
  }

  // Keep the latest partial result. Some Android speech engines report the
  // final words just before/after the notListening status callback.
  void _onSpeechResult(SpeechRecognitionResult result) {
    final text = result.recognizedWords.trim();
    if (text.isEmpty) return;

    _pendingRecognizedText = text;
    if (mounted) setState(() => _recognizedText = text);
    debugPrint('VOICE RESULT (final=${result.finalResult}): $text');

    if (result.finalResult) {
      _finalizeTimer?.cancel();
      unawaited(_consumeRecognizedCommand());
    }
  }

  Future<void> _consumeRecognizedCommand() async {
    if (!_voiceControlEnabled || _sessionCommandConsumed || _commandInFlight) return;
    final command = _pendingRecognizedText.trim();
    if (command.isEmpty) return;

    _sessionCommandConsumed = true;
    _commandInFlight = true;
    _pendingRecognizedText = '';
    _finalizeTimer?.cancel();

    try {
      await _speech.stop();
    } catch (_) {}
    if (mounted) setState(() => _isListening = false);

    try {
      await _processCommand(command);
    } finally {
      _commandInFlight = false;
      if (_voiceControlEnabled) _scheduleListening();
    }
  }

  // Speech recognition ends naturally after silence or a platform timeout.
  // If a finalResult was omitted by the platform, consume the last partial
  // transcript once rather than silently discarding a correctly spoken command.
  void _onSpeechStatus(String status) {
    debugPrint('Speech status: $status');
    if (!mounted) return;

    if (status == 'notListening' || status == 'done') {
      setState(() => _isListening = false);
      if (_voiceControlEnabled && !_isProcessing && !_isSpeaking &&
          !_commandInFlight && !_sessionCommandConsumed) {
        if (_pendingRecognizedText.trim().isNotEmpty) {
          _finalizeTimer?.cancel();
          _finalizeTimer = Timer(const Duration(milliseconds: 350), () {
            unawaited(_consumeRecognizedCommand());
          });
        } else {
          _scheduleListening();
        }
      }
    }
  }

  void _onSpeechError(dynamic error) {
    debugPrint('Speech error: $error');
    if (!mounted) return;
    setState(() {
      _isListening = false;
      if (_voiceControlEnabled) _statusText = 'Recovering microphone...';
    });
    if (_voiceControlEnabled && !_isProcessing && !_isSpeaking && !_commandInFlight) {
      _scheduleListening();
    }
  }

  void _scheduleListening() {
    _restartTimer?.cancel();
    if (!_voiceControlEnabled) return;

    _restartTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      if (_voiceControlEnabled && !_isListening && !_isProcessing &&
          !_isSpeaking && !_commandInFlight) {
        unawaited(_startListening());
      }
    });
  }

  // ============================================================

  // COMMAND PROCESSOR

  // ============================================================

  Future<void> _processCommand(String command) async {

    if (!_voiceControlEnabled) return;

    final normalized = command

        .toLowerCase()

        .trim()
        .replaceAll(RegExp(r'[?.!,]'), '')
        .replaceAll(RegExp(r'\s+'), ' ');

    debugPrint('COMMAND: $normalized');

    if (mounted) {

      setState(() {

        _isProcessing = true;

        _statusText = 'Processing command...';

      });

    }

    try {

      // --------------------------------------------------------

      // DEVICE STATUS

      // --------------------------------------------------------

      if (_matches(normalized, [

        'device status',

        'status',

        'check device',

        'check connection',

        'connection status',

        'is device connected',
        'is bluetooth connected',
        'are we connected',
        'check device status',

      ])) {

        await _handleDeviceStatus();

      }

      // --------------------------------------------------------

      // HOME DEVICE

      // --------------------------------------------------------

      else if (_matches(normalized, [

        'home device',

        'home the device',

        'start homing',

        'home',

        'calibrate device',

        'calibrate',
        'start device home',
        'home rehabilitation device',

      ])) {

        await _handleHome();

      }

      // --------------------------------------------------------

      // CONNECT DEVICE

      // --------------------------------------------------------

      else if (_matches(normalized, [

        'connect device',

        'connect',

        'connect bluetooth',

        'connect to device',
        'open bluetooth',
        'open bluetooth screen',
        'show bluetooth devices',
        'scan devices',
        'find device',
        'search devices',
        'connect my device',

      ])) {

        await _handleConnect();

      }

      // --------------------------------------------------------

      // FREE MODE

      // --------------------------------------------------------

      else if (_matches(normalized, [

        'open free mode',

        'start free mode',

        'free mode',
        'go to free mode',
        'open the free mode',
        'launch free mode',

      ])) {

        await _handleFreeMode();

      }

      // --------------------------------------------------------

      // STOP VOICE

      // --------------------------------------------------------

      else if (_matches(normalized, [
        'stop voice',
        'voice off',
        'turn off voice',
        'turn voice off',
        'disable voice control',
        'stop listening',
        'stop voice control',
      ])) {
        // Disable first so TTS completion/error callbacks cannot restart listening.
        _voiceControlEnabled = false;
        _restartTimer?.cancel();
        await _speech.stop();
        if (mounted) {
          setState(() {
            _isListening = false;
            _statusText = 'Voice control is OFF';
          });
        }
        await _speak('Voice control disabled');
        await _speech.stop();
      }

      // --------------------------------------------------------

      // HELP

      // --------------------------------------------------------

      else if (_matches(normalized, [

        'help',

        'what can you do',

        'commands',
        'list commands',
        'voice help',

      ])) {

        await _handleHelp();

      }

      // --------------------------------------------------------

      // UNKNOWN COMMAND

      // --------------------------------------------------------

      else {

        await _speak(

          'I did not understand that command. '

          'Please say help for available commands.',

        );

      }

    } catch (e) {

      debugPrint('Command processing error: $e');

      await _speak(

        'There was an error executing the command.',

      );

    }

    if (!mounted) return;

    setState(() {

      _isProcessing = false;

      if (_voiceControlEnabled) {

        _statusText = 'Waiting for command...';

      }

    });

    if (_voiceControlEnabled && !_isSpeaking) {

      _scheduleListening();

    }

  }

  // ============================================================

  // MATCH COMMAND

  // ============================================================

  bool _matches(String command, List<String> phrases) {

    for (final phrase in phrases) {

      if (command == phrase) {

        return true;

      }

      if (command.contains(phrase)) {

        return true;

      }

    }

    return false;

  }

  // ============================================================

  // DEVICE STATUS

  // ============================================================

  Future<void> _handleDeviceStatus() async {

    final connected = _ble.isConnected;

    if (connected) {

      final name = _ble.deviceName;

      await _speak(

        name.isNotEmpty

            ? '$name is connected.'

            : 'The rehabilitation device is connected.',

      );

    } else {

      await _speak(

        'The rehabilitation device is not connected.',

      );

    }

  }

  // ============================================================

  // HOME DEVICE

  // ============================================================

  Future<void> _handleHome() async {

    if (!_ble.isConnected) {

      await _speak(

        'The rehabilitation device is not connected.',

      );

      return;

    }

    await _speak('Starting device homing.');

    try {

      await _ble.home();

      await _speak(

        'Device homing completed successfully.',

      );

    } catch (e) {

      debugPrint('HOME error: $e');

      await _speak(

        'I could not start device homing.',

      );

    }

  }

  // ============================================================

  // CONNECT DEVICE

  // ============================================================

  Future<void> _handleConnect() async {
    await _speak(
      'Opening Bluetooth devices. Select your BloomRehab device to connect.',
    );

    if (!mounted) return;

    // Push BluetoothScreen above this route instead of popping the voice
    // assistant. The assistant remains alive underneath and can listen again
    // after the Bluetooth page opens.
    if (_bluetoothRouteOpen) return;
    _bluetoothRouteOpen = true;
    unawaited(
      Navigator.of(context, rootNavigator: true)
          .push<void>(
        MaterialPageRoute<void>(
          builder: (_) => const BluetoothScreen(),
        ),
      )
          .whenComplete(() {
        _bluetoothRouteOpen = false;
      }),
    );
  }

  // ============================================================

  // FREE MODE

  // ============================================================

  Future<void> _handleFreeMode() async {

    if (!_ble.isConnected) {

      await _speak(

        'The rehabilitation device is not connected.',

      );

      return;

    }

    await _speak(

      'Opening free mode.',

    );

    if (!mounted) return;

    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(builder: (_) => const FreeModeScreen(patientName: ''),),
    );

  }

  // ============================================================

  // HELP

  // ============================================================

  Future<void> _handleHelp() async {

    await _speak(

      'You can say device status, home device, connect device, '
      'open Bluetooth, open free mode, stop voice, or help.',

    );

  }

  // ============================================================

  // TEXT TO SPEECH

  // ============================================================

  Future<void> _speak(String text) async {

    try {

      _restartTimer?.cancel();

      await _speech.stop();

      if (mounted) {

        setState(() {

          _isListening = false;

          _isSpeaking = true;

          _statusText = 'Speaking...';

        });

      }

      await _tts.speak(text);

      // Completion handler will restart listening.

    } catch (e) {

      debugPrint('TTS error: $e');

      if (mounted) {

        setState(() {

          _isSpeaking = false;

        });

      }

    }

  }

  // ============================================================

  // MESSAGE

  // ============================================================

  void _showMessage(String message) {

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(

      SnackBar(

        content: Text(message),

        behavior: SnackBarBehavior.floating,

      ),

    );

  }

  // ============================================================

  // UI

  // ============================================================

  @override

  Widget build(BuildContext context) {

    final connected = _ble.isConnected;

    return WillPopScope(
      onWillPop: () async {
        if (_voiceControlEnabled) {
          _showMessage('Voice control is ON. Say "stop voice" to turn it off before leaving this page.');
          return false;
        }
        return true;
      },
      child: Scaffold(

      backgroundColor: AppColors.background,

      appBar: AppBar(flexibleSpace: const AppBarGradient(), 

        title: const Text(

          'Voice Assistant',

          style: TextStyle(

            fontWeight: FontWeight.bold,

          ),

        ),

        centerTitle: true,

        

        

        elevation: 0,

      ),

      body: SafeArea(

        child: Padding(

          padding: const EdgeInsets.all(24),

          child: Column(

            children: [

              // ------------------------------------------------

              // CONNECTION STATUS

              // ------------------------------------------------

              Container(

                width: double.infinity,

                padding: const EdgeInsets.all(16),

                decoration: BoxDecoration(

                  color: Colors.white,

                  borderRadius: BorderRadius.circular(16),

                  boxShadow: [

                    BoxShadow(

                      blurRadius: 10,

                      color: Colors.black.withOpacity(0.05),

                    ),

                  ],

                ),

                child: Row(

                  children: [

                    Container(

                      width: 12,

                      height: 12,

                      decoration: BoxDecoration(

                        shape: BoxShape.circle,

                        color: connected

                            ? Colors.green

                            : Colors.red,

                      ),

                    ),

                    const SizedBox(width: 12),

                    Expanded(

                      child: Column(

                        crossAxisAlignment:

                            CrossAxisAlignment.start,

                        children: [

                          const Text(

                            'BloomRehab Device',

                            style: TextStyle(

                              fontWeight: FontWeight.bold,

                              fontSize: 16,

                            ),

                          ),

                          const SizedBox(height: 4),

                          Text(

                            connected

                                ? (_ble.deviceName.isNotEmpty

                                    ? _ble.deviceName

                                    : 'Connected')

                                : 'Not connected',

                            style: TextStyle(

                              color: Colors.grey.shade600,

                            ),

                          ),

                        ],

                      ),

                    ),

                  ],

                ),

              ),

              const SizedBox(height: 35),

              // ------------------------------------------------

              // MICROPHONE

              // ------------------------------------------------

              AnimatedContainer(

                duration: const Duration(milliseconds: 300),

                width: _isListening ? 190 : 170,

                height: _isListening ? 190 : 170,

                decoration: BoxDecoration(

                  shape: BoxShape.circle,

                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: _voiceControlEnabled
                        ? (_isListening
                            ? const [Color(0xFFFF7A7A), AppColors.danger]
                            : const [AppColors.sky, AppColors.primary])
                        : const [Color(0xFFCBD5E1), Color(0xFF94A3B8)],
                  ),
                  border: Border.all(color: Colors.white, width: 6),

                  boxShadow: [

                    if (_voiceControlEnabled)

                      BoxShadow(

                        color: (_isListening

                                ? AppColors.danger

                                : AppColors.primary)

                            .withOpacity(0.28),

                        blurRadius: 30,

                        spreadRadius: 10,

                      ),

                  ],

                ),

                child: Icon(

                  _isSpeaking

                      ? Icons.volume_up

                      : _isListening

                          ? Icons.mic

                          : Icons.mic_none,

                  color: Colors.white,

                  size: 70,

                ),

              ),

              const SizedBox(height: 25),

              // ------------------------------------------------

              // STATUS

              // ------------------------------------------------

              Text(

                _statusText,

                textAlign: TextAlign.center,

                style: const TextStyle(

                  fontSize: 18,

                  fontWeight: FontWeight.w600,

                ),

              ),

              const SizedBox(height: 12),

              // ------------------------------------------------

              // RECOGNIZED TEXT

              // ------------------------------------------------

              Container(

                width: double.infinity,

                constraints: const BoxConstraints(

                  minHeight: 80,

                ),

                padding: const EdgeInsets.all(16),

                decoration: BoxDecoration(

                  color: Colors.white,

                  borderRadius: BorderRadius.circular(14),

                  border: Border.all(

                    color: Colors.grey.shade200,

                  ),

                ),

                child: Text(

                  _recognizedText.isEmpty

                      ? 'Your command will appear here...'

                      : '"$_recognizedText"',

                  textAlign: TextAlign.center,

                  style: TextStyle(

                    fontSize: 16,

                    color: _recognizedText.isEmpty

                        ? Colors.grey

                        : Colors.black87,

                    fontStyle: _recognizedText.isEmpty

                        ? FontStyle.italic

                        : FontStyle.normal,

                  ),

                ),

              ),

              const SizedBox(height: 25),

              // ------------------------------------------------

              // VOICE CONTROL SWITCH

              // ------------------------------------------------

              Container(

                padding: const EdgeInsets.symmetric(

                  horizontal: 18,

                  vertical: 10,

                ),

                decoration: BoxDecoration(

                  color: Colors.white,

                  borderRadius: BorderRadius.circular(16),

                ),

                child: Row(

                  children: [

                    Icon(

                      _voiceControlEnabled

                          ? Icons.mic

                          : Icons.mic_off,

                      color: _voiceControlEnabled

                          ? Colors.green

                          : Colors.grey,

                    ),

                    const SizedBox(width: 12),

                    const Expanded(

                      child: Column(

                        crossAxisAlignment:

                            CrossAxisAlignment.start,

                        children: [

                          Text(

                            'Voice Control',

                            style: TextStyle(

                              fontWeight: FontWeight.bold,

                              fontSize: 16,

                            ),

                          ),

                          Text(

                            'Listen automatically for commands',

                            style: TextStyle(

                              fontSize: 12,

                              color: Colors.grey,

                            ),

                          ),

                        ],

                      ),

                    ),

                    Switch(

                      value: _voiceControlEnabled,

                      onChanged: _toggleVoiceControl,

                    ),

                  ],

                ),

              ),

              const Spacer(),

              // ------------------------------------------------

              // COMMAND HELP

              // ------------------------------------------------

              Text(

                'Try saying:',

                style: TextStyle(

                  color: Colors.grey.shade700,

                  fontWeight: FontWeight.w600,

                ),

              ),

              const SizedBox(height: 8),

              Text(

                '"Device status"  •  "Home device"  •  '

                '"Open free mode"  •  "Help"',

                textAlign: TextAlign.center,

                style: TextStyle(

                  color: Colors.grey.shade600,

                  fontSize: 13,

                ),

              ),

              const SizedBox(height: 15),

            ],

          ),

        ),

      ),
      ),
    );

  }

}
