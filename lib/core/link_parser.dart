// Pure Dart (no Flutter imports) so it can be unit-tested with `dart run`.
// Converts share links / subscription text into sing-box outbound maps.
import 'dart:convert';

/// Thrown when a link is valid but uses something this build cannot run.
class UnsupportedLink implements Exception {
  final String reason;
  UnsupportedLink(this.reason);
  @override
  String toString() => reason;
}

class ParsedServer {
  final String name;
  final String protocol;
  final String host;
  final int port;

  /// sing-box outbound (or endpoint) map WITHOUT a `tag`.
  final Map<String, dynamic> config;

  /// true for WireGuard (sing-box "endpoints" list).
  final bool isEndpoint;

  const ParsedServer({
    required this.name,
    required this.protocol,
    required this.host,
    required this.port,
    required this.config,
    this.isEndpoint = false,
  });
}

class ParseResult {
  final List<ParsedServer> servers;
  final List<String> skipped;
  const ParseResult(this.servers, this.skipped);
}

// ---------------------------------------------------------------- helpers

String _decode(String s) {
  try {
    return Uri.decodeComponent(s);
  } catch (_) {
    return s;
  }
}

String? _b64Decode(String input) {
  var s = input.trim().replaceAll(RegExp(r'\s+'), '');
  if (s.isEmpty) return null;
  s = s.replaceAll('-', '+').replaceAll('_', '/').replaceAll('=', '');
  switch (s.length % 4) {
    case 1:
      return null;
    case 2:
      s += '==';
      break;
    case 3:
      s += '=';
      break;
  }
  try {
    return utf8.decode(base64.decode(s), allowMalformed: true);
  } catch (_) {
    return null;
  }
}

bool _truthy(String? v) {
  if (v == null) return false;
  final x = v.toLowerCase();
  return x == '1' || x == 'true' || x == 'yes';
}

String? _firstNonEmpty(List<String?> values) {
  for (final v in values) {
    if (v != null && v.isNotEmpty) return v;
  }
  return null;
}

Map<String, String> _query(String? qs) {
  final m = <String, String>{};
  if (qs == null || qs.isEmpty) return m;
  for (final part in qs.split('&')) {
    if (part.isEmpty) continue;
    final i = part.indexOf('=');
    if (i < 0) {
      m[_decode(part)] = '';
    } else {
      m[_decode(part.substring(0, i))] = _decode(part.substring(i + 1));
    }
  }
  return m;
}

int _port(String? s, {int? fallback}) {
  final p = int.tryParse(s ?? '');
  if (p == null) {
    if (fallback != null) return fallback;
    throw const FormatException('bad port');
  }
  if (p < 1 || p > 65535) throw const FormatException('bad port');
  return p;
}

/// Splits "host:port" / "[v6]:port" / "host".
({String host, String? port}) _hostPort(String hp) {
  hp = hp.trim();
  if (hp.startsWith('[')) {
    final end = hp.indexOf(']');
    if (end < 0) throw const FormatException('bad host');
    final host = hp.substring(1, end);
    final rest = hp.substring(end + 1);
    return (host: host, port: rest.startsWith(':') ? rest.substring(1) : null);
  }
  final colon = hp.lastIndexOf(':');
  if (colon < 0) return (host: hp, port: null);
  return (host: hp.substring(0, colon), port: hp.substring(colon + 1));
}

class _Link {
  final String scheme;
  final String userInfo;
  final String host;
  final String? portStr;
  final String path;
  final Map<String, String> q;
  final String fragment;
  _Link(
    this.scheme,
    this.userInfo,
    this.host,
    this.portStr,
    this.path,
    this.q,
    this.fragment,
  );

  int get port => _port(portStr);
  int portOr(int d) => _port(portStr, fallback: d);
}

_Link _split(String raw) {
  raw = raw.trim();
  final idx = raw.indexOf('://');
  if (idx < 0) throw const FormatException('no scheme');
  final scheme = raw.substring(0, idx).toLowerCase();
  var rest = raw.substring(idx + 3);
  var fragment = '';
  final h = rest.indexOf('#');
  if (h >= 0) {
    fragment = _decode(rest.substring(h + 1));
    rest = rest.substring(0, h);
  }
  String? qs;
  final qi = rest.indexOf('?');
  if (qi >= 0) {
    qs = rest.substring(qi + 1);
    rest = rest.substring(0, qi);
  }
  final slash = rest.indexOf('/');
  final authority = slash >= 0 ? rest.substring(0, slash) : rest;
  final path = slash >= 0 ? rest.substring(slash) : '';
  if (authority.isEmpty) throw const FormatException('empty authority');
  final at = authority.lastIndexOf('@');
  final userInfo = at >= 0 ? authority.substring(0, at) : '';
  final hp = _hostPort(authority.substring(at + 1));
  if (hp.host.isEmpty) throw const FormatException('empty host');
  return _Link(scheme, userInfo, hp.host, hp.port, path, _query(qs), fragment);
}

const _fingerprints = {
  'chrome',
  'firefox',
  'edge',
  'safari',
  '360',
  'qq',
  'ios',
  'android',
  'random',
  'randomized',
};

Map<String, dynamic>? _tls(
  Map<String, String> q,
  String addr, {
  required String defaultSecurity,
}) {
  final security = (q['security'] ?? defaultSecurity).toLowerCase();
  if (security == 'none' || security.isEmpty) return null;
  if (security != 'tls' && security != 'reality') {
    throw UnsupportedLink('security=$security');
  }
  final sni = _firstNonEmpty([q['sni'], q['peer'], q['host']]) ?? addr;
  final tls = <String, dynamic>{'enabled': true, 'server_name': sni};
  if (_truthy(q['allowInsecure']) || _truthy(q['insecure'])) {
    tls['insecure'] = true;
  }
  final alpn = q['alpn'];
  if (alpn != null && alpn.isNotEmpty) {
    final list = alpn
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (list.isNotEmpty) tls['alpn'] = list;
  }
  var fp = q['fp'];
  if (security == 'reality') {
    final pbk = q['pbk'];
    if (pbk == null || pbk.isEmpty) {
      throw UnsupportedLink('reality without public key');
    }
    tls['reality'] = {
      'enabled': true,
      'public_key': pbk,
      'short_id': q['sid'] ?? '',
    };
    if (fp == null || fp.isEmpty) fp = 'chrome';
  }
  if (fp != null && fp.isNotEmpty) {
    tls['utls'] = {
      'enabled': true,
      'fingerprint': _fingerprints.contains(fp) ? fp : 'chrome',
    };
  }
  return tls;
}

Map<String, dynamic>? _transport(Map<String, String> q, String addr) {
  final type = (q['type'] ?? q['net'] ?? 'tcp').toLowerCase();
  final host = q['host'] ?? '';
  final path = q['path'] ?? '';
  switch (type) {
    case 'tcp':
    case 'raw':
      if ((q['headerType'] ?? 'none') == 'http') {
        return {
          'type': 'http',
          if (host.isNotEmpty) 'host': host.split(','),
          'path': path.isEmpty ? '/' : path,
        };
      }
      return null;
    case 'ws':
      var p = path.isEmpty ? '/' : path;
      final t = <String, dynamic>{'type': 'ws'};
      final ed = RegExp(r'[?&]ed=(\d+)').firstMatch(p);
      if (ed != null) {
        t['max_early_data'] = int.parse(ed.group(1)!);
        t['early_data_header_name'] = 'Sec-WebSocket-Protocol';
        p = p.replaceAll(RegExp(r'[?&]ed=\d+'), '');
        if (p.contains('&') && !p.contains('?')) p = p.replaceFirst('&', '?');
        if (p.isEmpty) p = '/';
      }
      t['path'] = p;
      if (host.isNotEmpty) t['headers'] = {'Host': host};
      return t;
    case 'grpc':
      return {
        'type': 'grpc',
        'service_name': _firstNonEmpty([q['serviceName'], q['path']]) ?? '',
      };
    case 'http':
    case 'h2':
      return {
        'type': 'http',
        if (host.isNotEmpty) 'host': host.split(','),
        'path': path.isEmpty ? '/' : path,
      };
    case 'httpupgrade':
      return {
        'type': 'httpupgrade',
        if (host.isNotEmpty) 'host': host,
        'path': path.isEmpty ? '/' : path,
      };
    default:
      throw UnsupportedLink('transport=$type');
  }
}

String _fallbackName(String protocol, String host, int port) =>
    '$protocol $host:$port';

// ---------------------------------------------------------------- protocols

ParsedServer _vless(_Link l) {
  final uuid = _decode(l.userInfo);
  if (uuid.isEmpty) throw const FormatException('no uuid');
  final enc = l.q['encryption'];
  if (enc != null && enc.isNotEmpty && enc != 'none') {
    throw UnsupportedLink('vless encryption=$enc');
  }
  final port = l.port;
  final tls = _tls(l.q, l.host, defaultSecurity: 'none');
  final transport = _transport(l.q, l.host);
  final cfg = <String, dynamic>{
    'type': 'vless',
    'server': l.host,
    'server_port': port,
    'uuid': uuid,
    'packet_encoding': 'xudp',
  };
  final flow = l.q['flow'];
  if (flow != null && flow.isNotEmpty && tls != null) cfg['flow'] = flow;
  if (tls != null) cfg['tls'] = tls;
  if (transport != null) cfg['transport'] = transport;
  return ParsedServer(
    name: l.fragment.isNotEmpty
        ? l.fragment
        : _fallbackName('vless', l.host, port),
    protocol: 'vless',
    host: l.host,
    port: port,
    config: cfg,
  );
}

ParsedServer _vmessFromMap(Map<String, dynamic> j) {
  final add = '${j['add'] ?? ''}'.trim();
  if (add.isEmpty) throw const FormatException('no address');
  final port = _port('${j['port'] ?? ''}');
  final id = '${j['id'] ?? ''}'.trim();
  if (id.isEmpty) throw const FormatException('no uuid');
  final net = '${j['net'] ?? 'tcp'}'.toLowerCase();
  final q = <String, String>{
    'type': net.isEmpty ? 'tcp' : net,
    'host': '${j['host'] ?? ''}',
    'path': '${j['path'] ?? ''}',
    'headerType': '${j['type'] ?? 'none'}',
    'security': '${j['tls'] ?? ''}'.toLowerCase() == 'tls' ? 'tls' : 'none',
    'sni': '${j['sni'] ?? ''}',
    'alpn': '${j['alpn'] ?? ''}',
    'fp': '${j['fp'] ?? ''}',
  };
  if (net == 'grpc') q['serviceName'] = '${j['path'] ?? ''}';
  final tls = _tls(q, add, defaultSecurity: 'none');
  final transport = _transport(q, add);
  final scy = '${j['scy'] ?? 'auto'}';
  final cfg = <String, dynamic>{
    'type': 'vmess',
    'server': add,
    'server_port': port,
    'uuid': id,
    'security': scy.isEmpty ? 'auto' : scy,
    'alter_id': int.tryParse('${j['aid'] ?? 0}') ?? 0,
  };
  if (tls != null) cfg['tls'] = tls;
  if (transport != null) cfg['transport'] = transport;
  final ps = '${j['ps'] ?? ''}'.trim();
  return ParsedServer(
    name: ps.isNotEmpty ? ps : _fallbackName('vmess', add, port),
    protocol: 'vmess',
    host: add,
    port: port,
    config: cfg,
  );
}

ParsedServer _vmess(String raw) {
  final body = raw.substring(raw.indexOf('://') + 3);
  // Newer URI form: vmess://uuid@host:port?...
  if (body.contains('@') && body.contains(':') && !body.startsWith('ey')) {
    final l = _split(raw);
    final port = l.port;
    final tls = _tls(l.q, l.host, defaultSecurity: 'none');
    final transport = _transport(l.q, l.host);
    final cfg = <String, dynamic>{
      'type': 'vmess',
      'server': l.host,
      'server_port': port,
      'uuid': _decode(l.userInfo),
      'security': l.q['encryption'] ?? 'auto',
      'alter_id': 0,
    };
    if (tls != null) cfg['tls'] = tls;
    if (transport != null) cfg['transport'] = transport;
    return ParsedServer(
      name: l.fragment.isNotEmpty
          ? l.fragment
          : _fallbackName('vmess', l.host, port),
      protocol: 'vmess',
      host: l.host,
      port: port,
      config: cfg,
    );
  }
  var payload = body;
  final h = payload.indexOf('#');
  if (h >= 0) payload = payload.substring(0, h);
  final decoded = _b64Decode(payload);
  if (decoded == null) throw const FormatException('bad vmess base64');
  final j = jsonDecode(decoded);
  if (j is! Map) throw const FormatException('bad vmess json');
  return _vmessFromMap(Map<String, dynamic>.from(j));
}

ParsedServer _trojan(_Link l) {
  final pw = _decode(l.userInfo);
  if (pw.isEmpty) throw const FormatException('no password');
  final port = l.port;
  final tls = _tls(l.q, l.host, defaultSecurity: 'tls');
  final transport = _transport(l.q, l.host);
  final cfg = <String, dynamic>{
    'type': 'trojan',
    'server': l.host,
    'server_port': port,
    'password': pw,
  };
  if (tls != null) cfg['tls'] = tls;
  if (transport != null) cfg['transport'] = transport;
  return ParsedServer(
    name: l.fragment.isNotEmpty
        ? l.fragment
        : _fallbackName('trojan', l.host, port),
    protocol: 'trojan',
    host: l.host,
    port: port,
    config: cfg,
  );
}

ParsedServer _ss(String raw) {
  var rest = raw.substring(raw.indexOf('://') + 3);
  var name = '';
  final h = rest.indexOf('#');
  if (h >= 0) {
    name = _decode(rest.substring(h + 1));
    rest = rest.substring(0, h);
  }
  String? query;
  final qi = rest.indexOf('?');
  if (qi >= 0) {
    query = rest.substring(qi + 1);
    rest = rest.substring(0, qi);
  }
  rest = rest.replaceAll(RegExp(r'/+$'), '');

  String userInfo;
  String hostPort;
  if (rest.contains('@')) {
    final at = rest.lastIndexOf('@');
    final u = rest.substring(0, at);
    hostPort = rest.substring(at + 1);
    if (u.contains(':')) {
      userInfo = _decode(u);
    } else {
      final d = _b64Decode(u);
      if (d == null || !d.contains(':')) {
        throw const FormatException('bad ss userinfo');
      }
      userInfo = d;
    }
  } else {
    final d = _b64Decode(rest);
    if (d == null || !d.contains('@')) {
      throw const FormatException('bad ss base64');
    }
    final at = d.lastIndexOf('@');
    userInfo = d.substring(0, at);
    hostPort = d.substring(at + 1);
  }
  final colon = userInfo.indexOf(':');
  if (colon <= 0) throw const FormatException('bad ss userinfo');
  final method = userInfo.substring(0, colon);
  final password = userInfo.substring(colon + 1);
  final hp = _hostPort(hostPort);
  if (hp.host.isEmpty) throw const FormatException('empty host');
  final port = _port(hp.port);

  final cfg = <String, dynamic>{
    'type': 'shadowsocks',
    'server': hp.host,
    'server_port': port,
    'method': method,
    'password': password,
  };
  final plugin = _query(query)['plugin'];
  if (plugin != null && plugin.isNotEmpty) {
    final semi = plugin.indexOf(';');
    final pName = semi >= 0 ? plugin.substring(0, semi) : plugin;
    final pOpts = semi >= 0 ? plugin.substring(semi + 1) : '';
    if (pName.startsWith('obfs')) {
      cfg['plugin'] = 'obfs-local';
    } else if (pName.contains('v2ray')) {
      cfg['plugin'] = 'v2ray-plugin';
    } else {
      throw UnsupportedLink('ss plugin $pName');
    }
    if (pOpts.isNotEmpty) cfg['plugin_opts'] = pOpts;
  }
  return ParsedServer(
    name: name.isNotEmpty ? name : _fallbackName('ss', hp.host, port),
    protocol: 'ss',
    host: hp.host,
    port: port,
    config: cfg,
  );
}

ParsedServer _hy2(_Link l) {
  final pw = _decode(l.userInfo);
  if (pw.isEmpty) throw const FormatException('no password');
  final port = l.portOr(443);
  final tls = <String, dynamic>{
    'enabled': true,
    'server_name': _firstNonEmpty([l.q['sni'], l.q['peer']]) ?? l.host,
    'alpn': ['h3'],
  };
  if (_truthy(l.q['insecure']) || _truthy(l.q['allowInsecure'])) {
    tls['insecure'] = true;
  }
  final cfg = <String, dynamic>{
    'type': 'hysteria2',
    'server': l.host,
    'password': pw,
    'tls': tls,
  };
  final mport = l.q['mport'];
  if (mport != null && mport.isNotEmpty) {
    cfg['server_ports'] = mport
        .split(',')
        .map((e) => e.trim().replaceAll('-', ':'))
        .where((e) => e.isNotEmpty)
        .toList();
  } else {
    cfg['server_port'] = port;
  }
  final obfs = l.q['obfs'];
  if (obfs != null && obfs.isNotEmpty) {
    if (obfs != 'salamander') throw UnsupportedLink('hy2 obfs=$obfs');
    cfg['obfs'] = {
      'type': 'salamander',
      'password': l.q['obfs-password'] ?? '',
    };
  }
  return ParsedServer(
    name: l.fragment.isNotEmpty
        ? l.fragment
        : _fallbackName('hy2', l.host, port),
    protocol: 'hy2',
    host: l.host,
    port: port,
    config: cfg,
  );
}

ParsedServer _tuic(_Link l) {
  final u = _decode(l.userInfo);
  final c = u.indexOf(':');
  if (c <= 0) throw const FormatException('bad tuic userinfo');
  final port = l.port;
  final alpn = (l.q['alpn'] ?? 'h3')
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  final tls = <String, dynamic>{
    'enabled': true,
    'server_name': _firstNonEmpty([l.q['sni']]) ?? l.host,
    'alpn': alpn.isEmpty ? ['h3'] : alpn,
  };
  if (_truthy(l.q['allow_insecure']) ||
      _truthy(l.q['allowInsecure']) ||
      _truthy(l.q['insecure'])) {
    tls['insecure'] = true;
  }
  final cfg = <String, dynamic>{
    'type': 'tuic',
    'server': l.host,
    'server_port': port,
    'uuid': u.substring(0, c),
    'password': u.substring(c + 1),
    'congestion_control': l.q['congestion_control'] ?? 'bbr',
    'udp_relay_mode': l.q['udp_relay_mode'] ?? 'native',
    'tls': tls,
  };
  return ParsedServer(
    name: l.fragment.isNotEmpty
        ? l.fragment
        : _fallbackName('tuic', l.host, port),
    protocol: 'tuic',
    host: l.host,
    port: port,
    config: cfg,
  );
}

List<String> _wgAddresses(String raw) {
  final out = <String>[];
  for (final part in raw.split(',')) {
    final a = part.trim();
    if (a.isEmpty) continue;
    if (a.contains('/')) {
      out.add(a);
    } else {
      out.add(a.contains(':') ? '$a/128' : '$a/32');
    }
  }
  return out;
}

ParsedServer _wgBuild({
  required String name,
  required String host,
  required int port,
  required String privateKey,
  required String publicKey,
  String? preShared,
  required List<String> addresses,
  int? mtu,
  List<int>? reserved,
  List<String>? allowed,
}) {
  if (privateKey.isEmpty || publicKey.isEmpty) {
    throw const FormatException('missing wireguard key');
  }
  if (addresses.isEmpty) {
    throw const FormatException('missing wireguard address');
  }
  final peer = <String, dynamic>{
    'address': host,
    'port': port,
    'public_key': publicKey,
    'allowed_ips': (allowed == null || allowed.isEmpty)
        ? ['0.0.0.0/0', '::/0']
        : allowed,
  };
  if (preShared != null && preShared.isNotEmpty) {
    peer['pre_shared_key'] = preShared;
  }
  if (reserved != null && reserved.length == 3) peer['reserved'] = reserved;
  final cfg = <String, dynamic>{
    'type': 'wireguard',
    'address': addresses,
    'private_key': privateKey,
    'mtu': mtu ?? 1280,
    'peers': [peer],
  };
  return ParsedServer(
    name: name.isNotEmpty ? name : _fallbackName('wg', host, port),
    protocol: 'wg',
    host: host,
    port: port,
    config: cfg,
    isEndpoint: true,
  );
}

ParsedServer _wgLink(String raw) {
  var rest = raw.substring(raw.indexOf('://') + 3);
  var name = '';
  final h = rest.indexOf('#');
  if (h >= 0) {
    name = _decode(rest.substring(h + 1));
    rest = rest.substring(0, h);
  }
  String? qs;
  final qi = rest.indexOf('?');
  if (qi >= 0) {
    qs = rest.substring(qi + 1);
    rest = rest.substring(0, qi);
  }
  rest = rest.replaceAll(RegExp(r'/+$'), '');
  final at = rest.lastIndexOf('@');
  if (at <= 0) throw const FormatException('bad wireguard link');
  final privateKey = _decode(rest.substring(0, at));
  final hp = _hostPort(rest.substring(at + 1));
  final port = _port(hp.port);
  final q = _query(qs);
  final reservedRaw = q['reserved'];
  List<int>? reserved;
  if (reservedRaw != null && reservedRaw.isNotEmpty) {
    reserved = reservedRaw
        .split(',')
        .map((e) => int.tryParse(e.trim()))
        .whereType<int>()
        .toList();
  }
  return _wgBuild(
    name: name,
    host: hp.host,
    port: port,
    privateKey: privateKey,
    publicKey:
        _firstNonEmpty([q['publickey'], q['publicKey'], q['public_key']]) ?? '',
    preShared: _firstNonEmpty([
      q['presharedkey'],
      q['preSharedKey'],
      q['psk'],
      q['pre_shared_key'],
    ]),
    addresses: _wgAddresses(_firstNonEmpty([q['address'], q['ip']]) ?? ''),
    mtu: int.tryParse(q['mtu'] ?? ''),
    reserved: reserved,
  );
}

/// Standard WireGuard .conf text.
ParsedServer parseWireGuardConf(String text, {String name = ''}) {
  final iface = <String, String>{};
  final peer = <String, String>{};
  Map<String, String>? cur;
  for (final line in text.split(RegExp(r'[\r\n]+'))) {
    final t = line.trim();
    if (t.isEmpty || t.startsWith('#') || t.startsWith(';')) continue;
    final lower = t.toLowerCase();
    if (lower == '[interface]') {
      cur = iface;
      continue;
    }
    if (lower == '[peer]') {
      cur = peer;
      continue;
    }
    final eq = t.indexOf('=');
    if (eq < 0 || cur == null) continue;
    cur[t.substring(0, eq).trim().toLowerCase()] = t.substring(eq + 1).trim();
  }
  final endpoint = peer['endpoint'];
  if (endpoint == null || endpoint.isEmpty) {
    throw const FormatException('wireguard: no Endpoint');
  }
  final hp = _hostPort(endpoint);
  List<int>? reserved;
  final res = iface['reserved'] ?? peer['reserved'];
  if (res != null && res.isNotEmpty) {
    reserved = res
        .split(',')
        .map((e) => int.tryParse(e.trim()))
        .whereType<int>()
        .toList();
  }
  return _wgBuild(
    name: name,
    host: hp.host,
    port: _port(hp.port),
    privateKey: iface['privatekey'] ?? '',
    publicKey: peer['publickey'] ?? '',
    preShared: peer['presharedkey'],
    addresses: _wgAddresses(iface['address'] ?? ''),
    mtu: int.tryParse(iface['mtu'] ?? ''),
    reserved: reserved,
    allowed: (peer['allowedips'] ?? '')
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(),
  );
}

// ---------------------------------------------------------------- entry points

/// Parses ONE share link. Throws FormatException / UnsupportedLink.
ParsedServer parseLink(String raw) {
  final line = raw.trim();
  final idx = line.indexOf('://');
  if (idx <= 0) throw const FormatException('not a link');
  final scheme = line.substring(0, idx).toLowerCase();
  switch (scheme) {
    case 'vless':
      return _vless(_split(line));
    case 'vmess':
      return _vmess(line);
    case 'trojan':
      return _trojan(_split(line));
    case 'ss':
      return _ss(line);
    case 'hysteria2':
    case 'hy2':
      return _hy2(_split(line));
    case 'tuic':
      return _tuic(_split(line));
    case 'wireguard':
    case 'wg':
      return _wgLink(line);
    case 'hysteria':
      throw UnsupportedLink('hysteria v1 (use hy2)');
    case 'ssr':
      throw UnsupportedLink('ssr');
    default:
      throw UnsupportedLink('$scheme://');
  }
}

const _jsonProxyTypes = {
  'vless',
  'vmess',
  'trojan',
  'shadowsocks',
  'hysteria2',
  'hysteria',
  'tuic',
  'anytls',
  'shadowtls',
  'socks',
  'http',
  'naive',
};

ParsedServer? _fromJsonOutbound(
  Map<String, dynamic> o, {
  required bool endpoint,
}) {
  final type = '${o['type'] ?? ''}';
  if (endpoint) {
    if (type != 'wireguard') return null;
  } else if (!_jsonProxyTypes.contains(type)) {
    return null;
  }
  final cfg = Map<String, dynamic>.from(o);
  final tag = '${cfg.remove('tag') ?? ''}';
  var host = '${cfg['server'] ?? ''}';
  var port = int.tryParse('${cfg['server_port'] ?? ''}') ?? 0;
  if (endpoint) {
    final peers = cfg['peers'];
    if (peers is List && peers.isNotEmpty && peers.first is Map) {
      final p = peers.first as Map;
      host = '${p['address'] ?? ''}';
      port = int.tryParse('${p['port'] ?? ''}') ?? 0;
    }
  }
  if (host.isEmpty) return null;
  return ParsedServer(
    name: tag.isNotEmpty ? tag : _fallbackName(type, host, port),
    protocol: endpoint ? 'wg' : (type == 'shadowsocks' ? 'ss' : type),
    host: host,
    port: port,
    config: cfg,
    isEndpoint: endpoint,
  );
}

ParseResult _parseJson(String text) {
  final servers = <ParsedServer>[];
  final skipped = <String>[];
  dynamic j;
  try {
    j = jsonDecode(text);
  } catch (_) {
    return const ParseResult([], ['invalid JSON']);
  }
  void fromList(dynamic list, {required bool endpoint}) {
    if (list is! List) return;
    for (final o in list) {
      if (o is! Map) continue;
      final p = _fromJsonOutbound(
        Map<String, dynamic>.from(o),
        endpoint: endpoint,
      );
      if (p != null) servers.add(p);
    }
  }

  if (j is Map) {
    fromList(j['outbounds'], endpoint: false);
    fromList(j['endpoints'], endpoint: true);
  } else if (j is List) {
    fromList(j, endpoint: false);
  }
  if (servers.isEmpty) skipped.add('no usable servers in JSON');
  return ParseResult(servers, skipped);
}

/// Parses anything a user may paste: one link, many links, a base64
/// subscription body, sing-box JSON, or a WireGuard .conf file.
ParseResult parseServers(String text, {int depth = 0}) {
  final servers = <ParsedServer>[];
  final skipped = <String>[];
  final t = text.trim();
  if (t.isEmpty) return const ParseResult([], ['empty']);

  final isWgConf = t.toLowerCase().contains('[interface]');
  if (!isWgConf && (t.startsWith('{') || t.startsWith('['))) {
    return _parseJson(t);
  }
  if (isWgConf) {
    try {
      servers.add(parseWireGuardConf(t));
    } on FormatException catch (e) {
      skipped.add(e.message);
    }
    return ParseResult(servers, skipped);
  }
  if (t.contains('://')) {
    for (final rawLine in t.split(RegExp(r'[\r\n]+'))) {
      final line = rawLine.trim();
      if (line.isEmpty || !line.contains('://')) continue;
      try {
        servers.add(parseLink(line));
      } on UnsupportedLink catch (e) {
        skipped.add('unsupported: ${e.reason}');
      } on FormatException catch (e) {
        skipped.add('bad link: ${e.message}');
      } catch (_) {
        skipped.add('bad link');
      }
    }
    if (servers.isEmpty && skipped.isEmpty) skipped.add('no links found');
    return ParseResult(servers, skipped);
  }
  if (t.contains('proxies:')) {
    return const ParseResult([], [
      'Clash YAML is not supported; use a link or base64 subscription',
    ]);
  }
  if (depth < 2) {
    final d = _b64Decode(t);
    if (d != null && d.trim().isNotEmpty) {
      return parseServers(d, depth: depth + 1);
    }
  }
  return const ParseResult([], ['unrecognised format']);
}
