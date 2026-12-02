
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../services/ble_link.dart';
import 'dashboard_screen.dart';
import 'free_mode_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';

class BluetoothScreen extends StatefulWidget {
  final String therapistName;
  final String selectedSystem;
  final String patientName;
  final String patientId;

  const BluetoothScreen({
    super.key,
    this.therapistName = 'Therapist',
    this.selectedSystem = 'Therabot Standard',
    this.patientName = '',
    this.patientId = '',
  });

  @override
  State<BluetoothScreen> createState() => _BluetoothScreenState();
}

class _BluetoothScreenState extends State<BluetoothScreen>
    with SingleTickerProviderStateMixin {
  static const Color primaryBlue = AppColors.primary;
  static const Color darkBlue = AppColors.navy;
  static const Color background = AppColors.background;

  final TextEditingController xMinController =
      TextEditingController(text: '-20');
  final TextEditingController xMaxController =
      TextEditingController(text: '20');
  final TextEditingController yMinController =
      TextEditingController(text: '-15');
  final TextEditingController yMaxController =
      TextEditingController(text: '15');
  final TextEditingController zMinController =
      TextEditingController(text: '0');
  final TextEditingController zMaxController =
      TextEditingController(text: '30');

  List<ScanResult> scanResults = [];
  StreamSubscription? scanSubscription;

  late AnimationController animationController;

  bool scanning = false;
  bool connecting = false;
  bool connected = false;
  bool homeCompleted = false;
  bool calibrationCompleted = false;
  bool gravityLutCompleted = false;

  String? connectedDeviceName;
  String? scanError;

  String? patientSide;
  String? patientLimb;

  @override
  void initState() {
    super.initState();

    animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );

    animationController.forward();
    _startScan();
  }

  @override
  void dispose() {
    scanSubscription?.cancel();
    BleLink.instance.stopScan();
    animationController.dispose();

    xMinController.dispose();
    xMaxController.dispose();
    yMinController.dispose();
    yMaxController.dispose();
    zMinController.dispose();
    zMaxController.dispose();

    super.dispose();
  }

  // ------------------------------------------------------------
  // BLUETOOTH SCANNING
  // ------------------------------------------------------------

  Future<void> _startScan() async {
    if (scanning || connected) return;

    setState(() {
      scanning = true;
      scanError = null;
      scanResults = [];
    });

    try {
      await BleLink.instance.ensureReady();

      await scanSubscription?.cancel();

      scanSubscription = BleLink.instance.scanResults.listen((list) {
        final namedDevices = list
            .where((result) =>
                result.device.platformName.isNotEmpty)
            .toList()
          ..sort((a, b) => b.rssi.compareTo(a.rssi));

        if (mounted) {
          setState(() {
            scanResults = namedDevices;
          });
        }
      });

      await BleLink.instance.startScan();

      await BleLink.instance.isScanning
          .where((value) => value == false)
          .first;

      if (mounted) {
        setState(() {
          scanning = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          scanning = false;
          scanError = e.toString();
        });
      }
    }
  }

  // ------------------------------------------------------------
  // BLUETOOTH CONNECTION
  // ------------------------------------------------------------

  Future<void> _connect(BluetoothDevice device) async {
    setState(() {
      connecting = true;
      scanError = null;
    });

    try {
      await BleLink.instance.connectTo(device);

      if (!mounted) return;

      setState(() {
        connecting = false;
        connected = true;
        connectedDeviceName = device.platformName;
        scanError = null;
      });

      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }

      _showMessage(
        '${device.platformName} connected successfully',
        success: true,
      );
    } catch (e) {
      if (!mounted) return;

      setState(() {
        connecting = false;
        scanError = 'Could not connect: $e';
      });
    }
  }

  void _openDeviceSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Container(
              height: MediaQuery.of(context).size.height * 0.75,
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: background,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
              ),
              child: Column(
                children: [
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.blueGrey.shade300,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const SizedBox(height: 22),
                  const Row(
                    children: [
                      Icon(
                        Icons.bluetooth_searching,
                        color: primaryBlue,
                      ),
                      SizedBox(width: 10),
                      Text(
                        'Bluetooth Connection',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: darkBlue,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Select your rehabilitation device.',
                      style: TextStyle(
                        color: Colors.blueGrey.shade600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      const Text(
                        'Available Devices',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: scanning
                            ? null
                            : () async {
                                await _startScan();
                                setSheetState(() {});
                              },
                        icon: scanning
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.refresh),
                      ),
                    ],
                  ),
                  if (scanError != null)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        scanError!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  Expanded(
                    child: scanResults.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.bluetooth_disabled,
                                  size: 48,
                                  color: Colors.blueGrey,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  scanning
                                      ? 'Searching for devices...'
                                      : 'No devices found',
                                ),
                              ],
                            ),
                          )
                        : ListView.separated(
                            itemCount: scanResults.length,
                            separatorBuilder: (_, __) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final result = scanResults[index];

                              return ListTile(
                                leading: const CircleAvatar(
                                  backgroundColor: AppColors.primarySoft,
                                  child: Icon(
                                    Icons.bluetooth,
                                    color: primaryBlue,
                                  ),
                                ),
                                title: Text(
                                  result.device.platformName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  'Signal: ${result.rssi} dBm',
                                ),
                                trailing: connecting
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.arrow_forward_ios,
                                        size: 16,
                                      ),
                                onTap: connecting
                                    ? null
                                    : () => _connect(result.device),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // ------------------------------------------------------------
  // HOME OPERATION
  // ------------------------------------------------------------

  Future<void> _startHome() async {
    if (!connected) {
      _showConnectionRequired();
      return;
    }

    bool homing = false;
    String? homeError;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircleAvatar(
                    radius: 38,
                    backgroundColor: AppColors.primarySoft,
                    child: Icon(
                      Icons.home_rounded,
                      color: primaryBlue,
                      size: 38,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    homing
                        ? 'Homing Device'
                        : 'Move to Home Position',
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      color: darkBlue,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    homing
                        ? 'The device is moving to its home position. Please wait.'
                        : 'Make sure the device is ready before starting the homing operation.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.blueGrey.shade600,
                      height: 1.5,
                    ),
                  ),
                  if (homing) ...[
                    const SizedBox(height: 22),
                    const CircularProgressIndicator(),
                  ],
                  if (homeError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      homeError!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ],
                  const SizedBox(height: 22),
                  if (!homing)
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          setDialogState(() {
                            homing = true;
                            homeError = null;
                          });

                          try {
                            await BleLink.instance.sendAndWait(
                              'HOME',
                              (line) => line.trim() == 'OK',
                              timeout: const Duration(seconds: 70),
                            );

                            if (dialogContext.mounted) {
                              Navigator.of(dialogContext).pop();
                            }

                            if (mounted) {
                              setState(() {
                                homeCompleted = true;
                              });

                              _showMessage(
                                'Home position confirmed',
                                success: true,
                              );
                            }
                          } catch (e) {
                            if (dialogContext.mounted) {
                              setDialogState(() {
                                homing = false;
                                homeError =
                                    'HOME confirmation failed.\n$e';
                              });
                            }
                          }
                        },
                        icon: const Icon(Icons.home),
                        label: const Text('START HOMING'),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // ------------------------------------------------------------
  // PATIENT CONFIGURATION VALIDATION
  // ------------------------------------------------------------

  bool _validateConfiguration() {
    if (patientSide == null || patientLimb == null) {
      _showMessage(
        'Please select patient side and limb.',
      );
      return false;
    }

    final limits = [
      (xMinController, xMaxController, 'X'),
      (yMinController, yMaxController, 'Y'),
      (zMinController, zMaxController, 'Z'),
    ];

    for (final item in limits) {
      final minValue = double.tryParse(item.$1.text.trim());
      final maxValue = double.tryParse(item.$2.text.trim());

      if (minValue == null ||
          maxValue == null ||
          minValue >= maxValue) {
        _showMessage(
          'Enter valid ${item.$3} limits. Minimum must be less than maximum.',
        );
        return false;
      }
    }

    return true;
  }

  // ------------------------------------------------------------
  // GRAVITY LUT + PATIENT CALIBRATION
  // ------------------------------------------------------------

  Future<void> _startCalibration() async {
    if (!connected) {
      _showConnectionRequired();
      return;
    }

    if (!homeCompleted) {
      _showMessage('Please complete homing first.');
      return;
    }

    if (!_validateConfiguration()) return;

    bool lutRunning = false;
    bool lutCompleted = gravityLutCompleted;
    bool patientRunning = false;
    int lutCaptured = 0;
    int lutTotal = 161;
    int patientCaptured = 0;
    int patientTotal = 20;
    String statusMessage = 'Keep the device at HOME. Remove external force before starting the gravity calibration.';
    String? calibrationError;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final busy = lutRunning || patientRunning;
            final progress = lutCompleted
                ? (patientCaptured / patientTotal).clamp(0.0, 1.0)
                : (lutCaptured / lutTotal).clamp(0.0, 1.0);

            return PopScope(
              canPop: !busy,
              child: AlertDialog(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      radius: 36,
                      backgroundColor: AppColors.primarySoft,
                      child: Icon(
                        busy ? Icons.sync : Icons.tune_rounded,
                        color: primaryBlue,
                        size: 36,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      lutCompleted
                          ? (patientRunning ? 'Patient Calibration' : 'Gravity LUT Completed')
                          : (lutRunning ? 'Gravity LUT Calibration' : 'Device Calibration'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: darkBlue,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      lutCompleted
                          ? (patientRunning
                              ? statusMessage
                              : 'Support the patient’s hand or leg naturally at HOME. Ask the patient to remain relaxed and still while 20 fresh load-cell samples are collected.')
                          : statusMessage,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        height: 1.45,
                        color: Colors.blueGrey.shade600,
                      ),
                    ),
                    if (busy || lutCompleted) ...[
                      const SizedBox(height: 20),
                      LinearProgressIndicator(
                        value: progress,
                        minHeight: 7,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      const SizedBox(height: 9),
                      Text(
                        lutCompleted
                            ? 'Patient samples: $patientCaptured / $patientTotal'
                            : 'LUT points: $lutCaptured / $lutTotal',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                    if (lutCompleted && !patientRunning) ...[
                      const SizedBox(height: 10),
                      const Text(
                        'Gravity compensation is ready. Continue with patient reference calibration.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.green,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    if (calibrationError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        calibrationError!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ],
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 49,
                      child: ElevatedButton.icon(
                        onPressed: busy
                            ? null
                            : () async {
                                setDialogState(() => calibrationError = null);

                                if (!lutCompleted) {
                                  setDialogState(() {
                                    lutRunning = true;
                                    lutCaptured = 0;
                                    statusMessage = 'Taring the three load cells, then capturing 161 gravity LUT positions. Please keep the mechanism clear and do not apply force.';
                                  });
                                  try {
                                    await BleLink.instance.startGravityLutCalibration(
                                      onStatus: (status) {
                                        if (!dialogContext.mounted) return;
                                        setDialogState(() {
                                          statusMessage = switch (status) {
                                            'TARE_PENDING' => 'Preparing load-cell tare...',
                                            'TARE_DONE' => 'Tare complete. Starting the gravity sweep...',
                                            'GRAVITY_CAL_STARTED' => 'Capturing gravity compensation points. Please wait...',
                                            _ => status,
                                          };
                                        });
                                      },
                                      onProgress: (captured, total) {
                                        if (!dialogContext.mounted) return;
                                        setDialogState(() {
                                          lutCaptured = captured;
                                          lutTotal = total;
                                        });
                                      },
                                    );

                                    if (!dialogContext.mounted) return;
                                    if (mounted) {
                                      setState(() => gravityLutCompleted = true);
                                    }
                                    setDialogState(() {
                                      lutRunning = false;
                                      lutCompleted = true;
                                      lutCaptured = lutTotal;
                                      statusMessage = 'Gravity LUT calibration completed.';
                                    });
                                  } catch (e) {
                                    if (!dialogContext.mounted) return;
                                    setDialogState(() {
                                      lutRunning = false;
                                      calibrationError = e.toString();
                                    });
                                  }
                                } else {
                                  setDialogState(() {
                                    patientRunning = true;
                                    patientCaptured = 0;
                                  });
                                  try {
                                    await BleLink.instance.startPatientCalibration(
                                      onStatus: (status) {
                                        if (!dialogContext.mounted) return;
                                        setDialogState(() {
                                          statusMessage = status == 'PATIENT_CAL_PENDING'
                                              ? 'Collecting fresh synchronized patient reference samples...'
                                              : status;
                                        });
                                      },
                                      onProgress: (captured, total) {
                                        if (!dialogContext.mounted) return;
                                        setDialogState(() {
                                          patientCaptured = captured;
                                          patientTotal = total;
                                        });
                                      },
                                    );

                                    if (!dialogContext.mounted) return;
                                    setDialogState(() {
                                      patientRunning = false;
                                      patientCaptured = patientTotal;
                                    });
                                    if (mounted) {
                                      setState(() {
                                        calibrationCompleted = true;
                                      });
                                    }
                                    Navigator.of(dialogContext).pop();
                                    if (mounted) {
                                      _showMessage('Gravity LUT and patient calibration completed.', success: true);
                                      _openDashboard();
                                    }
                                  } catch (e) {
                                    if (!dialogContext.mounted) return;
                                    setDialogState(() {
                                      patientRunning = false;
                                      calibrationError = e.toString();
                                    });
                                  }
                                }
                              },
                        icon: Icon(lutCompleted ? Icons.person_pin_circle_outlined : Icons.tune),
                        label: Text(
                          busy
                              ? 'PLEASE WAIT...'
                              : (lutCompleted ? 'START PATIENT CALIBRATION' : 'START LUT CALIBRATION'),
                        ),
                      ),
                    ),
                    if (!busy)
                      TextButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        child: const Text('CLOSE'),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ------------------------------------------------------------
  // DASHBOARD
  // ------------------------------------------------------------

  void _openDashboard() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => DashboardScreen(
          patientName: widget.patientName,
        ),
      ),
      (route) => false,
    );
  }

  // ------------------------------------------------------------
  // FREE MODE
  // Existing FreeModeScreen is intentionally unchanged.
  // ------------------------------------------------------------

  void _openFreeMode() {
    if (!connected) {
      _showConnectionRequired();
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FreeModeScreen(
  patientName: widget.patientName,
),
      ),
    );
  }

  // ------------------------------------------------------------
  // MESSAGES
  // ------------------------------------------------------------

  void _showConnectionRequired() {
    _showMessage('Please connect the Therabot device first.');
  }

  void _showMessage(String message, {bool success = false}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor:
            success ? Colors.green.shade700 : null,
        content: Text(message),
      ),
    );
  }

  // ------------------------------------------------------------
  // UI HELPERS
  // ------------------------------------------------------------

  Widget _buildBrand() {
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Image.asset(
        'assets/logo.png',
        width: 48,
        height: 48,
        fit: BoxFit.contain,
      ),
      const SizedBox(width: 8),
      const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'ANTHERA',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w900,
              color: Color(0xFF174C91),
            ),
          ),
          Text(
            'DYNAMICS',
            style: TextStyle(
              fontSize: 10,
              letterSpacing: 2.4,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1685D8),
            ),
          ),
        ],
      ),
    ],
  );
}

  Widget _sectionTitle(String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, color: primaryBlue, size: 21),
        const SizedBox(width: 9),
        Text(
          title,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: darkBlue,
          ),
        ),
      ],
    );
  }

  Widget _statusIcon(bool completed) {
    return Icon(
      completed ? Icons.check_circle : Icons.radio_button_unchecked,
      color: completed ? AppColors.success : AppColors.faint,
      size: 23,
    );
  }

  Widget _stepCard({
    required int number,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool completed,
    required VoidCallback onTap,
    String action = 'OPEN',
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(17),
      child: Container(
        margin: const EdgeInsets.only(bottom: 11),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(17),
          border: Border.all(
            color: completed
                ? AppColors.success.withOpacity(0.25)
                : AppColors.border,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.025),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: Color(0xFFE6F2FF),
                shape: BoxShape.circle,
              ),
              child: Text(
                '$number',
                style: const TextStyle(
                  color: primaryBlue,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(width: 10),
            CircleAvatar(
              radius: 22,
              backgroundColor: AppColors.primarySoft,
              child: Icon(icon, color: primaryBlue),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: darkBlue,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.blueGrey.shade600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            if (completed)
              _statusIcon(true)
            else
              TextButton(
                onPressed: onTap,
                child: Text(
                  action,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _choiceButton({
    required String title,
    required String value,
    required String? selectedValue,
    required IconData icon,
    required ValueChanged<String> onSelected,
  }) {
    final selected = value == selectedValue;

    return Expanded(
      child: InkWell(
        onTap: () => onSelected(value),
        borderRadius: BorderRadius.circular(11),
        child: Container(
          height: 45,
          decoration: BoxDecoration(
            color: selected ? primaryBlue : Colors.white,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected
                  ? primaryBlue
                  : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: selected ? Colors.white : primaryBlue,
              ),
              const SizedBox(width: 6),
              Text(
                title,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : darkBlue,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _limitInput({
    required String axis,
    required TextEditingController minController,
    required TextEditingController maxController,
  }) {
    return Expanded(
      child: Column(
        children: [
          Text(
            '$axis (cm)',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: darkBlue,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: minController,
                  keyboardType:
                      const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Min',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: TextField(
                  controller: maxController,
                  keyboardType:
                      const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Max',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _patientConfiguration() {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: primaryBlue),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle(
            'Patient Configuration',
            Icons.tune_rounded,
          ),
          const SizedBox(height: 7),
          Text(
            'Select side, limb and set extreme limits.',
            style: TextStyle(
              fontSize: 11,
              color: Colors.blueGrey.shade600,
            ),
          ),
          const SizedBox(height: 15),
          const Text(
            'Patient Side *',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _choiceButton(
                title: 'Left',
                value: 'Left',
                selectedValue: patientSide,
                icon: Icons.back_hand_outlined,
                onSelected: (value) {
                  setState(() => patientSide = value);
                },
              ),
              const SizedBox(width: 8),
              _choiceButton(
                title: 'Right',
                value: 'Right',
                selectedValue: patientSide,
                icon: Icons.back_hand_outlined,
                onSelected: (value) {
                  setState(() => patientSide = value);
                },
              ),
            ],
          ),
          const SizedBox(height: 15),
          const Text(
            'Patient Limb *',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _choiceButton(
                title: 'Arm',
                value: 'Arm',
                selectedValue: patientLimb,
                icon: Icons.accessibility_new,
                onSelected: (value) {
                  setState(() => patientLimb = value);
                },
              ),
              const SizedBox(width: 8),
              _choiceButton(
                title: 'Leg',
                value: 'Leg',
                selectedValue: patientLimb,
                icon: Icons.directions_walk,
                onSelected: (value) {
                  setState(() => patientLimb = value);
                },
              ),
            ],
          ),
          const SizedBox(height: 15),
          const Text(
            'Extreme Limits (cm) *',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _limitInput(
                axis: 'X',
                minController: xMinController,
                maxController: xMaxController,
              ),
              const SizedBox(width: 7),
              _limitInput(
                axis: 'Y',
                minController: yMinController,
                maxController: yMaxController,
              ),
              const SizedBox(width: 7),
              _limitInput(
                axis: 'Z',
                minController: zMinController,
                maxController: zMaxController,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'These limits are currently stored in this app session; firmware enforcement is not configured.',
            style: TextStyle(
              fontSize: 10,
              color: Colors.orange.shade800,
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // MAIN SCREEN
  // ------------------------------------------------------------

  Widget _panel({required Widget child, EdgeInsets padding = const EdgeInsets.all(14)}) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: AppColors.border),
        boxShadow: AppShadows.card,
      ),
      child: child,
    );
  }

  Widget _roundIcon(IconData icon, {double size = 58}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.32),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFE6F1FE), Color(0xFFD3E6FC)],
        ),
      ),
      child: Icon(icon, color: AppColors.primary, size: size * 0.5),
    );
  }

  Widget _gradientButton({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
    double height = 58,
  }) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadii.md),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.18),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadii.md),
            onTap: onTap,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: connected ? AppColors.success : AppColors.primary, size: 24),
                const SizedBox(width: 12),
                Text(
                  label,
                  style: const TextStyle(
                    color: AppColors.navy,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(Icons.arrow_forward_rounded, color: AppColors.navy, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _compactChoice({
    required String title,
    required String value,
    required String? selected,
    required IconData icon,
    required ValueChanged<String> onSelected,
  }) {
    final isSelected = selected == value;
    return Expanded(
      child: GestureDetector(
        onTap: () => onSelected(value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: 42,
          decoration: BoxDecoration(
            gradient: isSelected ? AppColors.buttonGradient : null,
            color: isSelected ? null : AppColors.surfaceMuted,
            borderRadius: BorderRadius.circular(AppRadii.sm),
            border: Border.all(
              color: isSelected ? Colors.transparent : AppColors.border,
            ),
            boxShadow: isSelected ? AppShadows.raised : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: isSelected ? Colors.white : AppColors.muted),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: isSelected ? Colors.white : AppColors.inkSoft,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _glassButton({required IconData icon, required VoidCallback onTap, String? tooltip}) {
    return Tooltip(
      message: tooltip ?? '',
      child: Material(
        color: Colors.white.withOpacity(0.12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.md),
          side: BorderSide(color: Colors.white.withOpacity(0.18)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.md),
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, color: Colors.white, size: 22),
          ),
        ),
      ),
    );
  }

  Widget _setupTile({
    required IconData icon,
    required String title,
    required String subtitle,
    bool done = false,
    VoidCallback? onTap,
    Widget? bottom,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: done ? AppColors.success.withOpacity(0.35) : AppColors.border),
        boxShadow: AppShadows.card,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.lg),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _roundIcon(icon, size: 44),
                    const Spacer(),
                    if (done)
                      const Icon(Icons.check_circle_rounded, color: AppColors.success, size: 22)
                    else if (onTap != null)
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.arrow_forward_rounded, size: 16, color: AppColors.primary),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  title,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: done ? AppColors.success : AppColors.muted,
                    fontWeight: done ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                if (bottom != null) ...[
                  const SizedBox(height: 12),
                  bottom,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final patientLabel = widget.patientName.isEmpty ? 'Selected Patient' : widget.patientName;
    final initials = patientLabel
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0].toUpperCase())
        .join();

    return Scaffold(
      backgroundColor: background,
      body: FadeTransition(
        opacity: animationController,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  // ---------------- HERO HEADER ----------------
                  Container(
                    decoration: const BoxDecoration(
                      gradient: AppColors.heroGradient,
                      borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 22),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                _glassButton(
                                  icon: Icons.arrow_back_rounded,
                                  tooltip: 'Back',
                                  onTap: () => Navigator.of(context).maybePop(),
                                ),
                                const SizedBox(width: 12),
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'DEVICE SETUP',
                                        style: TextStyle(
                                          color: Colors.white70,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 1.6,
                                        ),
                                      ),
                                      SizedBox(height: 2),
                                      Text(
                                        'Connect Therabot',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 20,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.4,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                _glassButton(
                                  icon: Icons.settings_outlined,
                                  tooltip: 'Device settings',
                                  onTap: _openDeviceSheet,
                                ),
                              ],
                            ),
                            const SizedBox(height: 22),

                            // Patient details
                            Row(
                              children: [
                                Container(
                                  width: 54,
                                  height: 54,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: const LinearGradient(
                                      colors: [AppColors.sky, AppColors.primaryBright],
                                    ),
                                    border: Border.all(color: Colors.white.withOpacity(0.5), width: 2),
                                  ),
                                  child: initials.isEmpty
                                      ? const Icon(Icons.person_outline_rounded, color: Colors.white)
                                      : Text(
                                          initials,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 19,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                ),
                                const SizedBox(width: 13),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        patientLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 20,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.3,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        widget.patientId.isEmpty ? 'Patient profile' : 'ID: ${widget.patientId}',
                                        style: TextStyle(color: Colors.white.withOpacity(0.7), fontSize: 13),
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: () => Navigator.of(context).maybePop(),
                                  icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                                  label: const Text('Change'),
                                  style: TextButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    backgroundColor: Colors.white.withOpacity(0.12),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    shape: const StadiumBorder(),
                                    textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 18),

                            // Selected device
                            Container(
                              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.08),
                                borderRadius: BorderRadius.circular(AppRadii.lg),
                                border: Border.all(color: Colors.white.withOpacity(0.14)),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      color: Colors.white.withOpacity(0.14),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: const Icon(Icons.precision_manufacturing_outlined, color: Colors.white, size: 22),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          widget.selectedSystem,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white),
                                        ),
                                        const SizedBox(height: 5),
                                        StatusPill(
                                          label: connected
                                              ? (connectedDeviceName ?? 'Connected')
                                              : (scanning ? 'Searching…' : 'Not connected'),
                                          color: connected
                                              ? const Color(0xFF4ADE80)
                                              : (scanning ? const Color(0xFFFFD166) : const Color(0xFFFCA5A5)),
                                          onDark: true,
                                        ),
                                      ],
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: _openDeviceSheet,
                                    style: TextButton.styleFrom(
                                      foregroundColor: AppColors.sky,
                                      textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                                    ),
                                    child: const Text('Change Device'),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),

                            // Bluetooth connect action
                            _gradientButton(
                              label: connected ? 'Device Connected' : (scanning ? 'Searching Devices' : 'Connect Device'),
                              icon: connected ? Icons.bluetooth_connected : Icons.bluetooth,
                              onTap: _openDeviceSheet,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 22, 16, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SectionLabel('Patient setup'),
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: _setupTile(
                                  icon: Icons.home_outlined,
                                  title: 'Home',
                                  subtitle: homeCompleted ? 'Position confirmed' : 'Set home position',
                                  done: homeCompleted,
                                  onTap: _startHome,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _setupTile(
                                  icon: Icons.my_location_outlined,
                                  title: 'Calibrate',
                                  subtitle: calibrationCompleted ? 'Completed' : 'Set home & limits',
                                  done: calibrationCompleted,
                                  onTap: _startCalibration,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: _setupTile(
                                  icon: Icons.back_hand_outlined,
                                  title: 'Hand Side',
                                  subtitle: patientSide ?? 'Choose a side',
                                  bottom: Row(
                                    children: [
                                      _compactChoice(title: 'Left', value: 'Left', selected: patientSide, icon: Icons.swipe_left, onSelected: (v) => setState(() => patientSide = v)),
                                      const SizedBox(width: 6),
                                      _compactChoice(title: 'Right', value: 'Right', selected: patientSide, icon: Icons.swipe_right, onSelected: (v) => setState(() => patientSide = v)),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _setupTile(
                                  icon: Icons.accessibility_new_rounded,
                                  title: 'Limb',
                                  subtitle: patientLimb ?? 'Choose a limb',
                                  bottom: Row(
                                    children: [
                                      _compactChoice(title: 'Arm', value: 'Arm', selected: patientLimb, icon: Icons.fitness_center, onSelected: (v) => setState(() => patientLimb = v)),
                                      const SizedBox(width: 6),
                                      _compactChoice(title: 'Leg', value: 'Leg', selected: patientLimb, icon: Icons.directions_walk, onSelected: (v) => setState(() => patientLimb = v)),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Keep the existing X/Y/Z limit inputs accessible without changing their validation.
                        _panel(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                          child: Theme(
                            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                            child: ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              childrenPadding: const EdgeInsets.only(bottom: 14),
                              leading: _roundIcon(Icons.tune_rounded, size: 40),
                              title: const Text('Movement Limits (cm)', style: TextStyle(color: AppColors.ink, fontWeight: FontWeight.w800, fontSize: 15)),
                              subtitle: const Text('Configure X, Y and Z minimum / maximum values', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _limitInput(axis: 'X', minController: xMinController, maxController: xMaxController),
                                    const SizedBox(width: 8),
                                    _limitInput(axis: 'Y', minController: yMinController, maxController: yMaxController),
                                    const SizedBox(width: 8),
                                    _limitInput(axis: 'Z', minController: zMinController, maxController: zMaxController),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),

                        const SectionLabel('Start therapy'),
                        // Free Mode
                        Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(AppRadii.xl),
                            gradient: AppColors.heroGradient,
                            boxShadow: [
                              BoxShadow(color: AppColors.navy.withOpacity(0.28), blurRadius: 24, offset: const Offset(0, 12)),
                            ],
                          ),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: _openFreeMode,
                              borderRadius: BorderRadius.circular(AppRadii.xl),
                              child: Padding(
                                padding: const EdgeInsets.all(18),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 60,
                                      height: 60,
                                      decoration: const BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: LinearGradient(colors: [AppColors.sky, AppColors.primaryBright]),
                                      ),
                                      child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 36),
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const Text('Free Mode', style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
                                          const SizedBox(height: 4),
                                          Text('Move device freely with real-time control', style: TextStyle(color: Colors.white.withOpacity(0.75), fontSize: 13)),
                                        ],
                                      ),
                                    ),
                                    const Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 24),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (scanError != null) ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.dangerSoft,
                              borderRadius: BorderRadius.circular(AppRadii.md),
                              border: Border.all(color: AppColors.danger.withOpacity(0.25)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 19),
                                const SizedBox(width: 9),
                                Expanded(child: Text(scanError!, style: const TextStyle(color: AppColors.danger, fontSize: 12.5, fontWeight: FontWeight.w600))),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Bottom navigation
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                border: const Border(top: BorderSide(color: AppColors.border)),
                boxShadow: [BoxShadow(color: AppColors.navy.withOpacity(0.06), blurRadius: 18, offset: const Offset(0, -6))],
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Row(
                    children: [
                      _bottomItem(Icons.home_outlined, 'Home', true, () {}),
                      _bottomItem(Icons.people_outline, 'Patients', false, () => Navigator.of(context).maybePop()),
                      _bottomItem(Icons.bar_chart_rounded, 'Analytics', false, () => _showMessage('Analytics is available from the dashboard.')),
                      _bottomItem(Icons.settings_outlined, 'Settings', false, _openDeviceSheet),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bottomItem(IconData icon, String label, bool selected, VoidCallback onTap) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                decoration: BoxDecoration(
                  color: selected ? AppColors.primarySoft : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
                child: Icon(icon, color: selected ? AppColors.primary : AppColors.muted, size: 23),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  color: selected ? AppColors.primary : AppColors.muted,
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
