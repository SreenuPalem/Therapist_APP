import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/motion.dart';
import '../services/ble_link.dart';
import '../services/motion_storage.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import '../widgets/device_status_bar.dart';
import '../widgets/motion_session_ui.dart';
import 'play_motion_configure_screen.dart';
import 'playing_motion_screen.dart';
import 'record_screen.dart';

/// Play Motion on one page: pick motions from the library, configure each
/// one inline, set the rest between motions, reorder, and start.
///
/// This replaces the old select → configure → review pages.
class PlayMotionListScreen extends StatefulWidget {
  const PlayMotionListScreen({super.key});

  @override
  State<PlayMotionListScreen> createState() => _PlayMotionListScreenState();
}

class _SessionEntry {
  final Key key;
  final SavedMotion motion;
  final MotionSettings settings;

  _SessionEntry(this.motion, this.settings) : key = UniqueKey();
}

class _PlayMotionListScreenState extends State<PlayMotionListScreen> {
  final _searchController = TextEditingController();

  List<SavedMotion> _motions = [];
  final List<_SessionEntry> _session = [];
  Key? _expanded;
  bool _loading = true;
  String _search = '';
  bool _libraryOpenOnPhone = true;

  @override
  void initState() {
    super.initState();
    _loadMotions();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadMotions() async {
    setState(() => _loading = true);
    final all = await MotionStorage.instance.listAll();
    if (!mounted) return;
    setState(() {
      _motions = all;
      _session.removeWhere((e) => !all.any((m) => m.id == e.motion.id));
      if (_expanded != null && !_session.any((e) => e.key == _expanded)) {
        _expanded = _session.isEmpty ? null : _session.last.key;
      }
      _loading = false;
    });
  }

  List<SavedMotion> get _filtered {
    final q = _search.trim().toLowerCase();
    if (q.isEmpty) return _motions;
    return _motions.where((m) => m.name.toLowerCase().contains(q)).toList();
  }

  int _countInSession(SavedMotion m) =>
      _session.where((e) => e.motion.id == m.id).length;

  void _add(SavedMotion motion) {
    setState(() {
      // A new motion starts from the previous motion's settings, so building
      // a session of similar exercises needs fewer taps.
      final settings = _session.isEmpty
          ? MotionSettings()
          : (_session.last.settings.copy()..restAfterSeconds = _session.last.settings.restAfterSeconds);
      final entry = _SessionEntry(motion, settings);
      _session.add(entry);
      _expanded = entry.key;
    });
  }

  void _remove(_SessionEntry e) {
    setState(() {
      _session.remove(e);
      if (_expanded == e.key) _expanded = null;
    });
  }

  void _applyToAll(_SessionEntry source) {
    setState(() {
      for (final e in _session) {
        if (!identical(e, source)) e.settings.applyFrom(source.settings);
      }
    });
    _snack('Settings copied to all ${_session.length} motions.');
  }

  void _clearSession() {
    setState(() {
      _session.clear();
      _expanded = null;
    });
  }

  Future<void> _deleteMotion(SavedMotion motion) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete motion?'),
        content: Text('Are you sure you want to delete "${motion.name}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await MotionStorage.instance.delete(motion.id);
    if (!mounted) return;
    await _loadMotions();
  }

  Future<void> _recordNew() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const RecordScreen()),
    );
    await _loadMotions();
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void _start() {
    if (_session.isEmpty) return;
    for (var i = 0; i < _session.length; i++) {
      final err = _session[i].settings.validate();
      if (err != null) {
        setState(() => _expanded = _session[i].key);
        _snack('Motion ${i + 1}: $err');
        return;
      }
    }
    if (!BleLink.instance.isConnected) {
      _snack('Please connect to the device first.');
      return;
    }

    final configs = <MotionPlaybackConfig>[];
    for (var i = 0; i < _session.length; i++) {
      final e = _session[i];
      final s = e.settings;
      configs.add(MotionPlaybackConfig(
        motion: e.motion,
        mode: s.mode,
        thresholdKg: s.mode.needsThreshold ? s.thresholds.first : 0,
        directionalThresholds:
            s.mode.needsThreshold ? List<double>.of(s.thresholds) : const [1, 1, 1, 1, 1, 1],
        speedFactor: s.speed,
        sets: s.sets,
        reps: s.reps,
        restSeconds: s.setRestSeconds,
        restAfterMotionSeconds: i < _session.length - 1 ? s.restAfterSeconds : 0,
      ));
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayingMotionScreen(
          configurations: configs,
          restBetweenMotions: 0,
        ),
      ),
    );
  }

  int get _totalReps =>
      _session.fold(0, (sum, e) => sum + e.settings.sets * e.settings.reps);

  int get _totalRest {
    var t = 0;
    for (var i = 0; i < _session.length; i++) {
      t += _session[i].settings.setRestTotal;
      if (i < _session.length - 1) t += _session[i].settings.restAfterSeconds;
    }
    return t;
  }

  // ---------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    final connected = BleLink.instance.isConnected;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        flexibleSpace: const AppBarGradient(),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.ink),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Play Motion',
                style: TextStyle(color: AppColors.ink, fontWeight: FontWeight.w700)),
            Text(
              'Build the session, configure each motion and start — all on one page',
              style: TextStyle(fontSize: 11.5, color: AppColors.muted, fontWeight: FontWeight.normal),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Center(
              child: StatusPill(
                label: connected ? 'Connected' : 'Disconnected',
                color: connected ? AppColors.success : AppColors.danger,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : LayoutBuilder(builder: (context, c) {
                    final wide = c.maxWidth >= 900;
                    if (wide) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: c.maxWidth >= 1200 ? 380 : 330,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(18, 18, 0, 18),
                              child: _libraryPanel(scrollable: true),
                            ),
                          ),
                          Expanded(
                            child: ListView(
                              padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
                              children: _sessionChildren(),
                            ),
                          ),
                        ],
                      );
                    }
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                      children: [
                        _libraryPanel(scrollable: false),
                        const SizedBox(height: 18),
                        ..._sessionChildren(),
                      ],
                    );
                  }),
          ),
          SessionActionBar(
            motionCount: _session.length,
            totalReps: _totalReps,
            totalRestSeconds: _totalRest,
            onStart: _session.isEmpty ? null : _start,
          ),
          const DeviceStatusBar(),
        ],
      ),
    );
  }

  // Left: motion library ------------------------------------------------

  Widget _libraryPanel({required bool scrollable}) {
    final items = _filtered;
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 10, 8),
      child: Row(
        children: [
          const IconBadge(icon: Icons.video_library_outlined, color: AppColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Motion Library',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: AppColors.ink)),
                Text('${_motions.length} recorded • tap to add',
                    style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
              ],
            ),
          ),
          if (!scrollable)
            IconButton(
              onPressed: () => setState(() => _libraryOpenOnPhone = !_libraryOpenOnPhone),
              icon: Icon(_libraryOpenOnPhone ? Icons.expand_less : Icons.expand_more),
            ),
        ],
      ),
    );

    final search = Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: TextField(
        controller: _searchController,
        onChanged: (v) => setState(() => _search = v),
        decoration: InputDecoration(
          hintText: 'Search motions',
          prefixIcon: const Icon(Icons.search_rounded),
          isDense: true,
          filled: true,
          fillColor: AppColors.surfaceMuted,
          suffixIcon: _search.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => setState(() {
                    _searchController.clear();
                    _search = '';
                  }),
                ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadii.md),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );

    final record = Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
      child: OutlinedButton.icon(
        onPressed: _recordNew,
        icon: const Icon(Icons.fiber_manual_record_rounded, color: AppColors.danger, size: 18),
        label: const Text('Record new motion'),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(46),
          foregroundColor: AppColors.ink,
          side: const BorderSide(color: AppColors.border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
        ),
      ),
    );

    Widget list;
    if (items.isEmpty) {
      list = Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const Icon(Icons.inbox_outlined, size: 40, color: AppColors.faint),
            const SizedBox(height: 8),
            Text(
              _motions.isEmpty ? 'No recorded motions yet' : 'No motions match your search',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      );
    } else {
      list = ListView.separated(
        shrinkWrap: !scrollable,
        physics: scrollable ? null : const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 4),
        itemBuilder: (_, i) => _libraryRow(items[i]),
      );
    }

    final open = scrollable || _libraryOpenOnPhone;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: AppColors.border),
        boxShadow: AppShadows.card,
      ),
      child: Column(
        mainAxisSize: scrollable ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          if (open) ...[
            search,
            if (scrollable) Expanded(child: list) else list,
            const Divider(height: 1, color: AppColors.divider),
            record,
          ],
        ],
      ),
    );
  }

  Widget _libraryRow(SavedMotion m) {
    final count = _countInSession(m);
    return Material(
      color: count > 0 ? AppColors.primarySoft.withOpacity(0.6) : Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadii.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.md),
        onTap: () => _add(m),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 2, 8),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: AppColors.buttonGradient,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.show_chart_rounded, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(m.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
                    const SizedBox(height: 2),
                    Text(
                      '${m.sampleCount} samples • ${DateFormat('d MMM, h:mm a').format(m.createdAt)}',
                      style: const TextStyle(fontSize: 11, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              if (count > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                  child: Text(count == 1 ? 'Added' : 'Added ×$count',
                      style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700)),
                ),
              IconButton(
                tooltip: 'Add to session',
                onPressed: () => _add(m),
                icon: const Icon(Icons.add_circle_rounded, color: AppColors.primary),
              ),
              PopupMenuButton<String>(
                tooltip: 'More',
                icon: const Icon(Icons.more_vert_rounded, color: AppColors.muted, size: 20),
                onSelected: (v) {
                  if (v == 'delete') _deleteMotion(m);
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'delete',
                    child: Row(children: [
                      Icon(Icons.delete_outline, color: AppColors.danger),
                      SizedBox(width: 8),
                      Text('Delete motion'),
                    ]),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Right: session ----------------------------------------------------------

  List<Widget> _sessionChildren() {
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Session plan',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppColors.ink, letterSpacing: -0.4)),
                SizedBox(height: 2),
                Text('Motions play from top to bottom. Tap a motion to configure it, drag the handle on the right to reorder.',
                    style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
              ],
            ),
          ),
          if (_session.isNotEmpty)
            TextButton.icon(
              onPressed: _clearSession,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Clear'),
            ),
        ],
      ),
      const SizedBox(height: 14),
      if (_session.isEmpty) _emptySession() else _sessionList(),
    ];
  }

  Widget _emptySession() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: AppColors.border),
      ),
      child: const Column(
        children: [
          IconBadge(icon: Icons.playlist_add_rounded, color: AppColors.primary, size: 64),
          SizedBox(height: 14),
          Text('No motions in this session yet',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: AppColors.ink)),
          SizedBox(height: 6),
          Text(
            'Tap motions in the library to add them as Motion 1, Motion 2 and so on.\n'
            'You can add the same motion more than once.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted, height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _sessionList() {
    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: _session.length,
      onReorder: (oldIndex, newIndex) {
        setState(() {
          if (newIndex > oldIndex) newIndex--;
          final e = _session.removeAt(oldIndex);
          _session.insert(newIndex, e);
        });
      },
      itemBuilder: (context, i) {
        final e = _session[i];
        return Column(
          key: e.key,
          children: [
            SessionMotionTile(
              index: i,
              name: e.motion.name,
              detail: '${e.motion.sampleCount} samples',
              settings: e.settings,
              expanded: _expanded == e.key,
              onToggle: () => setState(() => _expanded = _expanded == e.key ? null : e.key),
              onRemove: () => _remove(e),
              onChanged: () => setState(() {}),
              onApplyToAll: _session.length > 1 ? () => _applyToAll(e) : null,
              dragHandle: ReorderableDragStartListener(
                index: i,
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(Icons.drag_indicator_rounded, color: AppColors.faint),
                ),
              ),
            ),
            if (i < _session.length - 1)
              RestBetweenConnector(
                seconds: e.settings.restAfterSeconds,
                onChanged: (v) => setState(() => e.settings.restAfterSeconds = v),
              )
            else
              const SizedBox(height: 8),
          ],
        );
      },
    );
  }
}
