// Pure Dart (no Flutter imports) so it can be unit-tested with `dart run`.
// OpenVPN profiles: VPN Gate public list + pasted / imported .ovpn text.
import 'dart:convert';

/// VPN Gate public server list (CSV). https first, plain http as fallback.
const List<String> kVpnGateUrls = [
  'https://www.vpngate.net/api/iphone/',
  'http://www.vpngate.net/api/iphone/',
];

String _fnv(String s) {
  var h = 0x811c9dc5;
  for (final b in utf8.encode(s)) {
    h ^= b;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(36);
}

class OvpnProfile {
  final String id;
  final String name;
  final String country; // long name, may be empty
  final String countryCode; // 2 letters, may be empty
  final String host;
  final int port;
  final String proto; // 'udp' or 'tcp'
  final int pingMs; // reported by VPN Gate, 0 = unknown
  final int speedBps; // reported by VPN Gate (bits per second), 0 = unknown
  final int score;
  final String source; // 'vpngate' or 'manual'
  final String config; // full .ovpn text

  const OvpnProfile({
    required this.id,
    required this.name,
    required this.country,
    required this.countryCode,
    required this.host,
    required this.port,
    required this.proto,
    required this.pingMs,
    required this.speedBps,
    required this.score,
    required this.source,
    required this.config,
  });

  bool get tcpTestable => proto == 'tcp';

  String get flag {
    final cc = countryCode.toUpperCase();
    if (cc.length != 2) return '\u{1F310}';
    for (final u in cc.codeUnits) {
      if (u < 0x41 || u > 0x5A) return '\u{1F310}';
    }
    return String.fromCharCodes(cc.codeUnits.map((c) => 0x1F1E6 + c - 0x41));
  }

  String get countryLabel =>
      country.isNotEmpty ? country : (countryCode.isNotEmpty ? countryCode : 'Other');

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'country': country,
    'cc': countryCode,
    'host': host,
    'port': port,
    'proto': proto,
    'ping': pingMs,
    'speed': speedBps,
    'score': score,
    'source': source,
    'config': config,
  };

  factory OvpnProfile.fromJson(Map<String, dynamic> j) => OvpnProfile(
    id: '${j['id']}',
    name: '${j['name']}',
    country: '${j['country'] ?? ''}',
    countryCode: '${j['cc'] ?? ''}',
    host: '${j['host']}',
    port: (j['port'] as num?)?.toInt() ?? 1194,
    proto: '${j['proto'] ?? 'udp'}',
    pingMs: (j['ping'] as num?)?.toInt() ?? 0,
    speedBps: (j['speed'] as num?)?.toInt() ?? 0,
    score: (j['score'] as num?)?.toInt() ?? 0,
    source: '${j['source'] ?? 'manual'}',
    config: '${j['config']}',
  );
}

/// True when [text] looks like the content of an .ovpn file.
bool looksLikeOvpn(String text) {
  final t = text.toLowerCase();
  if (!RegExp(r'^\s*remote\s+\S+', multiLine: true).hasMatch(t)) return false;
  return t.contains('\nclient') ||
      t.startsWith('client') ||
      t.contains('<ca>') ||
      t.contains('\ndev tun') ||
      t.contains('\ndev tap');
}

String _normalize(String config) =>
    config.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim() + '\n';

/// Reads host / port / proto out of an .ovpn text. Returns null if there is
/// no usable `remote` line.
OvpnProfile? parseOvpnText(
  String text, {
  String? name,
  String country = '',
  String countryCode = '',
  int pingMs = 0,
  int speedBps = 0,
  int score = 0,
  String source = 'manual',
}) {
  final config = _normalize(text);
  String? host;
  var port = 1194;
  String? proto;
  String? remoteProto;
  for (final raw in config.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#') || line.startsWith(';')) continue;
    final p = line.split(RegExp(r'\s+'));
    final key = p[0].toLowerCase();
    if (key == 'remote' && host == null && p.length >= 2) {
      host = p[1];
      if (p.length >= 3) port = int.tryParse(p[2]) ?? 1194;
      if (p.length >= 4) remoteProto = p[3].toLowerCase();
    } else if (key == 'proto' && p.length >= 2 && proto == null) {
      proto = p[1].toLowerCase();
    }
  }
  if (host == null) return null;
  final pr = (remoteProto ?? proto ?? 'udp').startsWith('tcp') ? 'tcp' : 'udp';
  final id = 'o${_fnv('$host|$port|$pr')}${config.length.toRadixString(36)}';
  return OvpnProfile(
    id: id,
    name: (name == null || name.trim().isEmpty) ? host : name.trim(),
    country: country,
    countryCode: countryCode,
    host: host,
    port: port,
    proto: pr,
    pingMs: pingMs,
    speedBps: speedBps,
    score: score,
    source: source,
    config: config,
  );
}

/// Parses the VPN Gate CSV and returns the best servers.
///
/// Keeps at most [perCountry] servers per country (best score first) and at
/// most [max] in total, so every country that has servers is represented.
List<OvpnProfile> parseVpnGateCsv(
  String body, {
  int max = 120,
  int perCountry = 10,
}) {
  final all = <OvpnProfile>[];
  for (final raw in body.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('*') || line.startsWith('#')) continue;
    final f = line.split(',');
    // HostName,IP,Score,Ping,Speed,CountryLong,CountryShort,NumVpnSessions,
    // Uptime,TotalUsers,TotalTraffic,LogType,Operator,Message,ConfigBase64
    if (f.length < 15) continue;
    final b64 = f.last.trim();
    if (b64.isEmpty) continue;
    String cfg;
    try {
      cfg = utf8.decode(base64.decode(base64.normalize(b64)), allowMalformed: true);
    } catch (_) {
      continue;
    }
    final host = f[0].trim();
    final ip = f[1].trim();
    final cc = f[6].trim();
    final p = parseOvpnText(
      cfg,
      name: '$host ($ip)',
      country: f[5].trim(),
      countryCode: cc,
      pingMs: int.tryParse(f[3].trim()) ?? 0,
      speedBps: int.tryParse(f[4].trim()) ?? 0,
      score: int.tryParse(f[2].trim()) ?? 0,
      source: 'vpngate',
    );
    if (p != null) all.add(p);
  }
  all.sort((a, b) => b.score.compareTo(a.score));
  final seen = <String>{};
  final perCc = <String, int>{};
  final out = <OvpnProfile>[];
  for (final p in all) {
    if (out.length >= max) break;
    if (!seen.add(p.id)) continue;
    final n = perCc[p.countryLabel] ?? 0;
    if (n >= perCountry) continue;
    perCc[p.countryLabel] = n + 1;
    out.add(p);
  }
  return out;
}
