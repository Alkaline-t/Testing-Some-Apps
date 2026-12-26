import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'pad_server.dart';
import 'recognition.dart';
import 'store.dart';
import 'theme.dart';

enum Paper { plain, ruled, grid, dots }

class AppState extends ChangeNotifier {
  AppState(this.store, this._prefs)
    : pad = PadServer(_prefs.getString('code') ?? newPairingCode()) {
    _prefs.setString('code', pad.code);
    pad.changes.listen((_) => notifyListeners());
  }

  final Store store;
  final SharedPreferences _prefs;
  final PadServer pad;
  final recognizer = Recognizer();
  Profile? profile;

  Future<void> init() async {
    final id = _prefs.getString('profile');
    if (id != null) profile = await store.profile(id);
    if (serverOn) unawaited(pad.start(port));
  }

  AppPalette get palette =>
      _prefs.getString('theme') == 'beige' ? beige : purple;
  Paper get paper => Paper.values[_prefs.getInt('paper') ?? Paper.ruled.index];
  bool get keepAwake => _prefs.getBool('awake') ?? true;
  bool get livePreview => _prefs.getBool('live') ?? true;
  bool get serverOn => _prefs.getBool('server') ?? true;
  double get aspect => _prefs.getDouble('aspect') ?? 1.6;
  int get port => _prefs.getInt('port') ?? defaultPort;

  Future<void> _set(String key, Object value) async {
    switch (value) {
      case bool v:
        await _prefs.setBool(key, v);
      case int v:
        await _prefs.setInt(key, v);
      case double v:
        await _prefs.setDouble(key, v);
      case String v:
        await _prefs.setString(key, v);
    }
    notifyListeners();
  }

  Future<void> setPalette(AppPalette p) => _set('theme', p.label.toLowerCase());
  Future<void> setPaper(Paper p) => _set('paper', p.index);
  Future<void> setKeepAwake(bool v) => _set('awake', v);
  Future<void> setLivePreview(bool v) => _set('live', v);
  Future<void> setAspect(double v) => _set('aspect', v);

  Future<void> setServer(bool on, [int? newPort]) async {
    if (newPort != null) await _set('port', newPort);
    await _set('server', on);
    on ? await pad.start(port) : await pad.stop();
  }

  Future<void> renewCode() async {
    pad.code = newPairingCode();
    pad.unpair();
    await _set('code', pad.code);
  }

  Future<void> selectProfile(Profile? p) async {
    profile = p;
    p == null ? await _prefs.remove('profile') : await _set('profile', p.id);
    notifyListeners();
  }
}

class Scope extends InheritedNotifier<AppState> {
  const Scope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  /// Rebuilds the caller when the app state changes.
  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Scope>()!.notifier!;

  /// Reads once. Safe in initState and in callbacks.
  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<Scope>()!.notifier!;
}
