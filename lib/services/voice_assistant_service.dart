import 'dart:async';



import 'package:flutter/foundation.dart';

import 'package:flutter/material.dart';

import 'package:flutter_tts/flutter_tts.dart';

import 'package:permission_handler/permission_handler.dart';

import 'package:speech_to_text/speech_recognition_result.dart';

import 'package:speech_to_text/speech_to_text.dart' as stt;



import '../navigation/app_navigator.dart';

import '../screens/bluetooth_screen.dart';

import '../screens/free_mode_screen.dart';

import 'ble_link.dart';



/// App-scoped voice controller. It is deliberately independent of any page,

/// so pushing/popping Flutter routes does not dispose speech recognition.

class VoiceAssistantService {

  VoiceAssistantService._();

  static final VoiceAssistantService instance = VoiceAssistantService._();



  final stt.SpeechToText _speech = stt.SpeechToText();

  final FlutterTts _tts = FlutterTts();



  final ValueNotifier<bool> enabled = ValueNotifier<bool>(false);

  final ValueNotifier<bool> listening = ValueNotifier<bool>(false);

  final ValueNotifier<bool> speaking = ValueNotifier<bool>(false);

  final ValueNotifier<String> status = ValueNotifier<String>('Voice control is OFF');

  final ValueNotifier<String> recognizedText = ValueNotifier<String>('');



  bool _initialized = false;

  bool _available = false;

  bool _processing = false;

  bool _consumedThisSession = false;

  bool _bluetoothPageOpening = false;

  bool _freeModeOpening = false;

  // Remains true for the lifetime of the route, not just while push() starts.

  bool _freeModeRouteActive = false;

  bool _bluetoothRouteActive = false;

  bool _recoveringRecognizer = false;
  bool _starting = false;

  String _pendingText = '';

  Timer? _restartTimer;

  Timer? _partialFinalizeTimer;
  Timer? _watchdog;

  void _startWatchdog() {
    _watchdog?.cancel();
    _watchdog = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!enabled.value || _processing || speaking.value ||
          _recoveringRecognizer || _starting) return;
      if (_speech.isListening) return;

      // Clear stale UI state and retry if Android has stopped listening.
      listening.value = false;
      _scheduleListening();
    });
  }



  Future<void> initialize() async {

    if (_initialized) return;

    try {

      await _tts.setLanguage('en-IN');

      await _tts.setSpeechRate(0.48);

      await _tts.setVolume(1.0);

      await _tts.setPitch(1.0);

      await _tts.awaitSpeakCompletion(true);

      _tts.setStartHandler(() {

        speaking.value = true;

        listening.value = false;

        status.value = 'Speaking...';

      });

      _tts.setCompletionHandler(() {

        speaking.value = false;

        if (enabled.value) _scheduleListening();

      });

      _tts.setCancelHandler(() {

        speaking.value = false;

      });

      _tts.setErrorHandler((_) {

        speaking.value = false;

        if (enabled.value) _scheduleListening();

      });



      _available = await _speech.initialize(

        onStatus: _onSpeechStatus,

        onError: _onSpeechError,

      );

      // Only cache successful initialization. If Android's speech engine is

      // not ready yet, allow setEnabled() to retry after microphone permission.

      _initialized = _available;

      status.value = _available ? 'Voice control is OFF' : 'Speech recognition unavailable';

    } catch (e) {

      debugPrint('Voice init error: $e');

      status.value = 'Voice initialization failed';

    }

  }



  Future<void> setEnabled(bool value) async {

    if (value == enabled.value) return;

    if (!value) {

      enabled.value = false;
      _watchdog?.cancel();
      _watchdog = null;

      _restartTimer?.cancel();

      _partialFinalizeTimer?.cancel();

      try { await _speech.stop(); } catch (_) {}

      try { await _tts.stop(); } catch (_) {}

      listening.value = false;

      speaking.value = false;

      _processing = false;

      status.value = 'Voice control is OFF';

      return;

    }



    final permission = await Permission.microphone.request();

    if (!permission.isGranted) {

      status.value = permission.isPermanentlyDenied

          ? 'Microphone permission denied. Enable it in app settings.'

          : 'Microphone permission is required';

      if (permission.isPermanentlyDenied) await openAppSettings();

      return;

    }



    await initialize();

    if (!_available) {

      status.value = 'Speech recognition is unavailable';

      return;

    }

    enabled.value = true;
    _startWatchdog();

    await _speak('Voice control enabled');

    if (enabled.value) _scheduleListening();

  }



  Future<void> toggle() => setEnabled(!enabled.value);



  Future<void> _startListening() async {
    if (!enabled.value ||
        !_available ||
        _processing ||
        speaking.value ||
        _starting ||
        _speech.isListening ||
        _recoveringRecognizer) {
      return;
    }

    _starting = true;
    try {
      _restartTimer?.cancel();
      _partialFinalizeTimer?.cancel();
      _pendingText = '';
      _consumedThisSession = false;

      listening.value = true;
      status.value = 'Listening...';

      await _speech.listen(
        onResult: _onResult,
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 3),
        partialResults: true,
        localeId: 'en_IN',
        cancelOnError: false,
        listenMode: stt.ListenMode.dictation,
      );
    } catch (e) {
      debugPrint('Voice listen start error: $e');
      listening.value = false;
      status.value = 'Restarting microphone...';
    } finally {
      _starting = false;
      if (enabled.value &&
          !_processing &&
          !speaking.value &&
          !_speech.isListening) {
        _scheduleListening();
      }
    }
  }

  void _onResult(SpeechRecognitionResult result) {

    final text = result.recognizedWords.trim();

    if (text.isEmpty) return;

    _pendingText = text;

    recognizedText.value = text;

    debugPrint('VOICE RESULT (final=${result.finalResult}): $text');

    if (result.finalResult) {

      _partialFinalizeTimer?.cancel();

      unawaited(_consumeCommand());

    }

  }



  void _onSpeechStatus(String value) {
    debugPrint('Voice status: $value');

    if (value == 'listening') {
      listening.value = true;
      status.value = 'Listening...';
      return;
    }

    if (value != 'done' && value != 'notListening') return;

    listening.value = false;
    if (!enabled.value ||
        _processing ||
        speaking.value ||
        _consumedThisSession ||
        _recoveringRecognizer) {
      return;
    }

    if (_pendingText.trim().isNotEmpty) {
      _partialFinalizeTimer?.cancel();
      _partialFinalizeTimer = Timer(const Duration(milliseconds: 400), () {
        unawaited(_consumeCommand());
      });
    } else {
      _scheduleListening();
    }
  }

  void _onSpeechError(dynamic error) {

    debugPrint('Voice recognition error: $error');

    listening.value = false;

    if (!enabled.value || _processing || speaking.value) return;



    // Android often marks error_speech_timeout as permanent for the current

    // recognition session. It does not mean the user disabled voice control.

    status.value = 'Recovering microphone...';

    if (!_recoveringRecognizer) {

      _recoveringRecognizer = true;

      _restartTimer?.cancel();

      _restartTimer = Timer(const Duration(milliseconds: 700), () async {

        try {

          if (!enabled.value) return;

          try { await _speech.cancel(); } catch (_) {}

          listening.value = false;

          // Start a fresh recognition session after the platform has released

          // the previous timed-out session.

          await Future<void>.delayed(const Duration(milliseconds: 500));

        } finally {

          _recoveringRecognizer = false;

          if (enabled.value && !_processing && !speaking.value) {

            _scheduleListening();

          }

        }

      });

    }

  }



  Future<void> _consumeCommand() async {

    if (!enabled.value || _processing || _consumedThisSession) return;

    final command = _pendingText.trim();

    if (command.isEmpty) return;

    _consumedThisSession = true;

    _processing = true;

    _pendingText = '';

    _partialFinalizeTimer?.cancel();

    try { await _speech.stop(); } catch (_) {}

    listening.value = false;

    status.value = 'Processing command...';

    try {

      await _processCommand(command);

    } catch (e) {

      debugPrint('Voice command error: $e');

      await _speak('There was an error executing that command.');

    } finally {

      _processing = false;

      if (enabled.value && !speaking.value) {

        status.value = 'Waiting for command...';

        _scheduleListening();

      }

    }

  }



  bool _matches(String text, List<String> phrases) =>

      phrases.any((phrase) => text == phrase || text.contains(phrase));



  Future<void> _processCommand(String raw) async {

    final command = raw.toLowerCase().trim()

        .replaceAll(RegExp(r'[?.!,]'), '')

        .replaceAll(RegExp(r'\s+'), ' ');

    debugPrint('VOICE COMMAND: $command');



    if (_matches(command, ['stop voice', 'voice off', 'turn off voice', 'turn voice off', 'disable voice control', 'stop listening', 'stop voice control'])) {

      // Disable first so speech/TTS callbacks cannot start another session.

      enabled.value = false;
      _watchdog?.cancel();
      _watchdog = null;

      _restartTimer?.cancel();

      try { await _speech.stop(); } catch (_) {}

      await _speak('Voice control disabled');

      try { await _speech.stop(); } catch (_) {}

      listening.value = false;

      status.value = 'Voice control is OFF';

    } else if (_matches(command, ['connect device', 'connect bluetooth', 'connect to device', 'open bluetooth', 'show bluetooth devices', 'scan devices', 'find device', 'search devices'])) {

      if (_bluetoothRouteActive || _bluetoothPageOpening) {

        await _speak('Bluetooth devices are already open.');

        return;

      }

      await _speak('Opening Bluetooth devices. Select your BloomRehab device to connect.');

      final navigator = appNavigatorKey.currentState;

      if (navigator != null) {

        _bluetoothPageOpening = true;

        _bluetoothRouteActive = true;

        unawaited(navigator.push<void>(MaterialPageRoute<void>(builder: (_) => const BluetoothScreen())).whenComplete(() {

          _bluetoothPageOpening = false;

          _bluetoothRouteActive = false;

        }));

      } else {

        _bluetoothPageOpening = false;

        _bluetoothRouteActive = false;

      }

    } else if (_matches(command, ['open free mode', 'start free mode', 'free mode', 'go to free mode', 'launch free mode'])) {

      if (_freeModeRouteActive || _freeModeOpening) {

        await _speak('Free Mode is already open. You can say device status or help.');

        return;

      }

      if (!BleLink.instance.isConnected) {

        await _speak('The rehabilitation device is not connected. Say connect device first.');

        return;

      }

      await _speak('Opening free mode.');

      final navigator = appNavigatorKey.currentState;

      if (navigator != null) {

        _freeModeOpening = true;

        _freeModeRouteActive = true;

        unawaited(navigator.push<void>(MaterialPageRoute<void>(builder: (_) => const FreeModeScreen(patientName: ''),)).whenComplete(() {

          _freeModeOpening = false;

          _freeModeRouteActive = false;

        }));

      } else {

        _freeModeOpening = false;

        _freeModeRouteActive = false;

      }

    } else if (_matches(command, ['device status', 'check device', 'check connection', 'connection status', 'is device connected', 'check device status', 'status'])) {

      if (BleLink.instance.isConnected) {

        final name = BleLink.instance.deviceName;

        await _speak(name.isEmpty ? 'The rehabilitation device is connected.' : '$name is connected.');

      } else {

        await _speak('The rehabilitation device is not connected.');

      }

    } else if (_matches(command, ['home device', 'home the device', 'start homing', 'home rehabilitation device', 'calibrate device', 'home'])) {

      if (!BleLink.instance.isConnected) {

        await _speak('The rehabilitation device is not connected.');

      } else {

        await _speak('Starting device homing.');

        try {

          await BleLink.instance.home();

          await _speak('Device homing completed successfully.');

        } catch (e) {

          debugPrint('Home device failed: $e');

          await _speak('I could not complete device homing.');

        }

      }

    } else if (_matches(command, ['help', 'what can you do', 'commands', 'list commands', 'voice help'])) {

      await _speak('You can say connect device, open free mode, device status, home device, help, or stop voice.');

    } else {

      await _speak('I did not understand that command. Say help to hear the available commands.');

    }

  }



  Future<void> _speak(String text) async {

    _restartTimer?.cancel();

    try { await _speech.stop(); } catch (_) {}

    listening.value = false;

    speaking.value = true;

    status.value = 'Speaking...';

    try {

      await _tts.speak(text);

    } catch (e) {

      debugPrint('TTS error: $e');

      speaking.value = false;

      if (enabled.value) _scheduleListening();

    }

  }



  void _scheduleListening() {
    _restartTimer?.cancel();
    if (!enabled.value) return;

    _restartTimer = Timer(const Duration(milliseconds: 900), () {
      if (!enabled.value) return;

      if (_processing ||
          speaking.value ||
          _starting ||
          _speech.isListening ||
          _recoveringRecognizer) {
        return;
      }

      // Never trust a stale notifier over the native recognizer state.
      listening.value = false;
      unawaited(_startListening());
    });
  }

  Future<void> disposeService() async {
    enabled.value = false;
    _watchdog?.cancel();
    _watchdog = null;
    _restartTimer?.cancel();

    _partialFinalizeTimer?.cancel();

    try { await _speech.stop(); } catch (_) {}

    try { await _tts.stop(); } catch (_) {}

  }

}
