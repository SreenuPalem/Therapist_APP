import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/strength_test_result.dart';

/// Stores strength test results as one JSON file per result in the app
/// documents folder, alongside the motions folder.
class TestResultStorage {
  TestResultStorage._();
  static final TestResultStorage instance = TestResultStorage._();

  Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/test_results');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> save(StrengthTestResult result) async {
    final dir = await _dir();
    await File('${dir.path}/${result.id}.json')
        .writeAsString(jsonEncode(result.toJson()));
  }

  Future<List<StrengthTestResult>> listAll() async {
    final dir = await _dir();
    final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json'));
    final results = <StrengthTestResult>[];
    for (final f in files) {
      try {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        results.add(StrengthTestResult.fromJson(j));
      } catch (_) {
        // Skip corrupted/unreadable result files.
      }
    }
    results.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return results;
  }

  /// Results for one patient, newest first.
  Future<List<StrengthTestResult>> listForPatient(String patientId) async {
    final all = await listAll();
    return all.where((r) => r.patientId == patientId).toList();
  }

  Future<void> delete(String id) async {
    final dir = await _dir();
    final file = File('${dir.path}/$id.json');
    if (await file.exists()) await file.delete();
  }

  Future<void> deleteForPatient(String patientId) async {
    for (final r in await listForPatient(patientId)) {
      await delete(r.id);
    }
  }

  Future<void> clearAll() async {
    final dir = await _dir();
    for (final f in dir.listSync()) {
      if (f is File) await f.delete();
    }
  }
}
