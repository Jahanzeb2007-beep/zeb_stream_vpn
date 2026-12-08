// Pure Dart: builds the sing-box JSON (format 1.12+ / 1.14) the engine runs.
import 'dart:convert';

enum DnsProvider { cloudflare, google, quad9, adguard, custom }

enum DnsTransport { doh, dot }

class DnsInfo {
  final String ip;
  final String hostname;
  const DnsInfo(this.ip, this.hostname);
}

const Map<DnsProvider, DnsInfo> dnsProviders = {
  DnsProvider.cloudflare: DnsInfo('1.1.1.1', 'cloudflare-dns.com'),
  DnsProvider.google: DnsInfo('8.8.8.8', 'dns.google'),
  DnsProvider.quad9: DnsInfo('9.9.9.9', 'dns.quad9.net'),
  DnsProvider.adguard: DnsInfo('94.140.14.14', 'dns.adguard-dns.com'),
};

class BuildServer {
  /// Unique, stable tag (the server id).
  final String tag;
  final Map<String, dynamic> config;
  final bool isEndpoint;
  const BuildServer(this.tag, this.config, {this.isEndpoint = false});
}

class ConfigOptions {
  final DnsProvider dnsProvider;
  final DnsTransport dnsTransport;
  final String customDns;
  final bool blockQuic;
  final bool ipv6;
  final int mtu;
  final String testUrl;

  const ConfigOptions({
    this.dnsProvider = DnsProvider.cloudflare,
    this.dnsTransport = DnsTransport.doh,
    this.customDns = '',
    this.blockQuic = false,
    this.ipv6 = false,
    this.mtu = 9000,
    this.testUrl = 'https://www.gstatic.com/generate_204',
  });
}

const String kProxyGroup = 'proxy';
const String kAutoGroup = 'auto';

Map<String, dynamic> _remoteDns(ConfigOptions o) {
  if (o.dnsProvider == DnsProvider.custom) {
    final c = o.customDns.trim();
    if (c.isNotEmpty) {
      return {
        'type': 'udp',
        'tag': 'dns-remote',
        'server': c,
        'detour': kProxyGroup,
      };
    }
  }
  final info =
      dnsProviders[o.dnsProvider] ?? dnsProviders[DnsProvider.cloudflare]!;
  if (o.dnsTransport == DnsTransport.dot) {
    return {
      'type': 'tls',
      'tag': 'dns-remote',
      'server': info.ip,
      'tls': {'enabled': true, 'server_name': info.hostname},
      'detour': kProxyGroup,
    };
  }
  return {
    'type': 'https',
    'tag': 'dns-remote',
    'server': info.ip,
    'path': '/dns-query',
    'tls': {'enabled': true, 'server_name': info.hostname},
    'detour': kProxyGroup,
  };
}

/// [selectedTag] null => automatic (fastest by latency test).
Map<String, dynamic> buildConfigMap({
  required List<BuildServer> servers,
  String? selectedTag,
  ConfigOptions options = const ConfigOptions(),
}) {
  if (servers.isEmpty) throw StateError('No servers');
  final tags = servers.map((s) => s.tag).toList();
  final outbounds = <Map<String, dynamic>>[];
  final endpoints = <Map<String, dynamic>>[];
  for (final s in servers) {
    final c = Map<String, dynamic>.from(s.config)..['tag'] = s.tag;
    (s.isEndpoint ? endpoints : outbounds).add(c);
  }
  final defaultTag = (selectedTag != null && tags.contains(selectedTag))
      ? selectedTag
      : kAutoGroup;

  outbounds.addAll([
    {
      'type': 'urltest',
      'tag': kAutoGroup,
      'outbounds': tags,
      'url': options.testUrl,
      'interval': '3m',
      'tolerance': 50,
      'idle_timeout': '30m',
    },
    {
      'type': 'selector',
      'tag': kProxyGroup,
      'outbounds': [kAutoGroup, ...tags],
      'default': defaultTag,
    },
    {'type': 'direct', 'tag': 'direct'},
  ]);

  final routeRules = <Map<String, dynamic>>[
    {'action': 'sniff'},
    {'protocol': 'dns', 'action': 'hijack-dns'},
    if (options.blockQuic) {'network': 'udp', 'port': 443, 'action': 'reject'},
    {'ip_is_private': true, 'outbound': 'direct'},
  ];

  return {
    'log': {'level': 'warn', 'timestamp': true},
    'dns': {
      'servers': [
        _remoteDns(options),
        {'type': 'local', 'tag': 'dns-local'},
      ],
      'final': 'dns-remote',
      'strategy': options.ipv6 ? 'prefer_ipv4' : 'ipv4_only',
    },
    'inbounds': [
      {
        'type': 'tun',
        'tag': 'tun-in',
        'address': ['172.19.0.1/30', if (options.ipv6) 'fdfe:dcba:9876::1/126'],
        'mtu': options.mtu,
        'auto_route': true,
        'stack': 'mixed',
      },
    ],
    'outbounds': outbounds,
    if (endpoints.isNotEmpty) 'endpoints': endpoints,
    'route': {
      'rules': routeRules,
      'final': kProxyGroup,
      'auto_detect_interface': true,
      'default_domain_resolver': 'dns-local',
    },
  };
}

String buildConfigJson({
  required List<BuildServer> servers,
  String? selectedTag,
  ConfigOptions options = const ConfigOptions(),
}) => const JsonEncoder.withIndent('  ').convert(
  buildConfigMap(servers: servers, selectedTag: selectedTag, options: options),
);
