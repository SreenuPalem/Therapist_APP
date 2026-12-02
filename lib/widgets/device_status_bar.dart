import 'package:flutter/material.dart';
import '../services/ble_link.dart';

class DeviceStatusBar extends StatelessWidget {
  const DeviceStatusBar({super.key});

  @override
  Widget build(BuildContext context) {
    final connected = BleLink.instance.isConnected;
    final name = connected ? BleLink.instance.deviceName : 'Not connected';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Colors.grey.shade200)),
      ),
      child: Row(
        children: [
          Icon(Icons.bluetooth,
              size: 18, color: connected ? Colors.blue : Colors.grey.shade400),
          const SizedBox(width: 8),
          Text('Device: $name', style: const TextStyle(fontSize: 13)),
          const Spacer(),
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: connected ? Colors.green : Colors.grey.shade400,
            ),
          ),
        ],
      ),
    );
  }
}
