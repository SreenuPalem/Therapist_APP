import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class TherapistAccount {
  final String name;
  final String mobile;
  final String email;
  final String password;
  final String clinic;
  final String license;
  final String specialization;

  const TherapistAccount({
    required this.name,
    required this.mobile,
    required this.email,
    required this.password,
    required this.clinic,
    required this.license,
    required this.specialization,
  });

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'mobile': mobile,
      'email': email,
      'password': password,
      'clinic': clinic,
      'license': license,
      'specialization': specialization,
    };
  }

  factory TherapistAccount.fromJson(Map<String, dynamic> json) {
    return TherapistAccount(
      name: json['name']?.toString() ?? '',
      mobile: json['mobile']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      password: json['password']?.toString() ?? '',
      clinic: json['clinic']?.toString() ?? '',
      license: json['license']?.toString() ?? '',
      specialization: json['specialization']?.toString() ?? 'Physiotherapy',
    );
  }
}

class TherapistStorage {
  static const String _accountsKey = 'therapist_accounts';

  static String _cleanMobile(String mobile) {
    return mobile.replaceAll(RegExp(r'[^0-9+]'), '');
  }

  static Future<List<TherapistAccount>> getAccounts() async {
    final prefs = await SharedPreferences.getInstance();

    final data = prefs.getString(_accountsKey);

    if (data == null || data.isEmpty) {
      return [];
    }

    try {
      final List<dynamic> decoded = jsonDecode(data);

      return decoded
          .map(
            (item) => TherapistAccount.fromJson(
              Map<String, dynamic>.from(item),
            ),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<bool> register(
    TherapistAccount account,
  ) async {
    final accounts = await getAccounts();

    final cleanedMobile = _cleanMobile(account.mobile);

    final alreadyExists = accounts.any(
      (item) =>
          _cleanMobile(item.mobile) == cleanedMobile,
    );

    if (alreadyExists) {
      return false;
    }

    accounts.add(account);

    final prefs = await SharedPreferences.getInstance();

    final encoded = jsonEncode(
      accounts.map((account) => account.toJson()).toList(),
    );

    await prefs.setString(_accountsKey, encoded);

    return true;
  }

  static Future<TherapistAccount?> login({
    required String mobile,
    required String password,
  }) async {
    final accounts = await getAccounts();

    final cleanedMobile = _cleanMobile(mobile);

    for (final account in accounts) {
      final mobileMatches =
          _cleanMobile(account.mobile) == cleanedMobile;

      final passwordMatches =
          account.password == password;

      if (mobileMatches && passwordMatches) {
        return account;
      }
    }

    return null;
  }
}