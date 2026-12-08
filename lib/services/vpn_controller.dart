import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_singbox_client/flutter_singbox_client.dart';
import 'package:http/http.dart' as http;
import 'package:openvpn_flutter/openvpn_flutter.dart' as ov;

import '../core/config_builder.dart';
import '../core/link_parser.dart';
import '../core/models.dart';
import '../core/ovpn.dart';
import 'native_bridge.dart';
import 'store.dart';

class ImportReport {
  final int added;
  final int duplicates;
  final List<String> skipped;
  const ImportReport(this.added, this.duplicates, this.skipped);

  String summary() {
    final parts = <String>['Added $added'];
    if (duplicates > 0) parts.add('$duplicates already existed');
    if (skipped.isNotEmpty) {
      final uniq = skipped.toSet().take(3).join('; ');
      parts.add('${skipped.length} skipped ($uniq)');
    }
    return parts.join(' · ');
  }
}

class VpnController extends ChangeNotifier {
  VpnController(this.store) {
    _ovpn = ov.OpenVPN(
      onVpnStageChanged: _onOvpnStage,
      onVpnStatusChanged: _onOvpnStatus,
    );
  }

  final Store store;
  final SingboxClient _client = SingboxClient();
  final NativeBridge native = NativeBridge();

  List<ServerProfile> servers = [];
  List<OvpnProfile> ovpnServers = [];
  String? ovpnCountry; // UI filter, null = all countries
  List<Subscription> subs = [];
  String? selectedId; // null = automatic (fastest)
  AppSettings settings = const AppSettings();

  ServiceState state = ServiceState.stopped;
  TrafficStats traffic = TrafficStats.zero;
  DateTime? connectedAt;
  String? error;
  bool ready = false;
  bool testing = false;
  bool busy = false; // importing / refreshing

  /// server id -> milliseconds (>0 = ok, -1 = failed / unreachable)
  final Map<String, int> latency = {};

  String _proxySel = '';
  String _autoSel = '';

  // ---- OpenVPN engine state (separate engine; only one VPN runs at a time)
  late final ov.OpenVPN _ovpn;
  bool _ovInited = false;
  bool _ovpnActive = false; // OpenVPN is the engine currently in use
  bool _ovSawActivity = false;
  ov.VPNStage _ovStage = ov.VPNStage.disconnected;
  int _ovDownBps = 0;
  int _ovUpBps = 0;
  int _ovDownTotal = 0;
  int _ovUpTotal = 0;

  final List<StreamSubscription<dynamic>> _streams = [];

  bool get usingOvpn => _ovpnActive;

  bool get isOn => _ovpnActive
      ? _ovStage == ov.VPNStage.connected
      : state == ServiceState.started;

  bool get isStarting {
    if (!_ovpnActive) return state == ServiceState.starting;
    return _ovStage != ov.VPNStage.connected &&
        _ovStage != ov.VPNStage.disconnected &&
        _ovStage != ov.VPNStage.disconnecting &&
        _ovStage != ov.VPNStage.denied &&
        _ovStage != ov.VPNStage.error;
  }

  bool get isTransitioning => _ovpnActive
      ? (isStarting || _ovStage == ov.VPNStage.disconnecting)
      : state.isTransitioning;

  int get downBps => _ovpnActive ? _ovDownBps : traffic.downlinkBps;
  int get upBps => _ovpnActive ? _ovUpBps : traffic.uplinkBps;
  int get downTotal => _ovpnActive ? _ovDownTotal : traffic.downlinkTotalBytes;
  int get upTotal => _ovpnActive ? _ovUpTotal : traffic.uplinkTotalBytes;

  OvpnProfile? ovpnById(String? id) {
    if (id == null) return null;
    for (final s in ovpnServers) {
      if (s.id == id) return s;
    }
    return null;
  }

  int get serverCount => servers.length + ovpnServers.length;

  /// Countries present in the OpenVPN list, most servers first.
  List<String> get ovpnCountries {
    final n = <String, int>{};
    for (final s in ovpnServers) {
      n[s.countryLabel] = (n[s.countryLabel] ?? 0) + 1;
    }
    final keys = n.keys.toList()..sort((a, b) => n[b]!.compareTo(n[a]!));
    return keys;
  }

  List<OvpnProfile> get visibleOvpn => ovpnCountry == null
      ? ovpnServers
      : ovpnServers.where((s) => s.countryLabel == ovpnCountry).toList();

  void setOvpnCountry(String? c) {
    ovpnCountry = c;
    notifyListeners();
  }

  ServerProfile? serverById(String? id) {
    if (id == null) return null;
    for (final s in servers) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Name of the server really carrying traffic right now.
  String? get liveServerName {
    if (!isOn) return null;
    if (_ovpnActive) return ovpnById(selectedId)?.name;
    var tag = _proxySel;
    if (tag == kAutoGroup || tag.isEmpty) tag = _autoSel;
    return serverById(tag)?.name;
  }

  String get selectedLabel {
    final o = ovpnById(selectedId);
    if (o != null) return '${o.flag} ${o.name}';
    final s = serverById(selectedId);
    return s == null ? 'Automatic (fastest)' : s.name;
  }

  // ------------------------------------------------------------------ init

  Future<void> init() async {
    servers = store.loadServers();
    ovpnServers = store.loadOvpn();
    subs = store.loadSubs();
    settings = store.loadSettings();
    selectedId = store.selectedId;
    if (selectedId != null &&
        serverById(selectedId) == null &&
        ovpnById(selectedId) == null) {
      selectedId = null;
    }
    try {
      await _client.initialize();
      _streams.add(_client.serviceStateStream.listen(_onState));
      _streams.add(
        _client.faultStream.listen((m) {
          error = m;
          notifyListeners();
        }),
      );
      _streams.add(
        _client.trafficStatsStream.listen((t) {
          traffic = t;
          notifyListeners();
        }),
      );
      _streams.add(_client.outboundGroupStream.listen(_onGroups));
      _onState(await _client.getServiceState());
    } catch (e) {
      error = 'Engine start failed: ${_msg(e)}';
    }
    // OpenVPN engine: separate try/catch so a failure here never breaks
    // the sing-box side.
    try {
      await _ovpn.initialize(
        showTrafficInNotification: true,
        lastStage: (st) {
          if (st == ov.VPNStage.connected) {
            _ovpnActive = true;
            _ovSawActivity = true;
            _ovStage = st;
            connectedAt ??= DateTime.now();
          }
        },
      );
      _ovInited = true;
    } catch (e) {
      error ??= 'OpenVPN engine start failed: ${_msg(e)}';
    }
    ready = true;
    notifyListeners();
  }

  void _onOvpnStage(ov.VPNStage st, String raw) {
    _ovStage = st;
    if (st != ov.VPNStage.disconnected) _ovSawActivity = true;
    switch (st) {
      case ov.VPNStage.connected:
        connectedAt ??= DateTime.now();
        break;
      case ov.VPNStage.denied:
        error = 'VPN permission was refused.';
        _ovpnEnded();
        break;
      case ov.VPNStage.error:
        _ovpnEnded();
        _ovpn.lastError().then((m) {
          error = (m == null || m.isEmpty)
              ? 'OpenVPN connection failed (server may be down - try another).'
              : 'OpenVPN: $m';
          notifyListeners();
        }).catchError((_) {
          error = 'OpenVPN connection failed (server may be down - try another).';
          notifyListeners();
        });
        break;
      case ov.VPNStage.disconnected:
        // Ignore the resting state reported before this attempt started.
        if (_ovpnActive && _ovSawActivity) _ovpnEnded();
        break;
      default:
        break;
    }
    notifyListeners();
  }

  void _ovpnEnded() {
    _ovpnActive = false;
    _ovSawActivity = false;
    connectedAt = null;
    _ovDownBps = 0;
    _ovUpBps = 0;
    _ovDownTotal = 0;
    _ovUpTotal = 0;
  }

  void _onOvpnStatus(ov.VpnStatus? s) {
    if (s == null || !_ovpnActive) return;
    _ovDownBps = s.speedIn ?? 0;
    _ovUpBps = s.speedOut ?? 0;
    _ovDownTotal = int.tryParse(s.byteIn ?? '') ?? 0;
    _ovUpTotal = int.tryParse(s.byteOut ?? '') ?? 0;
    notifyListeners();
  }

  void _onState(ServiceState s) {
    state = s;
    if (s == ServiceState.started) {
      connectedAt ??= DateTime.now();
      Future<void>.delayed(const Duration(seconds: 2), () async {
        if (state == ServiceState.started) {
          try {
            await _client.urlTest(kAutoGroup);
          } catch (_) {}
        }
      });
    } else if (s == ServiceState.stopped) {
      connectedAt = null;
      traffic = TrafficStats.zero;
      _proxySel = '';
      _autoSel = '';
    }
    notifyListeners();
  }

  void _onGroups(List<OutboundGroup> groups) {
    for (final g in groups) {
      if (g.tag == kProxyGroup) _proxySel = g.selected;
      if (g.tag == kAutoGroup) {
        _autoSel = g.selected;
        for (final it in g.items) {
          if (it.hasLatency) latency[it.tag] = it.urlTestDelayMs;
        }
      }
    }
    notifyListeners();
  }

  // ------------------------------------------------------------------ connect

  Future<void> toggle() async {
    if (isTransitioning || busy) return;
    if (isOn) {
      await disconnect();
    } else {
      await connect();
    }
  }

  Future<bool> _targetOk() async {
    if (!settings.perApp) return true;
    final ok = await native.isInstalled(settings.targetPackage);
    if (!ok) {
      error =
          'The app "${settings.targetPackage}" is not installed. '
          'Install ZEB Player, or fix the package name in Settings.';
      notifyListeners();
    }
    return ok;
  }

  Future<void> _connectOvpn(OvpnProfile p) async {
    if (!await _targetOk()) return;
    if (!_ovInited) {
      error = 'OpenVPN engine is not available on this device.';
      notifyListeners();
      return;
    }
    await native.requestNotificationPermission();
    _ovpnActive = true;
    _ovSawActivity = false;
    _ovStage = ov.VPNStage.prepare;
    notifyListeners();
    try {
      final cfg = (await ov.OpenVPN.filteredConfig(p.config)) ?? p.config;
      await _ovpn.connect(
        cfg,
        p.name,
        allowedPackages: settings.perApp ? [settings.targetPackage] : null,
      );
    } catch (e) {
      error = 'OpenVPN connect failed: ${_msg(e)}';
      _ovpnEnded();
      notifyListeners();
    }
  }

  Future<void> connect() async {
    if (_ovpnActive || state != ServiceState.stopped) return;
    error = null;
    final ovSel = ovpnById(selectedId);
    if (ovSel != null) {
      await _connectOvpn(ovSel);
      return;
    }
    if (servers.isEmpty) {
      error = ovpnServers.isEmpty
          ? 'Add a server first (Servers tab → +).'
          : 'Pick a server from the Servers tab first. Automatic mode '
                'works only with sing-box servers.';
      notifyListeners();
      return;
    }
    if (!await _targetOk()) return;
    await native.requestNotificationPermission();
    try {
      await _client.requestVPNPermission();
    } catch (e) {
      error = 'VPN permission failed: ${_msg(e)}';
      notifyListeners();
      return;
    }
    final cfg = buildConfigJson(
      servers: servers.map((s) => s.toBuild()).toList(),
      selectedTag: selectedId,
      options: settings.toConfigOptions(),
    );
    try {
      await _client.checkConfig(cfg);
    } catch (e) {
      error = 'Config rejected by engine: ${_msg(e)}';
      notifyListeners();
      return;
    }
    state = ServiceState.starting;
    notifyListeners();
    try {
      await _client.connect(
        SessionOptions(
          config: cfg,
          networkMode: NetworkMode.vpn,
          killSwitch: settings.killSwitch,
          perAppProxy: settings.perApp
              ? PerAppProxyOptions(
                  mode: PerAppProxyMode.include,
                  packages: [settings.targetPackage],
                )
              : null,
          notification: const NotificationConfig(
            title: 'ZEB Stream VPN',
            showTrafficStats: true,
            showStopButton: true,
            stopButtonLabel: 'Disconnect',
          ),
        ),
      );
    } catch (e) {
      error = 'Connect failed: ${_msg(e)}';
      state = ServiceState.stopped;
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    if (_ovpnActive) {
      try {
        await _ovpn.disconnect();
      } catch (e) {
        error = 'Disconnect failed: ${_msg(e)}';
      }
      // Make sure the UI never stays stuck if the engine was already down.
      if (_ovStage == ov.VPNStage.disconnected ||
          _ovStage == ov.VPNStage.error ||
          _ovStage == ov.VPNStage.denied) {
        _ovpnEnded();
      }
      notifyListeners();
      return;
    }
    try {
      await _client.disconnect();
    } catch (e) {
      error = 'Disconnect failed: ${_msg(e)}';
      notifyListeners();
    }
  }

  void clearError() {
    error = null;
    notifyListeners();
  }

  // ------------------------------------------------------------------ servers

  Future<void> select(String? id) async {
    final wasOn = isOn;
    final switchEngine = wasOn && (_ovpnActive || ovpnById(id) != null);
    selectedId = id;
    await store.saveSelected(id);
    notifyListeners();
    if (switchEngine) {
      // Different engine (or OpenVPN server): reconnect with the new server.
      await disconnect();
      for (var i = 0; i < 20 && (isOn || isTransitioning); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      await connect();
      return;
    }
    if (isOn) {
      try {
        await _client.selectOutbound(kProxyGroup, id ?? kAutoGroup);
      } catch (e) {
        error = 'Could not switch server live: ${_msg(e)}';
        notifyListeners();
      }
    }
  }

  Future<void> deleteServer(String id) async {
    servers = servers.where((s) => s.id != id).toList();
    latency.remove(id);
    if (selectedId == id) {
      selectedId = null;
      await store.saveSelected(null);
    }
    await store.saveServers(servers);
    notifyListeners();
  }

  Future<void> deleteAllServers() async {
    servers = [];
    ovpnServers = [];
    ovpnCountry = null;
    await store.saveOvpn(ovpnServers);
    subs = [];
    latency.clear();
    selectedId = null;
    await store.saveServers(servers);
    await store.saveSubs(subs);
    await store.saveSelected(null);
    notifyListeners();
  }

  Future<void> deleteOvpn(String id) async {
    ovpnServers = ovpnServers.where((s) => s.id != id).toList();
    latency.remove(id);
    if (selectedId == id) {
      selectedId = null;
      await store.saveSelected(null);
    }
    await store.saveOvpn(ovpnServers);
    notifyListeners();
  }

  Future<ImportReport> _importOvpn(String text) async {
    final p = parseOvpnText(text);
    if (p == null) {
      return const ImportReport(0, 0, ['no "remote" line in the .ovpn']);
    }
    if (ovpnServers.any((s) => s.id == p.id)) {
      return const ImportReport(0, 1, []);
    }
    ovpnServers = [...ovpnServers, p];
    await store.saveOvpn(ovpnServers);
    notifyListeners();
    return const ImportReport(1, 0, []);
  }

  /// Downloads the public VPN Gate list and replaces the old VPN Gate entries
  /// (servers the user pasted by hand are kept).
  Future<ImportReport> refreshVpnGate() async {
    busy = true;
    notifyListeners();
    try {
      String? body;
      Object? lastErr;
      for (final url in kVpnGateUrls) {
        try {
          final r = await http
              .get(
                Uri.parse(url),
                headers: {'User-Agent': 'Mozilla/5.0 (Android) ZEBStreamVPN'},
              )
              .timeout(const Duration(seconds: 40));
          if (r.statusCode == 200 &&
              r.body.contains('OpenVPN_ConfigData_Base64')) {
            body = utf8.decode(r.bodyBytes, allowMalformed: true);
            break;
          }
          lastErr = 'HTTP ${r.statusCode}';
        } catch (e) {
          lastErr = e;
        }
      }
      if (body == null) {
        throw Exception(
          'VPN Gate not reachable ($lastErr). It may be blocked on this '
          'network - try another network/Wi-Fi, or paste a .ovpn file.',
        );
      }
      final list = parseVpnGateCsv(body);
      if (list.isEmpty) throw Exception('No VPN Gate servers found');
      final kept = ovpnServers.where((s) => s.source != 'vpngate').toList();
      final before = ovpnServers.where((s) => s.source == 'vpngate').length;
      ovpnServers = [...kept, ...list];
      if (selectedId != null &&
          serverById(selectedId) == null &&
          ovpnById(selectedId) == null) {
        selectedId = null;
        await store.saveSelected(null);
      }
      ovpnCountry = null;
      await store.saveOvpn(ovpnServers);
      return ImportReport(list.length, before, const []);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<ImportReport> importText(String text, {String? subscriptionId}) async {
    if (looksLikeOvpn(text)) return _importOvpn(text);
    final res = parseServers(text);
    var added = 0;
    var dup = 0;
    final have = {for (final s in servers) s.id};
    final next = [...servers];
    for (final p in res.servers) {
      final sp = ServerProfile.fromParsed(p, subscriptionId: subscriptionId);
      if (have.contains(sp.id)) {
        dup++;
        continue;
      }
      have.add(sp.id);
      next.add(sp);
      added++;
    }
    servers = next;
    await store.saveServers(servers);
    notifyListeners();
    return ImportReport(added, dup, res.skipped);
  }

  // ------------------------------------------------------------------ subscriptions

  Future<String> _fetch(String url) async {
    final uri = Uri.parse(url.trim());
    if (!(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty) {
      throw const FormatException('Enter a full http(s) URL');
    }
    final r = await http
        .get(uri, headers: {'User-Agent': 'v2rayNG/1.8.29'})
        .timeout(const Duration(seconds: 25));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return utf8.decode(r.bodyBytes, allowMalformed: true);
  }

  Future<ImportReport> addSubscription(String url, {String name = ''}) async {
    busy = true;
    notifyListeners();
    try {
      final body = await _fetch(url);
      final res = parseServers(body);
      if (res.servers.isEmpty) {
        throw Exception(
          res.skipped.isEmpty
              ? 'No servers found'
              : res.skipped.toSet().take(3).join('; '),
        );
      }
      final id = 'sub${DateTime.now().millisecondsSinceEpoch}';
      final host = Uri.parse(url.trim()).host;
      subs = [
        ...subs,
        Subscription(
          id: id,
          name: name.trim().isEmpty ? host : name.trim(),
          url: url.trim(),
          updated: DateTime.now(),
        ),
      ];
      await store.saveSubs(subs);
      return await importText(body, subscriptionId: id);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<ImportReport> refreshSubscription(String id) async {
    final idx = subs.indexWhere((s) => s.id == id);
    if (idx < 0) return const ImportReport(0, 0, ['unknown subscription']);
    busy = true;
    notifyListeners();
    try {
      final body = await _fetch(subs[idx].url);
      final res = parseServers(body);
      if (res.servers.isEmpty) {
        throw Exception(
          res.skipped.isEmpty
              ? 'No servers found'
              : res.skipped.toSet().take(3).join('; '),
        );
      }
      servers = servers.where((s) => s.subscriptionId != id).toList();
      subs = [...subs]..[idx] = subs[idx].copyWith(updated: DateTime.now());
      await store.saveSubs(subs);
      final report = await importText(body, subscriptionId: id);
      if (selectedId != null && serverById(selectedId) == null) {
        selectedId = null;
        await store.saveSelected(null);
      }
      return report;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> removeSubscription(String id) async {
    subs = subs.where((s) => s.id != id).toList();
    servers = servers.where((s) => s.subscriptionId != id).toList();
    if (selectedId != null && serverById(selectedId) == null) {
      selectedId = null;
      await store.saveSelected(null);
    }
    await store.saveSubs(subs);
    await store.saveServers(servers);
    notifyListeners();
  }

  // ------------------------------------------------------------------ latency test

  Future<int> _tcpPing(String host, int port) async {
    final sw = Stopwatch()..start();
    try {
      final sock = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 4),
      );
      sock.destroy();
      return math.max(1, sw.elapsedMilliseconds);
    } catch (_) {
      return -1;
    }
  }

  Future<void> testAll() async {
    if (testing || (servers.isEmpty && ovpnServers.isEmpty)) return;
    testing = true;
    notifyListeners();
    final queue = <({String id, String host, int port})>[
      for (final s in servers)
        if (s.tcpTestable) (id: s.id, host: s.host, port: s.port),
      for (final o in ovpnServers)
        if (o.tcpTestable) (id: o.id, host: o.host, port: o.port),
    ];
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final s = queue.removeLast();
        latency[s.id] = await _tcpPing(s.host, s.port);
        notifyListeners();
      }
    }

    await Future.wait(List.generate(6, (_) => worker()));
    testing = false;
    notifyListeners();
  }

  /// Fastest server by the latest measured latency, or null.
  String? get fastestId {
    String? best;
    var bestMs = 1 << 30;
    for (final id in [
      ...servers.map((s) => s.id),
      ...ovpnServers.map((s) => s.id),
    ]) {
      final ms = latency[id];
      if (ms != null && ms > 0 && ms < bestMs) {
        bestMs = ms;
        best = id;
      }
    }
    return best;
  }

  // ------------------------------------------------------------------ settings

  Future<void> updateSettings(AppSettings s) async {
    settings = s;
    await store.saveSettings(s);
    notifyListeners();
  }

  Future<String> coreVersion() async {
    try {
      return await _client.getCoreVersion();
    } catch (_) {
      return 'unknown';
    }
  }

  String _msg(Object e) {
    if (e is PlatformException) return e.message ?? e.code;
    return e.toString();
  }

  @override
  void dispose() {
    for (final s in _streams) {
      s.cancel();
    }
    super.dispose();
  }
}
