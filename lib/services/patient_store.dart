import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Patient {
  final String id;
  final String name;
  final String age;
  final String gender;
  final String phone;

  Patient({
    required this.id,
    required this.name,
    required this.age,
    required this.gender,
    required this.phone,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'age': age,
      'gender': gender,
      'phone': phone,
    };
  }

  factory Patient.fromJson(Map<String, dynamic> json) {
    return Patient(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      age: json['age']?.toString() ?? '',
      gender: json['gender']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
    );
  }
}

class PatientStore {
  PatientStore._();

  static final PatientStore instance = PatientStore._();

  static const String _storageKey = 'bloomrehab_patients';

  final ValueNotifier<List<Patient>> patients =
      ValueNotifier<List<Patient>>([]);

  bool _initialized = false;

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

  Future<void> deletePatient(String id) async {
    patients.value = patients.value
        .where((patient) => patient.id != id)
        .toList();

    await _savePatients();
  }

  Future<void> updatePatient(Patient updatedPatient) async {
    patients.value = patients.value.map((patient) {
      if (patient.id == updatedPatient.id) {
        return updatedPatient;
      }

      return patient;
    }).toList();

    await _savePatients();
  }

  Future<void> clearAllPatients() async {
    patients.value = [];

    final prefs = await SharedPreferences.getInstance();

    await prefs.remove(_storageKey);
  }
}