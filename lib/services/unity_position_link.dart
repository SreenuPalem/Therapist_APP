import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'ble_link.dart';

enum UnityStatus {
  disconnected,
  connecting,
  connected,
  failed,
}

class UnityPositionLink {
  UnityPositionLink._();

  static final UnityPositionLink instance = UnityPositionLink._();

  // Default Unity computer settings.
  // These can be changed from Free Mode using setUnityDevice().
  String unityIp = '192.168.0.14';
  int unityPort = 5005;

  RawDatagramSocket? _socket;
  StreamSubscription<List<double>>? _positionSub;

  final StreamController<UnityStatus> _statusController =
      StreamController<UnityStatus>.broadcast();

  Stream<UnityStatus> get status => _statusController.stream;

  bool _running = false;

  Future<void> start() async {
    if (_running) {
      print('Unity UDP sender is already running');
      return;
    }

    _statusController.add(UnityStatus.connecting);

    try {
      _socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
      );

      _running = true;

      // UDP does not establish a connection like TCP. This packet is only
      // a small test/handshake message for the Unity receiver.
      _sendConnectionTest();

      _positionSub = BleLink.instance.freePositions.listen(
        _sendPosition,
      );

      _statusController.add(UnityStatus.connected);
    } catch (e) {
      print('Unity UDP start failed: $e');
      _running = false;
      _socket?.close();
      _socket = null;
      _statusController.add(UnityStatus.failed);
    }
  }

  void _sendConnectionTest() {
    if (!_running || _socket == null) return;

    final packet = jsonEncode({
      'type': 'connection_test',
      'message': 'HELLO',
    });

    try {
      _socket!.send(
        utf8.encode(packet),
        InternetAddress(unityIp),
        unityPort,
      );

      print('Unity UDP test → $unityIp:$unityPort');
    } catch (e) {
      print('Unity UDP connection test failed: $e');
      _statusController.add(UnityStatus.failed);
    }
  }

  void _sendPosition(List<double> position) {
    if (!_running || _socket == null) return;

    if (position.length != 3) {
      print('Invalid XYZ data received: $position');
      return;
    }

    final double x = position[0];
    final double y = position[1];
    final double z = position[2];

    final packet = jsonEncode({
      'x': x,
      'y': y,
      'z': z,
    });

    final bytes = utf8.encode(packet);

    try {
      final sent = _socket!.send(
        bytes,
        InternetAddress(unityIp),
        unityPort,
      );

      if (sent > 0) {
        print(
          'XYZ → Unity | '
          'IP=$unityIp:$unityPort | '
          'X=${x.toStringAsFixed(2)} '
          'Y=${y.toStringAsFixed(2)} '
          'Z=${z.toStringAsFixed(2)}',
        );
      }
    } catch (e) {
      print('Unity UDP send failed: $e');
      _statusController.add(UnityStatus.failed);
    }
  }

  void setUnityDevice({
    required String ip,
    int port = 5005,
  }) {
    unityIp = ip.trim();
    unityPort = port;

    print('Unity device set to $unityIp:$unityPort');
  }

  Future<void> stop() async {
    await _positionSub?.cancel();
    _positionSub = null;

    _socket?.close();
    _socket = null;
    _running = false;

    _statusController.add(UnityStatus.disconnected);
  }

  bool get isRunning => _running;
}
