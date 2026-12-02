import 'package:flutter/material.dart';
import '../services/ble_link.dart';
import '../theme/app_theme.dart';

class DeviceStatusBar extends StatelessWidget {
  const DeviceStatusBar({super.key});

  @override
  Widget build(BuildContext context) {
    final connected = BleLink.instance.isConnected;
    final name = connected ? BleLink.instance.deviceName : 'Not connected';
    final tone = connected ? AppColors.success : AppColors.faint;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Icon(
              connected ? Icons.bluetooth_connected_rounded : Icons.bluetooth_rounded,
              size: 18,
              color: connected ? AppColors.primary : AppColors.faint,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(
                      text: 'Device  ',
                      style: TextStyle(color: AppColors.muted, fontWeight: FontWeight.w500),
                    ),
                    TextSpan(
                      text: name,
                      style: const TextStyle(color: AppColors.ink, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                style: const TextStyle(fontSize: 13),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: tone.withOpacity(0.12),
                borderRadius: BorderRadius.circular(AppRadii.pill),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: tone),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    connected ? 'Online' : 'Offline',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: connected ? AppColors.success : AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
