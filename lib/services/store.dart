import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/models.dart';
import '../core/ovpn.dart';

/// Tiny wrapper around SharedPreferences. Everything stays on the device.
class Store {
  final SharedPreferences _p;
  Store._(this._p);

  static Future<Store> open() async =>
      Store._(await SharedPreferences.getInstance());

  static const _kServers = 'servers_v1';
  static const _kSubs = 'subs_v1';
  static const _kSelected = 'selected_v1';
  static const _kSettings = 'settings_v1';
  static const _kOvpn = 'ovpn_v1';

  List<ServerProfile> loadServers() {
    final raw = _p.getString(_kServers);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map(
            (e) => ServerProfile.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveServers(List<ServerProfile> servers) => _p.setString(
    _kServers,
    jsonEncode(servers.map((s) => s.toJson()).toList()),
  );

  List<OvpnProfile> loadOvpn() {
    final raw = _p.getString(_kOvpn);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map(
            (e) => OvpnProfile.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveOvpn(List<OvpnProfile> list) =>
      _p.setString(_kOvpn, jsonEncode(list.map((s) => s.toJson()).toList()));

  List<Subscription> loadSubs() {
    final raw = _p.getString(_kSubs);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map(
            (e) => Subscription.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveSubs(List<Subscription> subs) =>
      _p.setString(_kSubs, jsonEncode(subs.map((s) => s.toJson()).toList()));

  String? get selectedId => _p.getString(_kSelected);

  Future<void> saveSelected(String? id) =>
      id == null ? _p.remove(_kSelected) : _p.setString(_kSelected, id);

  AppSettings loadSettings() {
    final raw = _p.getString(_kSettings);
    if (raw == null || raw.isEmpty) return const AppSettings();
    try {
      return AppSettings.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return const AppSettings();
    }
  }

  Future<void> saveSettings(AppSettings s) =>
      _p.setString(_kSettings, jsonEncode(s.toJson()));
}
