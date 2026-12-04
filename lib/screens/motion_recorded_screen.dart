import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

import '../models/motion.dart';
import '../services/motion_smoother.dart';
import '../services/motion_storage.dart';
import '../services/patient_store.dart';
import '../widgets/device_status_bar.dart';
import '../widgets/app_ui.dart';

class MotionRecordedScreen extends StatefulWidget {
  /// These are ALWAYS the raw samples received from the ESP.
  final List<MotionSample> samples;

  const MotionRecordedScreen({
    super.key,
    required this.samples,
  });

  @override
  State<MotionRecordedScreen> createState() =>
      _MotionRecordedScreenState();
}

class _MotionRecordedScreenState
    extends State<MotionRecordedScreen> {
  final TextEditingController nameCtrl =
      TextEditingController();

  bool saving = false;

  bool smoothMotion = true;

  @override
  void dispose() {
    nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = nameCtrl.text.trim();

    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Enter a name for this motion.',
          ),
        ),
      );
      return;
    }

    setState(() {
      saving = true;
    });

    try {
      // ========================================================
      // RAW vs SMOOTHED MOTION
      // ========================================================
      //
      // widget.samples are always the untouched samples
      // received from the ESP.
      //
      // YES:
      //     Apply MotionSmoother.
      //
      // NO:
      //     Save the raw recording unchanged.
      // ========================================================

      final List<MotionSample> samplesToSave =
          smoothMotion
              ? MotionSmoother.process(
                  widget.samples,
                )
              : List<MotionSample>.from(
                  widget.samples,
                );

      debugPrint(
        '========================================',
      );

      debugPrint(
        'RAW samples   : ${widget.samples.length}',
      );

      debugPrint(
        'Smoothing     : '
        '${smoothMotion ? "YES" : "NO"}',
      );

      debugPrint(
        'SAVED samples : ${samplesToSave.length}',
      );

      debugPrint(
        '========================================',
      );

      // ========================================================
      // SAVE MOTION
      // ========================================================

      await MotionStorage.instance.save(
        name,
        samplesToSave,
        patientId: PatientStore.instance.activePatient.value?.id,
      );

      if (!mounted) {
        return;
      }

      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) {
        return;
      }

      setState(() {
        saving = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not save motion: $e',
          ),
        ),
      );
    }
  }

  void _cancel() {
    Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(flexibleSpace: const AppBarGradient(), 
        leading: const BackButton(),
        title: const Text(
          'Motion Recorded',
        ),
      ),

      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const SizedBox(
                    height: 20,
                  ),

                  // ==================================================
                  // SUCCESS ICON
                  // ==================================================

                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF4ADE80), AppColors.success],
                      ),
                      border: Border.all(color: Colors.white, width: 5),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.success.withOpacity(0.35),
                          blurRadius: 26,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      size: 50,
                      color: Colors.white,
                    ),
                  ),

                  const SizedBox(
                    height: 24,
                  ),

                  // ==================================================
                  // TITLE
                  // ==================================================

                  const Text(
                    'Recording completed successfully!',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),

                  const SizedBox(
                    height: 8,
                  ),

                  // ==================================================
                  // RAW SAMPLE COUNT
                  // ==================================================

                  Text(
                    '${widget.samples.length} raw samples received.',
                    style: TextStyle(
                      color: Colors.grey.shade600,
                    ),
                  ),

                  const SizedBox(
                    height: 24,
                  ),

                  // ==================================================
                  // SMOOTH YES / NO
                  // ==================================================

                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment:
                            CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Smooth this motion?',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight:
                                  FontWeight.bold,
                            ),
                          ),

                          const SizedBox(
                            height: 6,
                          ),

                          Text(
                            'Smoothing removes initial idle time '
                            'and long all-motor stops, then applies '
                            'independent moving-window smoothing '
                            'to each motor.',
                            style: TextStyle(
                              color:
                                  Colors.grey.shade600,
                              fontSize: 13,
                            ),
                          ),

                          const SizedBox(
                            height: 12,
                          ),

                          Row(
                            children: [
                              // ========================================
                              // YES
                              // ========================================

                              Expanded(
                                child:
                                    RadioListTile<bool>(
                                  contentPadding:
                                      EdgeInsets.zero,
                                  title:
                                      const Text(
                                    'Yes',
                                  ),
                                  value: true,
                                  groupValue:
                                      smoothMotion,
                                  onChanged: saving
                                      ? null
                                      : (value) {
                                          if (value ==
                                              null) {
                                            return;
                                          }

                                          setState(
                                            () {
                                              smoothMotion =
                                                  value;
                                            },
                                          );
                                        },
                                ),
                              ),

                              // ========================================
                              // NO
                              // ========================================

                              Expanded(
                                child:
                                    RadioListTile<bool>(
                                  contentPadding:
                                      EdgeInsets.zero,
                                  title:
                                      const Text(
                                    'No',
                                  ),
                                  value: false,
                                  groupValue:
                                      smoothMotion,
                                  onChanged: saving
                                      ? null
                                      : (value) {
                                          if (value ==
                                              null) {
                                            return;
                                          }

                                          setState(
                                            () {
                                              smoothMotion =
                                                  value;
                                            },
                                          );
                                        },
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(
                    height: 24,
                  ),

                  // ==================================================
                  // MOTION NAME
                  // ==================================================

                  TextField(
                    controller: nameCtrl,
                    enabled: !saving,
                    textInputAction:
                        TextInputAction.done,
                    decoration:
                        const InputDecoration(
                      labelText:
                          'Motion Name',
                      prefixIcon:
                          Icon(
                        Icons.badge_outlined,
                      ),
                    ),
                  ),

                  const SizedBox(
                    height: 24,
                  ),

                  // ==================================================
                  // SAVE BUTTON
                  // ==================================================

                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed:
                          saving ? null : _save,
                      child: saving
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child:
                                  CircularProgressIndicator(
                                strokeWidth: 2,
                                color:
                                    Colors.white,
                              ),
                            )
                          : Text(
                              smoothMotion
                                  ? 'Smooth & Save Motion'
                                  : 'Save Raw Motion',
                            ),
                    ),
                  ),

                  const SizedBox(
                    height: 12,
                  ),

                  // ==================================================
                  // CANCEL
                  // ==================================================

                  TextButton(
                    onPressed:
                        saving ? null : _cancel,
                    child: const Text(
                      'Cancel',
                    ),
                  ),

                  const SizedBox(
                    height: 12,
                  ),
                ],
              ),
            ),
          ),

          // ========================================================
          // DEVICE STATUS BAR
          // ========================================================

          const DeviceStatusBar(),
        ],
      ),
    );
  }
}