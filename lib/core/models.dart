// Pure Dart models, serialisable to JSON.
import 'dart:convert';

import 'config_builder.dart';
import 'link_parser.dart';

/// Default package that is allowed to use the VPN (editable in Settings).
const String kDefaultTargetPackage = 'com.zeb.player';

String _fnv(String s) {
  var h = 0x811c9dc5;
  for (final b in utf8.encode(s)) {
    h ^= b;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(36);
}

class ServerProfile {
  /// Deterministic id derived from the outbound config (stable on refresh).
  final String id;
  final String name;
  final String protocol;
  final String host;
  final int port;
  final Map<String, dynamic> config;
  final bool isEndpoint;
  final String? subscriptionId;

  const ServerProfile({
    required this.id,
    required this.name,
    required this.protocol,
    required this.host,
    required this.port,
    required this.config,
    this.isEndpoint = false,
    this.subscriptionId,
  });

  factory ServerProfile.fromParsed(ParsedServer p, {String? subscriptionId}) {
    final canon = jsonEncode(p.config);
    return ServerProfile(
      id: 's${_fnv(canon)}${canon.length.toRadixString(36)}',
      name: p.name,
      protocol: p.protocol,
      host: p.host,
      port: p.port,
      config: p.config,
      isEndpoint: p.isEndpoint,
      subscriptionId: subscriptionId,
    );
  }

  /// UDP based protocols cannot be pinged with a plain TCP connect.
  bool get tcpTestable =>
      protocol != 'hy2' && protocol != 'tuic' && protocol != 'wg';

  BuildServer toBuild() => BuildServer(id, config, isEndpoint: isEndpoint);

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'protocol': protocol,
    'host': host,
    'port': port,
    'config': config,
    'isEndpoint': isEndpoint,
    if (subscriptionId != null) 'sub': subscriptionId,
  };

  factory ServerProfile.fromJson(Map<String, dynamic> j) => ServerProfile(
    id: '${j['id']}',
    name: '${j['name']}',
    protocol: '${j['protocol']}',
    host: '${j['host']}',
    port: (j['port'] as num?)?.toInt() ?? 0,
    config: Map<String, dynamic>.from(j['config'] as Map),
    isEndpoint: j['isEndpoint'] == true,
    subscriptionId: j['sub'] as String?,
  );
}

class Subscription {
  final String id;
  final String name;
  final String url;
  final DateTime? updated;
  const Subscription({
    required this.id,
    required this.name,
    required this.url,
    this.updated,
  });

  Subscription copyWith({DateTime? updated}) => Subscription(
    id: id,
    name: name,
    url: url,
    updated: updated ?? this.updated,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    if (updated != null) 'updated': updated!.millisecondsSinceEpoch,
  };

  factory Subscription.fromJson(Map<String, dynamic> j) => Subscription(
    id: '${j['id']}',
    name: '${j['name']}',
    url: '${j['url']}',
    updated: j['updated'] is num
        ? DateTime.fromMillisecondsSinceEpoch((j['updated'] as num).toInt())
        : null,
  );
}

class AppSettings {
  /// true: only [targetPackage] is routed through the VPN.
  final bool perApp;
  final String targetPackage;
  final DnsProvider dnsProvider;
  final DnsTransport dnsTransport;
  final String customDns;
  final bool blockQuic;
  final bool ipv6;
  final bool killSwitch;

  const AppSettings({
    this.perApp = true,
    this.targetPackage = kDefaultTargetPackage,
    this.dnsProvider = DnsProvider.cloudflare,
    this.dnsTransport = DnsTransport.doh,
    this.customDns = '',
    this.blockQuic = false,
    this.ipv6 = false,
    this.killSwitch = false,
  });

  AppSettings copyWith({
    bool? perApp,
    String? targetPackage,
    DnsProvider? dnsProvider,
    DnsTransport? dnsTransport,
    String? customDns,
    bool? blockQuic,
    bool? ipv6,
    bool? killSwitch,
  }) => AppSettings(
    perApp: perApp ?? this.perApp,
    targetPackage: targetPackage ?? this.targetPackage,
    dnsProvider: dnsProvider ?? this.dnsProvider,
    dnsTransport: dnsTransport ?? this.dnsTransport,
    customDns: customDns ?? this.customDns,
    blockQuic: blockQuic ?? this.blockQuic,
    ipv6: ipv6 ?? this.ipv6,
    killSwitch: killSwitch ?? this.killSwitch,
  );

  ConfigOptions toConfigOptions() => ConfigOptions(
    dnsProvider: dnsProvider,
    dnsTransport: dnsTransport,
    customDns: customDns,
    blockQuic: blockQuic,
    ipv6: ipv6,
  );

  Map<String, dynamic> toJson() => {
    'perApp': perApp,
    'targetPackage': targetPackage,
    'dnsProvider': dnsProvider.name,
    'dnsTransport': dnsTransport.name,
    'customDns': customDns,
    'blockQuic': blockQuic,
    'ipv6': ipv6,
    'killSwitch': killSwitch,
  };

  factory AppSettings.fromJson(Map<String, dynamic> j) {
    DnsProvider prov = DnsProvider.cloudflare;
    for (final p in DnsProvider.values) {
      if (p.name == j['dnsProvider']) prov = p;
    }
    DnsTransport tr = DnsTransport.doh;
    for (final t in DnsTransport.values) {
      if (t.name == j['dnsTransport']) tr = t;
    }
    final pkg = '${j['targetPackage'] ?? ''}'.trim();
    return AppSettings(
      perApp: j['perApp'] != false,
      targetPackage: pkg.isEmpty ? kDefaultTargetPackage : pkg,
      dnsProvider: prov,
      dnsTransport: tr,
      customDns: '${j['customDns'] ?? ''}',
      blockQuic: j['blockQuic'] == true,
      ipv6: j['ipv6'] == true,
      killSwitch: j['killSwitch'] == true,
    );
  }
}
