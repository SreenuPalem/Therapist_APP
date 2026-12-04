import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'motion_storage.dart';
import 'session_log.dart';
import 'test_result_storage.dart';

class Patient {
  final String id;
  final String name;
  final String age;
  final String gender;
  final String phone;

  /// Clinical profile, all optional so older saved patients still load.
  final String condition;
  final String affectedSide;
  final String phase;
  final String goals;
  final String notes;
  final bool favourite;
  final DateTime? createdAt;
  final DateTime? lastSessionAt;

  Patient({
    required this.id,
    required this.name,
    required this.age,
    required this.gender,
    required this.phone,
    this.condition = '',
    this.affectedSide = '',
    this.phase = '',
    this.goals = '',
    this.notes = '',
    this.favourite = false,
    this.createdAt,
    this.lastSessionAt,
  });

  /// Short, readable patient code shown in lists, e.g. PT-4821.
  String get code {
    final digits = id.replaceAll(RegExp(r'[^0-9]'), '');
    final tail = digits.length >= 4 ? digits.substring(digits.length - 4) : (digits.isEmpty ? id : digits);
    return 'PT-$tail';
  }

  Patient copyWith({
    String? name,
    String? age,
    String? gender,
    String? phone,
    String? condition,
    String? affectedSide,
    String? phase,
    String? goals,
    String? notes,
    bool? favourite,
    DateTime? lastSessionAt,
  }) {
    return Patient(
      id: id,
      name: name ?? this.name,
      age: age ?? this.age,
      gender: gender ?? this.gender,
      phone: phone ?? this.phone,
      condition: condition ?? this.condition,
      affectedSide: affectedSide ?? this.affectedSide,
      phase: phase ?? this.phase,
      goals: goals ?? this.goals,
      notes: notes ?? this.notes,
      favourite: favourite ?? this.favourite,
      createdAt: createdAt,
      lastSessionAt: lastSessionAt ?? this.lastSessionAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'age': age,
      'gender': gender,
      'phone': phone,
      'condition': condition,
      'affectedSide': affectedSide,
      'phase': phase,
      'goals': goals,
      'notes': notes,
      'favourite': favourite,
      if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
      if (lastSessionAt != null) 'lastSessionAt': lastSessionAt!.toIso8601String(),
    };
  }

  factory Patient.fromJson(Map<String, dynamic> json) {
    DateTime? date(Object? v) => v == null ? null : DateTime.tryParse(v.toString());
    return Patient(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      age: json['age']?.toString() ?? '',
      gender: json['gender']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
      condition: json['condition']?.toString() ?? '',
      affectedSide: json['affectedSide']?.toString() ?? '',
      phase: json['phase']?.toString() ?? '',
      goals: json['goals']?.toString() ?? '',
      notes: json['notes']?.toString() ?? '',
      favourite: json['favourite'] == true,
      createdAt: date(json['createdAt']),
      lastSessionAt: date(json['lastSessionAt']),
    );
  }
}

class PatientStore {
  PatientStore._();

  static final PatientStore instance = PatientStore._();

  static const String _storageKey = 'bloomrehab_patients';

  final ValueNotifier<List<Patient>> patients =
      ValueNotifier<List<Patient>>([]);

  /// The patient the therapist is currently treating. Set when the
  /// therapist picks a patient and continues; new motions and strength
  /// test results are tagged with this patient's id.
  final ValueNotifier<Patient?> activePatient = ValueNotifier<Patient?>(null);

  bool _initialized = false;

  void setActivePatient(Patient? patient) {
    activePatient.value = patient;
  }

  Patient? findById(String? id) {
    if (id == null) return null;
    for (final p in patients.value) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Call this once when the app starts.
  Future<void> initialize() async {
    if (_initialized) return;

    final prefs = await SharedPreferences.getInstance();

    final savedData = prefs.getString(_storageKey);

    if (savedData != null && savedData.isNotEmpty) {
      try {
        final decodedData = jsonDecode(savedData);

        if (decodedData is List) {
          patients.value = decodedData.map((item) {
            return Patient.fromJson(
              Map<String, dynamic>.from(item as Map),
            );
          }).toList();
        }
      } catch (_) {
        patients.value = [];
      }
    } else {
      patients.value = [];
    }

    _initialized = true;
  }

  Future<void> _savePatients() async {
    final prefs = await SharedPreferences.getInstance();

    final patientList = patients.value
        .map((patient) => patient.toJson())
        .toList();

    await prefs.setString(
      _storageKey,
      jsonEncode(patientList),
    );
  }

  Future<void> addPatient(Patient patient) async {
    patients.value = [
      ...patients.value,
      patient,
    ];

    await _savePatients();
  }

  /// Deletes the patient and their strength test results. Motions the
  /// patient recorded are kept but unlinked, since they may be reused as
  /// exercises for other patients.
  Future<void> deletePatient(String id) async {
    patients.value = patients.value
        .where((patient) => patient.id != id)
        .toList();

    if (activePatient.value?.id == id) activePatient.value = null;

    await _savePatients();
    await TestResultStorage.instance.deleteForPatient(id);
    await SessionLogStorage.instance.deleteForPatient(id);
    await MotionStorage.instance.unlinkPatient(id);
  }

  Future<void> updatePatient(Patient updatedPatient) async {
    patients.value = patients.value.map((patient) {
      if (patient.id == updatedPatient.id) {
        return updatedPatient;
      }

      return patient;
    }).toList();
    if (activePatient.value?.id == updatedPatient.id) activePatient.value = updatedPatient;

    await _savePatients();
  }

  Future<void> clearAllPatients() async {
    patients.value = [];
    activePatient.value = null;

    final prefs = await SharedPreferences.getInstance();

    await prefs.remove(_storageKey);
  }
}