import 'dart:async';
import 'dart:io';

import 'package:finamp/models/finamp_models.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:hive_ce/hive.dart';

import 'finamp_settings_helper.dart';

enum TunnelStatus { disabled, waitingForVpn, waitingForServer, connected }

final carSettings = CarSettings();

/// Android exposes the addresses on the app's active VPN, not a WireGuard
/// handshake. Pin one interface address so another VPN won't normally qualify.
Future<List<String>> activeVpnAddresses() async {
  try {
    return await const MethodChannel('dev.caramp/network').invokeListMethod<String>('vpnAddresses') ?? [];
  } on PlatformException {
    return [];
  } on MissingPluginException {
    // The background audio engine may start before the Activity attaches.
    return [];
  }
}

class CarSettings extends ChangeNotifier {
  CarSettings({this.addresses = activeVpnAddresses});

  final Future<List<String>> Function() addresses;
  Box<dynamic>? _box;
  Timer? _timer;
  AppLifecycleListener? _lifecycle;
  Future<bool> Function()? _probe;
  Future<void>? initialCheck;
  int _revision = 0;
  bool _checking = false;
  TunnelStatus _status = TunnelStatus.disabled;

  TunnelStatus get status => _status;
  bool get waiting => _status == TunnelStatus.waitingForVpn || _status == TunnelStatus.waitingForServer;
  bool get checkpoints => _box?.get('checkpoints', defaultValue: true) == true;
  String get address => _box?.get('address') as String? ?? '';
  bool get enabled => _box?.get('enabled') == true;
  void setOfflineWhileWaiting(bool value) {
    if (!waiting) return;
    unawaited(_box!.put('offlineBeforeWait', value));
    notifyListeners();
  }

  bool get manuallyOffline => _box?.get('offlineBeforeWait') == true;

  // Run before download workers, network automation and saved queue loading.
  void initialize(Box<dynamic> box) {
    _box = box;
    // Once per installation, upgrade the old transport-only default. The user
    // can still choose a different policy in Network settings afterwards.
    if (box.get('serverAwareLibrary') != true) {
      final settings = FinampSettingsHelper.finampSettings;
      if (settings.autoOffline == AutoOfflineOption.disconnected) {
        FinampSetters.setAutoOffline(AutoOfflineOption.unreachable);
      }
      // Older versions paused automation even when switching back online.
      if (!settings.isOffline && !settings.autoOfflineListenerActive) {
        FinampSetters.setAutoOfflineListenerActive(true);
      }
      unawaited(box.put('serverAwareLibrary', true));
    }
    _configure();
  }

  void start(Future<bool> Function() probe) {
    _probe = probe;
    _lifecycle = AppLifecycleListener(onResume: check);
    initialCheck = _schedule();
  }

  void setCheckpoints(bool value) {
    unawaited(_box!.put('checkpoints', value));
    notifyListeners();
  }

  void configure({required bool enabled, required String address}) {
    unawaited(_box!.putAll({'enabled': enabled, 'address': address}));
    _configure();
  }

  void _configure() {
    _revision++;
    _setStatus(enabled ? TunnelStatus.waitingForVpn : TunnelStatus.disabled);
    unawaited(_schedule());
  }

  Future<void> _schedule() async {
    _timer?.cancel();
    if (!enabled || _probe == null) return;
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => check());
    await check();
  }

  void _setStatus(TunnelStatus next) {
    _status = next;
    final settings = FinampSettingsHelper.finampSettings;
    if (waiting) {
      // Remember the user's offline choice across a process kill while waiting.
      if (!_box!.containsKey('offlineBeforeWait')) {
        final automatic = settings.autoOfflineListenerActive && settings.autoOffline != AutoOfflineOption.disabled;
        unawaited(_box!.put('offlineBeforeWait', !automatic && settings.isOffline));
      }
      if (!settings.isOffline) FinampSetters.setIsOffline(true);
    } else if (_box!.containsKey('offlineBeforeWait')) {
      if (settings.isOffline != manuallyOffline) FinampSetters.setIsOffline(manuallyOffline);
      unawaited(_box!.delete('offlineBeforeWait'));
    }
    notifyListeners();
  }

  Future<bool> _matches() async {
    final expected = InternetAddress.tryParse(address);
    if (expected == null) return false;
    return (await addresses().timeout(
      const Duration(seconds: 2),
    )).any((ip) => InternetAddress.tryParse(ip) == expected);
  }

  Future<void> check() async {
    if (!enabled || _checking || _probe == null) return;
    _checking = true;
    final revision = _revision;
    try {
      final matched = await _matches();
      if (revision != _revision) return;
      if (!matched) {
        if (_status != TunnelStatus.waitingForVpn) _setStatus(TunnelStatus.waitingForVpn);
        return;
      }
      if (!waiting) return;
      if (_status != TunnelStatus.waitingForServer) _setStatus(TunnelStatus.waitingForServer);
      final reachable = manuallyOffline || await _probe!().timeout(const Duration(seconds: 4));
      if (reachable && await _matches() && revision == _revision) _setStatus(TunnelStatus.connected);
    } on Exception {
      // Keep local playback available and retry on the next poll.
      if (revision == _revision && !waiting) _setStatus(TunnelStatus.waitingForVpn);
    } finally {
      _checking = false;
    }
  }

  @override
  void dispose() {
    _revision++;
    _timer?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }
}
