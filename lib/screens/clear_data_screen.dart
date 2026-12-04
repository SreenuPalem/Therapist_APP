import 'package:flutter/material.dart';

import '../services/ble_link.dart';
import '../services/motion_storage.dart';
import '../services/session_log.dart';
import '../services/test_result_storage.dart';
import '../widgets/device_status_bar.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';

class ClearDataScreen extends StatefulWidget {
  const ClearDataScreen({super.key});

  @override
  State<ClearDataScreen> createState() => _ClearDataScreenState();
}

class _ClearDataScreenState extends State<ClearDataScreen> {
  bool clearing = false;

  Future<void> _clearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Clear all data?'),
        content: const Text('This will permanently delete all saved motions and strength test results on this device. Patients are kept.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => clearing = true);
    try {
      await MotionStorage.instance.clearAll();
      await TestResultStorage.instance.clearAll();
      await SessionLogStorage.instance.clearAll();

      if (BleLink.instance.isConnected) {
        try {
          await BleLink.instance.sendAndWait('CLEAR', (l) => l == 'CLEARED');
        } catch (_) {
          // ESP might be mid-playback or unreachable - local data is already
          // cleared, which is the part that matters for the saved library.
        }
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('All saved data cleared.')));
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed to clear data: $e')));
      }
    } finally {
      if (mounted) setState(() => clearing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(flexibleSpace: const AppBarGradient(), leading: const BackButton(), title: const Text('Clear Data')),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppCard(
                      padding: const EdgeInsets.fromLTRB(22, 28, 22, 24),
                      child: Column(
                        children: [
                          Container(
                            width: 84,
                            height: 84,
                            decoration: BoxDecoration(
                              color: AppColors.dangerSoft,
                              borderRadius: BorderRadius.circular(AppRadii.lg),
                            ),
                            child: const Icon(Icons.delete_outline_rounded,
                                size: 42, color: AppColors.danger),
                          ),
                          const SizedBox(height: 20),
                          const Text(
                            'Clear all saved data?',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: AppColors.ink,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'This will delete all saved data from this device.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 14.5, color: AppColors.muted, height: 1.4),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: clearing ? null : _clearAll,
                        style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
                        child: clearing
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white))
                            : const Text('Clear All Data'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const DeviceStatusBar(),
        ],
      ),
    );
  }
}
