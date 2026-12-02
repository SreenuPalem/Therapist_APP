import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/motion.dart';

/// Stores motions as one JSON file per motion in the app documents folder.
class MotionStorage {
  MotionStorage._();
  static final MotionStorage instance = MotionStorage._();

  Future<Directory> _motionsDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/motions');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<SavedMotion> save(
    String name,
    List<MotionSample> samples, {
    String? patientId,
  }) async {
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    final motion = SavedMotion(
      id: id,
      name: name,
      createdAt: DateTime.now(),
      samples: samples,
      patientId: patientId,
    );
    final dir = await _motionsDir();
    await File('${dir.path}/$id.json').writeAsString(jsonEncode(motion.toJson()));
    return motion;
  }

  Future<List<SavedMotion>> listAll() async {
    final dir = await _motionsDir();
    final entries = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json'));
    final motions = <SavedMotion>[];
    for (final f in entries) {
      try {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        motions.add(SavedMotion.fromJson(j));
      } catch (_) {
        // Skip corrupted/unreadable motion files.
      }
    }
    motions.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return motions;
  }

  /// Motions recorded for one patient, newest first.
  Future<List<SavedMotion>> listForPatient(String patientId) async {
    final all = await listAll();
    return all.where((m) => m.patientId == patientId).toList();
  }

  /// Removes the patient link from every motion recorded for [patientId].
  Future<void> unlinkPatient(String patientId) async {
    final dir = await _motionsDir();
    final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json'));
    for (final f in files) {
      try {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        if (j['patientId'] == patientId) {
          j.remove('patientId');
          await f.writeAsString(jsonEncode(j));
        }
      } catch (_) {
        // Skip corrupted/unreadable motion files.
      }
    }
  }

  Future<void> delete(String id) async {
    final dir = await _motionsDir();
    final file = File('${dir.path}/$id.json');
    if (await file.exists()) await file.delete();
  }

  Future<void> rename(String id, String newName) async {
    final dir = await _motionsDir();
    final file = File('${dir.path}/$id.json');
    if (!await file.exists()) return;
    final j = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    j['name'] = newName;
    await file.writeAsString(jsonEncode(j));
  }

  Future<void> clearAll() async {
    final dir = await _motionsDir();
    if (await dir.exists()) {
      for (final f in dir.listSync()) {
        if (f is File) await f.delete();
      }
    }
  }
}
