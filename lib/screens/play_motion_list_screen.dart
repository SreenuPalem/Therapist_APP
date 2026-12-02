import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/motion.dart';
import '../services/motion_storage.dart';
import '../widgets/device_status_bar.dart';
import 'play_motion_configure_screen.dart';
import 'record_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';

class PlayMotionListScreen extends StatefulWidget {
  const PlayMotionListScreen({super.key});

  @override
  State<PlayMotionListScreen> createState() =>
      _PlayMotionListScreenState();
}

class _PlayMotionListScreenState
    extends State<PlayMotionListScreen> {
  final Color primaryColor = AppColors.primary;

  final TextEditingController _searchController =
      TextEditingController();

  // Six directional thresholds, in the order the ESP expects:
  // M1 Forward, M1 Backward, M2 Forward, M2 Backward, M3 Forward, M3 Backward.
  final List<TextEditingController> _thresholdControllers =
      List.generate(6, (_) => TextEditingController());

  // Common speed factor (0.5 to 2.0), sent with every playback mode.
  final TextEditingController _speedController =
      TextEditingController(text: '1.00');

  final TextEditingController _setsController =
      TextEditingController(text: '1');

  final TextEditingController _repsController =
      TextEditingController(text: '1');

  final TextEditingController _restController =
      TextEditingController(text: '0');

  List<SavedMotion> motions = [];

  final List<SavedMotion> selectedMotions = [];

  final Map<String, MotionPlaybackConfig>
      configurations = {};

  SavedMotion? currentMotion;

  PlaybackMode mode = PlaybackMode.passive;

  bool loading = true;
  bool dropdownOpen = false;

  // Configuration automatically starts when
  // the first motion is selected.
  bool configurationStarted = false;

  String searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadMotions();
  }

  @override
  void dispose() {
    _searchController.dispose();
    for (final c in _thresholdControllers) {
      c.dispose();
    }
    _speedController.dispose();
    _setsController.dispose();
    _repsController.dispose();
    _restController.dispose();

    super.dispose();
  }

  Future<void> _loadMotions() async {
    setState(() {
      loading = true;
    });

    final allMotions =
        await MotionStorage.instance.listAll();

    if (!mounted) return;

    setState(() {
      motions = allMotions;

      selectedMotions.removeWhere(
        (selectedMotion) =>
            !motions.any(
          (motion) =>
              motion.id == selectedMotion.id,
        ),
      );

      configurations.removeWhere(
        (id, config) =>
            !motions.any(
          (motion) => motion.id == id,
        ),
      );

      if (currentMotion != null &&
          !motions.any(
            (motion) =>
                motion.id == currentMotion!.id,
          )) {
        currentMotion =
            selectedMotions.isEmpty
                ? null
                : selectedMotions.first;

        configurationStarted =
            selectedMotions.isNotEmpty;
      }

      loading = false;
    });

    if (currentMotion != null) {
      _loadCurrentConfiguration();
    }
  }

  List<SavedMotion> get filteredMotions {
    final query =
        searchQuery.trim().toLowerCase();

    if (query.isEmpty) {
      return motions;
    }

    return motions.where((motion) {
      return motion.name
          .toLowerCase()
          .contains(query);
    }).toList();
  }

  void _toggleDropdown() {
    setState(() {
      dropdownOpen = !dropdownOpen;

      if (!dropdownOpen) {
        _searchController.clear();
        searchQuery = '';
      }
    });
  }

  bool _isSelected(SavedMotion motion) {
    return selectedMotions.any(
      (item) => item.id == motion.id,
    );
  }

  void _toggleMotionSelection(
    SavedMotion motion,
  ) {
    final alreadySelected =
        _isSelected(motion);

    if (alreadySelected &&
        currentMotion?.id == motion.id) {
      _saveCurrentConfiguration();
    }

    setState(() {
      if (alreadySelected) {
        selectedMotions.removeWhere(
          (item) => item.id == motion.id,
        );

        configurations.remove(motion.id);

        if (currentMotion?.id == motion.id) {
          currentMotion =
              selectedMotions.isEmpty
                  ? null
                  : selectedMotions.first;
        }

        if (selectedMotions.isEmpty) {
          configurationStarted = false;
        }
      } else {
        selectedMotions.add(motion);

        // Automatically start configuration
        // immediately after first selection.
        if (currentMotion == null) {
          currentMotion = motion;
        }

        configurationStarted = true;
      }
    });

    if (currentMotion != null) {
      _loadCurrentConfiguration();
    }
  }

  void _configureSelectedMotions() {
    if (selectedMotions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Select at least one motion first.',
          ),
        ),
      );
      return;
    }

    setState(() {
      configurationStarted = true;

      currentMotion ??=
          selectedMotions.first;

      dropdownOpen = false;

      _searchController.clear();
      searchQuery = '';
    });

    _loadCurrentConfiguration();
  }

  void _selectMotionForConfiguration(
    SavedMotion motion,
  ) {
    if (currentMotion?.id == motion.id) {
      return;
    }

    if (currentMotion != null) {
      _saveCurrentConfiguration();
    }

    setState(() {
      currentMotion = motion;
      configurationStarted = true;
    });

    _loadCurrentConfiguration();
  }

  void _saveCurrentConfiguration() {
    if (currentMotion == null) return;

    configurations[currentMotion!.id] =
        _readConfiguration();
  }

  MotionPlaybackConfig _readConfiguration() {
    int sets =
        int.tryParse(
              _setsController.text.trim(),
            ) ??
            1;

    int reps =
        int.tryParse(
              _repsController.text.trim(),
            ) ??
            1;

    int rest =
        int.tryParse(
              _restController.text.trim(),
            ) ??
            0;

    final thresholds = _thresholdControllers.map((c) {
      final v = double.tryParse(c.text.trim()) ?? mode.defaultThresholdKg;
      return v.isFinite && v > 0 ? v : mode.defaultThresholdKg;
    }).toList();

    double speed = double.tryParse(_speedController.text.trim()) ?? 1.0;
    if (!speed.isFinite) speed = 1.0;
    speed = speed.clamp(0.5, 2.0).toDouble();

    if (sets < 1) sets = 1;
    if (reps < 1) reps = 1;
    if (rest < 0) rest = 0;

    return MotionPlaybackConfig(
      motion: currentMotion!,
      mode: mode,
      thresholdKg:
          mode.needsThreshold
              ? thresholds.first
              : 0,
      directionalThresholds: mode.needsThreshold
          ? thresholds
          : const [1, 1, 1, 1, 1, 1],
      speedFactor: speed,
      sets: sets,
      reps: reps,
      restSeconds: rest,
    );
  }

  void _loadCurrentConfiguration() {
    if (currentMotion == null) return;

    final existing =
        configurations[currentMotion!.id];

    if (existing != null) {
      setState(() {
        mode = existing.mode;

        for (var i = 0; i < 6; i++) {
          _thresholdControllers[i].text = existing.mode.needsThreshold
              ? existing.directionalThresholds[i].toString()
              : existing.mode.defaultThresholdKg.toString();
        }
        _speedController.text = existing.speedFactor.toStringAsFixed(2);

        _setsController.text =
            existing.sets.toString();

        _repsController.text =
            existing.reps.toString();

        _restController.text =
            existing.restSeconds.toString();
      });
    } else {
      setState(() {
        mode = PlaybackMode.passive;

        _setThresholds(mode.defaultThresholdKg);
        _speedController.text = '1.00';

        _setsController.text = '1';
        _repsController.text = '1';
        _restController.text = '0';
      });
    }
  }

  void _setThresholds(double value) {
    for (final c in _thresholdControllers) {
      c.text = value.toString();
    }
  }

  void _changeMode(
    PlaybackMode newMode,
  ) {
    setState(() {
      mode = newMode;

      _setThresholds(newMode.defaultThresholdKg);
    });
  }

  void _removeMotion(SavedMotion motion) {
    final wasCurrent =
        currentMotion?.id == motion.id;

    if (wasCurrent) {
      _saveCurrentConfiguration();
    }

    setState(() {
      selectedMotions.removeWhere(
        (item) => item.id == motion.id,
      );

      configurations.remove(motion.id);

      if (wasCurrent) {
        currentMotion =
            selectedMotions.isEmpty
                ? null
                : selectedMotions.first;
      }

      if (selectedMotions.isEmpty) {
        configurationStarted = false;
      }
    });

    if (currentMotion != null) {
      _loadCurrentConfiguration();
    }
  }

  Future<void> _deleteMotion(
    SavedMotion motion,
  ) async {
    final shouldDelete =
        await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text(
            'Delete Motion?',
          ),
          content: Text(
            'Are you sure you want to delete "${motion.name}"?',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(
                  dialogContext,
                ).pop(false);
              },
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.of(
                  dialogContext,
                ).pop(true);
              },
              style:
                  ElevatedButton.styleFrom(
                backgroundColor:
                    Colors.redAccent,
                foregroundColor:
                    Colors.white,
              ),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (shouldDelete != true) return;

    await MotionStorage.instance.delete(
      motion.id,
    );

    if (!mounted) return;

    await _loadMotions();
  }

  Future<void> _addNewMotion() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const RecordScreen(),
      ),
    );

    await _loadMotions();
  }

  void _resetCurrentConfiguration() {
    if (currentMotion == null) return;

    setState(() {
      mode = PlaybackMode.passive;

      _setThresholds(mode.defaultThresholdKg);
      _speedController.text = '1.00';

      _setsController.text = '1';
      _repsController.text = '1';
      _restController.text = '0';

      configurations.remove(
        currentMotion!.id,
      );
    });
  }

  void _resetAll() {
    setState(() {
      selectedMotions.clear();
      configurations.clear();

      currentMotion = null;

      mode = PlaybackMode.passive;

      _setThresholds(mode.defaultThresholdKg);
      _speedController.text = '1.00';

      _setsController.text = '1';
      _repsController.text = '1';
      _restController.text = '0';

      dropdownOpen = false;
      configurationStarted = false;

      _searchController.clear();
      searchQuery = '';
    });
  }

  void _reviewSequence() {
    if (selectedMotions.isEmpty) {
      return;
    }

    if (currentMotion != null) {
      _saveCurrentConfiguration();
    }

    final configs =
        selectedMotions.map((motion) {
      return configurations[motion.id] ??
          MotionPlaybackConfig(
            motion: motion,
            mode: PlaybackMode.passive,
            thresholdKg: 0,
            sets: 1,
            reps: 1,
            restSeconds: 0,
          );
    }).toList();

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlaybackSummaryScreen(
          configurations: configs,
        ),
      ),
    );
  }

  Widget _buildThresholdGrid() {
    const motors = ['M1', 'M2', 'M3'];
    Widget field(int index, String label) => Expanded(
          child: TextField(
            controller: _thresholdControllers[index],
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: _fieldDecoration(label: label, suffixText: 'kg'),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Force thresholds',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          'Minimum force for ${mode.label.toLowerCase()} mode, per motor and direction.',
          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
        ),
        const SizedBox(height: 12),
        for (var m = 0; m < 3; m++) ...[
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  motors[m],
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              field(m * 2, 'Forward'),
              const SizedBox(width: 10),
              field(m * 2 + 1, 'Backward'),
            ],
          ),
          if (m < 2) const SizedBox(height: 10),
        ],
      ],
    );
  }

  InputDecoration _fieldDecoration({
    required String label,
    IconData? icon,
    String? suffixText,
  }) {
    return InputDecoration(
      labelText: label,
      prefixIcon:
          icon == null ? null : Icon(icon),
      suffixText: suffixText,
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius:
            BorderRadius.circular(14),
        borderSide: BorderSide(
          color: Colors.grey.shade300,
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius:
            BorderRadius.circular(14),
        borderSide: BorderSide(
          color: Colors.grey.shade300,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius:
            BorderRadius.circular(14),
        borderSide: BorderSide(
          color: primaryColor,
          width: 1.5,
        ),
      ),
    );
  }

  Widget _sectionTitle({
    required String title,
    required String subtitle,
  }) {
    return Column(
      crossAxisAlignment:
          CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: const TextStyle(
            fontSize: 13.5,
            color: AppColors.muted,
          ),
        ),
      ],
    );
  }

  Widget _motionIcon() {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        gradient: AppColors.buttonGradient,
        borderRadius:
            BorderRadius.circular(13),
      ),
      child: const Icon(
        Icons.show_chart_rounded,
        color: Colors.white,
      ),
    );
  }

  Widget _buildDropdown() {
    final selectedText =
        selectedMotions.isEmpty
            ? 'Choose Motion'
            : selectedMotions.length == 1
                ? selectedMotions.first.name
                : '${selectedMotions.length} motions selected';

    return Column(
      crossAxisAlignment:
          CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap:
              loading ? null : _toggleDropdown,
          borderRadius:
              BorderRadius.circular(16),
          child: AnimatedContainer(
            duration:
                const Duration(milliseconds: 180),
            padding:
                const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 15,
            ),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius:
                  BorderRadius.circular(16),
              border: Border.all(
                color: dropdownOpen
                    ? primaryColor
                    : Colors.grey.shade300,
                width:
                    dropdownOpen ? 1.6 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black
                      .withOpacity(0.025),
                  blurRadius: 10,
                  offset:
                      const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                _motionIcon(),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment:
                        CrossAxisAlignment.start,
                    children: [
                      Text(
                        selectedText,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight:
                              selectedMotions.isEmpty
                                  ? FontWeight.w500
                                  : FontWeight.w700,
                          color:
                              selectedMotions.isEmpty
                                  ? Colors.grey.shade600
                                  : AppColors.ink,
                        ),
                      ),
                      if (selectedMotions.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          'Select more motions if needed • Configure below',
                          style: TextStyle(
                            fontSize: 11,
                            color:
                                Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                AnimatedRotation(
                  duration:
                      const Duration(
                    milliseconds: 180,
                  ),
                  turns:
                      dropdownOpen ? 0.5 : 0,
                  child: const Icon(
                    Icons.keyboard_arrow_down,
                    size: 28,
                  ),
                ),
              ],
            ),
          ),
        ),

        if (dropdownOpen) ...[
          const SizedBox(height: 10),

          Container(
            constraints:
                const BoxConstraints(
              maxHeight: 520,
            ),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius:
                  BorderRadius.circular(18),
              border: Border.all(
                color: Colors.grey.shade200,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black
                      .withOpacity(0.08),
                  blurRadius: 20,
                  offset:
                      const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              children: [
                Padding(
                  padding:
                      const EdgeInsets.all(12),
                  child: TextField(
                    controller:
                        _searchController,
                    autofocus: true,
                    decoration:
                        _fieldDecoration(
                      label: 'Search Motion',
                      icon: Icons.search,
                    ).copyWith(
                      hintText:
                          'Search motion by name...',
                      labelText: null,
                    ),
                    onChanged: (value) {
                      setState(() {
                        searchQuery = value;
                      });
                    },
                  ),
                ),

                Padding(
                  padding:
                      const EdgeInsets.fromLTRB(
                    16,
                    2,
                    16,
                    8,
                  ),
                  child: Row(
                    children: [
                      Text(
                        'Saved Motions',
                        style: TextStyle(
                          fontWeight:
                              FontWeight.w700,
                          color: Colors
                              .grey.shade700,
                        ),
                      ),
                      const Spacer(),
                      if (selectedMotions.isNotEmpty)
                        Container(
                          padding:
                              const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: primaryColor
                                .withOpacity(0.08),
                            borderRadius:
                                BorderRadius.circular(
                              20,
                            ),
                          ),
                          child: Text(
                            '${selectedMotions.length} selected',
                            style: TextStyle(
                              color: primaryColor,
                              fontSize: 11,
                              fontWeight:
                                  FontWeight.w700,
                            ),
                          ),
                        ),
                      const SizedBox(width: 8),
                      Text(
                        '${motions.length}',
                        style: TextStyle(
                          fontSize: 12,
                          color:
                              Colors.grey.shade500,
                        ),
                      ),
                    ],
                  ),
                ),

                Divider(
                  height: 1,
                  color: Colors.grey.shade200,
                ),

                Expanded(
                  child: filteredMotions.isEmpty
                      ? Center(
                          child: Padding(
                            padding:
                                const EdgeInsets.all(
                              24,
                            ),
                            child: Column(
                              mainAxisSize:
                                  MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons
                                      .motion_photos_off_outlined,
                                  size: 42,
                                  color: Colors
                                      .grey.shade400,
                                ),
                                const SizedBox(
                                  height: 10,
                                ),
                                Text(
                                  'No motions found',
                                  style: TextStyle(
                                    color: Colors
                                        .grey.shade600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          itemCount:
                              filteredMotions.length,
                          separatorBuilder:
                              (_, __) => Divider(
                            height: 1,
                            color:
                                Colors.grey.shade100,
                          ),
                          itemBuilder:
                              (context, index) {
                            final motion =
                                filteredMotions[index];

                            final selected =
                                _isSelected(motion);

                            return InkWell(
                              onTap: () {
                                _toggleMotionSelection(
                                  motion,
                                );
                              },
                              child: Padding(
                                padding:
                                    const EdgeInsets
                                        .symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                child: Row(
                                  children: [
                                    Checkbox(
                                      value: selected,
                                      activeColor:
                                          primaryColor,
                                      shape:
                                          RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius
                                                .circular(
                                          5,
                                        ),
                                      ),
                                      onChanged: (_) {
                                        _toggleMotionSelection(
                                          motion,
                                        );
                                      },
                                    ),

                                    const SizedBox(
                                      width: 5,
                                    ),

                                    _motionIcon(),

                                    const SizedBox(
                                      width: 12,
                                    ),

                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment
                                                .start,
                                        children: [
                                          Text(
                                            motion.name,
                                            style:
                                                const TextStyle(
                                              fontWeight:
                                                  FontWeight
                                                      .w700,
                                            ),
                                          ),
                                          const SizedBox(
                                            height: 3,
                                          ),
                                          Text(
                                            '${motion.sampleCount} samples  •  ${DateFormat('d MMM yyyy').format(motion.createdAt)}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Colors
                                                  .grey
                                                  .shade600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),

                                    IconButton(
                                      icon: const Icon(
                                        Icons.more_vert,
                                      ),
                                      onPressed: () {
                                        _showMotionMenu(
                                          motion,
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),

                Divider(
                  height: 1,
                  color: Colors.grey.shade200,
                ),

                InkWell(
                  onTap: _addNewMotion,
                  child: Padding(
                    padding:
                        const EdgeInsets.all(15),
                    child: Row(
                      children: [
                        Icon(
                          Icons.add_box_outlined,
                          color: primaryColor,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'Add New Motion',
                          style: TextStyle(
                            color: primaryColor,
                            fontWeight:
                                FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  void _showMotionMenu(
    SavedMotion motion,
  ) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (bottomSheetContext) {
        return SafeArea(
          child: Padding(
            padding:
                const EdgeInsets.fromLTRB(
              20,
              0,
              20,
              20,
            ),
            child: Column(
              mainAxisSize:
                  MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(
                    Icons.delete_outline,
                    color: Colors.red,
                  ),
                  title: const Text(
                    'Delete Motion',
                    style: TextStyle(
                      color: Colors.red,
                      fontWeight:
                          FontWeight.w600,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(
                      bottomSheetContext,
                    );

                    _deleteMotion(motion);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildModeCard(
    PlaybackMode playbackMode,
    IconData icon,
    Color color,
  ) {
    final selected =
        mode == playbackMode;

    return Expanded(
      child: InkWell(
        onTap: () {
          _changeMode(playbackMode);
        },
        borderRadius:
            BorderRadius.circular(14),
        child: AnimatedContainer(
          duration:
              const Duration(milliseconds: 150),
          padding:
              const EdgeInsets.symmetric(
            vertical: 13,
            horizontal: 5,
          ),
          decoration: BoxDecoration(
            gradient: selected ? AppColors.buttonGradient : null,
            color: selected ? null : Colors.white,
            borderRadius:
                BorderRadius.circular(AppRadii.md),
            border: Border.all(
              color: selected
                  ? Colors.transparent
                  : AppColors.border,
            ),
            boxShadow: selected ? AppShadows.raised : null,
          ),
          child: Column(
            children: [
              Icon(
                icon,
                color:
                    selected ? Colors.white : color,
                size: 23,
              ),
              const SizedBox(height: 6),
              Text(
                playbackMode.label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight:
                      selected
                          ? FontWeight.w700
                          : FontWeight.w500,
                  color:
                      selected
                          ? Colors.white
                          : AppColors.inkSoft,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConfiguration() {
    if (currentMotion == null) {
      return const SizedBox();
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius:
            BorderRadius.circular(20),
        border: Border.all(
          color: Colors.grey.shade200,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black
                .withOpacity(0.025),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _motionIcon(),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment.start,
                  children: [
                    Text(
                      currentMotion!.name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight:
                            FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${currentMotion!.sampleCount} samples  •  ${DateFormat('d MMM yyyy • h:mm a').format(currentMotion!.createdAt)}',
                      style: TextStyle(
                        fontSize: 12,
                        color:
                            Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip:
                    'Remove from sequence',
                icon: const Icon(
                  Icons.delete_outline,
                  color: Colors.redAccent,
                ),
                onPressed: () {
                  _removeMotion(
                    currentMotion!,
                  );
                },
              ),
            ],
          ),

          const SizedBox(height: 22),

          const Text(
            'Mode',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),

          const SizedBox(height: 10),

          Row(
            children: [
              _buildModeCard(
                PlaybackMode.passive,
                Icons.eco_outlined,
                Colors.green,
              ),
              const SizedBox(width: 7),
              _buildModeCard(
                PlaybackMode.assistive,
                Icons.volunteer_activism_outlined,
                Colors.blue,
              ),
              const SizedBox(width: 7),
              _buildModeCard(
                PlaybackMode.resistive,
                Icons.shield_outlined,
                Colors.orange,
              ),
              const SizedBox(width: 7),
              _buildModeCard(
                PlaybackMode.triggered,
                Icons.track_changes_outlined,
                Colors.deepPurple,
              ),
            ],
          ),

          if (mode.needsThreshold) ...[
            const SizedBox(height: 20),
            _buildThresholdGrid(),
          ],

          const SizedBox(height: 16),

          TextField(
            controller: _speedController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: _fieldDecoration(
              label: 'Speed factor (0.5 – 2.0)',
              icon: Icons.speed_rounded,
              suffixText: 'x',
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '1.00 is normal speed. Lower is slower, higher is faster.',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),

          const SizedBox(height: 22),

          const Text(
            'Exercise Settings',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),

          const SizedBox(height: 12),

          Row(
            children: [
              Expanded(
                child: TextField(
                  controller:
                      _setsController,
                  keyboardType:
                      TextInputType.number,
                  decoration:
                      _fieldDecoration(
                    label: 'Sets',
                    icon:
                        Icons.format_list_numbered,
                  ),
                ),
              ),

              const SizedBox(width: 10),

              Expanded(
                child: TextField(
                  controller:
                      _repsController,
                  keyboardType:
                      TextInputType.number,
                  decoration:
                      _fieldDecoration(
                    label: 'Repetitions',
                    icon:
                        Icons.repeat,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          TextField(
            controller: _restController,
            keyboardType:
                TextInputType.number,
            decoration:
                _fieldDecoration(
              label:
                  'Rest Between Sets',
              icon: Icons.timer_outlined,
              suffixText: 'sec',
            ),
          ),

          const SizedBox(height: 8),

          Text(
            'This rest time is applied after each set of this motion.',
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey.shade600,
            ),
          ),

          const SizedBox(height: 20),

          SizedBox(
            width: double.infinity,
            height: 48,
            child: OutlinedButton.icon(
              onPressed:
                  _resetCurrentConfiguration,
              icon: const Icon(
                Icons.refresh,
              ),
              label: const Text(
                'RESET THIS CONFIGURATION',
              ),
              style:
                  OutlinedButton.styleFrom(
                foregroundColor:
                    primaryColor,
                side: BorderSide(
                  color: primaryColor,
                ),
                shape:
                    RoundedRectangleBorder(
                  borderRadius:
                      BorderRadius.circular(
                    14,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedSequence() {
    if (selectedMotions.isEmpty) {
      return Container(
        width: double.infinity,
        padding:
            const EdgeInsets.symmetric(
          vertical: 30,
          horizontal: 20,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius:
              BorderRadius.circular(18),
          border: Border.all(
            color: Colors.grey.shade200,
          ),
        ),
        child: Column(
          children: [
            Icon(
              Icons.playlist_add_outlined,
              size: 42,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 10),
            Text(
              'No motions selected',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color:
                    Colors.grey.shade700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Choose one or more motions above. Configuration will appear automatically.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color:
                    Colors.grey.shade600,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius:
            BorderRadius.circular(18),
        border: Border.all(
          color: Colors.grey.shade200,
        ),
      ),
      child: Column(
        children: List.generate(
          selectedMotions.length,
          (index) {
            final motion =
                selectedMotions[index];

            final active =
                currentMotion?.id == motion.id;

            final config =
                configurations[motion.id];

            return Column(
              children: [
                InkWell(
                  onTap: () {
                    _selectMotionForConfiguration(
                      motion,
                    );
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: active
                          ? primaryColor.withOpacity(
                              0.05,
                            )
                          : Colors.transparent,
                      borderRadius:
                          BorderRadius.circular(
                        index == 0
                            ? 18
                            : 0,
                      ),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 16,
                          backgroundColor:
                              active
                                  ? primaryColor
                                  : Colors.grey.shade200,
                          foregroundColor:
                              active
                                  ? Colors.white
                                  : Colors.grey.shade700,
                          child: Text(
                            '${index + 1}',
                            style: const TextStyle(
                              fontWeight:
                                  FontWeight.w800,
                            ),
                          ),
                        ),

                        const SizedBox(
                          width: 12,
                        ),

                        _motionIcon(),

                        const SizedBox(
                          width: 12,
                        ),

                        Expanded(
                          child: Column(
                            crossAxisAlignment:
                                CrossAxisAlignment
                                    .start,
                            children: [
                              Text(
                                motion.name,
                                style:
                                    const TextStyle(
                                  fontWeight:
                                      FontWeight.w700,
                                ),
                              ),

                              const SizedBox(
                                height: 4,
                              ),

                              Text(
                                config == null
                                    ? 'Tap to configure'
                                    : '${config.mode.label}  •  ${config.sets} sets  •  ${config.reps} reps  •  ${config.restSeconds}s rest',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors
                                      .grey.shade600,
                                ),
                              ),
                            ],
                          ),
                        ),

                        Icon(
                          active
                              ? Icons.edit_rounded
                              : Icons
                                  .chevron_right_rounded,
                          color: active
                              ? primaryColor
                              : Colors.grey.shade500,
                        ),

                        IconButton(
                          icon: const Icon(
                            Icons.close,
                            color: Colors.redAccent,
                          ),
                          onPressed: () {
                            _removeMotion(
                              motion,
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),

                if (index !=
                    selectedMotions.length -
                        1)
                  Divider(
                    height: 1,
                    color:
                        Colors.grey.shade200,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor:
          AppColors.background,

      appBar: AppBar(flexibleSpace: const AppBarGradient(), 
        
        surfaceTintColor:
            Colors.transparent,
        elevation: 0,

        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back,
            color: AppColors.ink,
          ),
          onPressed: () {
            Navigator.of(context).pop();
          },
        ),

        title: const Column(
          crossAxisAlignment:
              CrossAxisAlignment.start,
          children: [
            Text(
              'Play Motion',
              style: TextStyle(
                color: AppColors.ink,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              'Select, configure and play your motions',
              style: TextStyle(
                fontSize: 11,
                color: AppColors.muted,
                fontWeight:
                    FontWeight.normal,
              ),
            ),
          ],
        ),

        actions: [
          IconButton(
            tooltip: 'Reset All',
            icon: const Icon(
              Icons.refresh_rounded,
            ),
            onPressed:
                selectedMotions.isEmpty
                    ? null
                    : _resetAll,
          ),
        ],
      ),

      body: Column(
        children: [
          Expanded(
            child: loading
                ? const Center(
                    child:
                        CircularProgressIndicator(),
                  )
                : SingleChildScrollView(
                    padding:
                        const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment:
                          CrossAxisAlignment
                              .stretch,
                      children: [
                        _sectionTitle(
                          title:
                              'Select Motion',
                          subtitle:
                              'Choose all the motions required for this therapy session.',
                        ),

                        const SizedBox(
                          height: 14,
                        ),

                        _buildDropdown(),

                        const SizedBox(
                          height: 28,
                        ),

                        // Configuration automatically appears
                        // after selecting the first motion.
                        if (selectedMotions.isNotEmpty &&
                            currentMotion != null) ...[
                          _sectionTitle(
                            title:
                                'Configure Motion',
                            subtitle:
                                'Select each motion below and configure it individually.',
                          ),

                          const SizedBox(
                            height: 14,
                          ),

                          _buildConfiguration(),

                          const SizedBox(
                            height: 28,
                          ),
                        ],

                        _sectionTitle(
                          title:
                              'Selected Sequence',
                          subtitle:
                              selectedMotions.isEmpty
                                  ? 'No motions selected yet.'
                                  : '${selectedMotions.length} motion${selectedMotions.length == 1 ? '' : 's'} selected. Tap a motion to configure it.',
                        ),

                        const SizedBox(
                          height: 14,
                        ),

                        _buildSelectedSequence(),

                        const SizedBox(
                          height: 20,
                        ),

                        if (selectedMotions.isNotEmpty)
                          Row(
                            children: [
                              Expanded(
                                child:
                                    OutlinedButton.icon(
                                  onPressed:
                                      _resetAll,
                                  icon: const Icon(
                                    Icons.refresh,
                                  ),
                                  label: const Text(
                                    'RESET ALL',
                                  ),
                                  style:
                                      OutlinedButton
                                          .styleFrom(
                                    minimumSize:
                                        const Size(
                                      0,
                                      54,
                                    ),
                                    side:
                                        BorderSide(
                                      color:
                                          primaryColor,
                                    ),
                                    foregroundColor:
                                        primaryColor,
                                    shape:
                                        RoundedRectangleBorder(
                                      borderRadius:
                                          BorderRadius
                                              .circular(
                                        15,
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                              const SizedBox(
                                width: 12,
                              ),

                              Expanded(
                                flex: 2,
                                child:
                                    ElevatedButton.icon(
                                  onPressed:
                                      _reviewSequence,
                                  icon: const Icon(
                                    Icons.arrow_forward,
                                  ),
                                  label: const Text(
                                    'REVIEW SEQUENCE',
                                  ),
                                  style:
                                      ElevatedButton
                                          .styleFrom(
                                    minimumSize:
                                        const Size(
                                      0,
                                      54,
                                    ),
                                    backgroundColor:
                                        primaryColor,
                                    foregroundColor:
                                        Colors.white,
                                    shape:
                                        RoundedRectangleBorder(
                                      borderRadius:
                                          BorderRadius
                                              .circular(
                                        15,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),

                        const SizedBox(
                          height: 20,
                        ),
                      ],
                    ),
                  ),
          ),

          const DeviceStatusBar(),
        ],
      ),
    );
  }
}