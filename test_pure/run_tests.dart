// Run: dart run test_pure/run_tests.dart [outDir]
// Parses sample links, checks results and writes sing-box configs to outDir
// so they can be validated with `sing-box check -c file.json`.
import 'dart:convert';
import 'dart:io';

import '../lib/core/config_builder.dart';
import '../lib/core/link_parser.dart';

int failures = 0;
void expect(bool cond, String msg) {
  if (!cond) {
    failures++;
    stderr.writeln('FAIL: $msg');
  }
}

String b64(String s) => base64.encode(utf8.encode(s));

void main(List<String> args) {
  final out = args.isNotEmpty ? args[0] : 'out';
  Directory(out).createSync(recursive: true);

  final vmessJson = jsonEncode({
    'v': '2',
    'ps': 'VM WS',
    'add': 'vm.example.com',
    'port': '443',
    'id': '11111111-2222-3333-4444-555555555555',
    'aid': '0',
    'scy': 'auto',
    'net': 'ws',
    'type': 'none',
    'host': 'cdn.example.com',
    'path': '/ws?ed=2048',
    'tls': 'tls',
    'sni': 'cdn.example.com',
    'fp': 'chrome',
  });

  final samples = <String, String>{
    'vless-reality': 'vless://11111111-2222-3333-4444-555555555555@1.2.3.4:443?encryption=none&flow=xtls-rprx-vision&security=reality&sni=www.microsoft.com&fp=chrome&pbk=AbCdEfGhIjKlMnOpQrStUvWxYz0123456789_-AbCdE&sid=ab12cd34&type=tcp#VLESS%20Reality',
    'vless-ws-tls': 'vless://11111111-2222-3333-4444-555555555555@v.example.com:443?encryption=none&security=tls&sni=v.example.com&type=ws&host=v.example.com&path=%2Fvl%3Fed%3D2048#VLESS WS',
    'vless-grpc': 'vless://11111111-2222-3333-4444-555555555555@g.example.com:443?security=tls&type=grpc&serviceName=gsvc#gRPC',
    'vmess': 'vmess://${b64(vmessJson)}',
    'trojan': 'trojan://pa%24%24word@t.example.com:443?security=tls&sni=t.example.com&type=tcp#Trojan',
    'trojan-ws': 'trojan://secret@t2.example.com:443?type=ws&path=/tr&host=t2.example.com#TrojanWS',
    'ss-sip002':
        'ss://${b64('chacha20-ietf-poly1305:pass123')}@5.6.7.8:8388#SS%20SIP002',
    'ss-legacy': 'ss://${b64('aes-256-gcm:pw@9.9.9.9:8443')}#SS Legacy',
    'ss-plugin':
        'ss://${b64('aes-128-gcm:pw')}@5.6.7.8:8388/?plugin=obfs-local%3Bobfs%3Dhttp%3Bobfs-host%3Dbing.com#SS obfs',
    'hy2': 'hy2://authpass@h.example.com:443?sni=h.example.com&insecure=0&obfs=salamander&obfs-password=obfspw#Hy2',
    'hy2-mport': 'hysteria2://authpass@h.example.com:443?sni=h.example.com&mport=20000-30000#Hy2 ports',
    'tuic': 'tuic://11111111-2222-3333-4444-555555555555:tpass@u.example.com:443?congestion_control=bbr&udp_relay_mode=native&alpn=h3&sni=u.example.com#TUIC',
    'wg-link':
        'wireguard://${Uri.encodeComponent('yAnz5TF+lXXJte14tji3zlMNq+hd2rYUIgJBgB3fBmk=')}@162.159.192.1:2408?publickey=${Uri.encodeComponent('bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo=')}&address=172.16.0.2/32,2606:4700:110:8a36::2/128&mtu=1280&reserved=1,2,3#WARP',
  };

  final servers = <BuildServer>[];
  var i = 0;
  samples.forEach((name, link) {
    try {
      final p = parseLink(link);
      expect(p.host.isNotEmpty && p.port > 0, '$name host/port');
      final tag = 's${i++}';
      servers.add(BuildServer(tag, p.config, isEndpoint: p.isEndpoint));
      // one config per server so each can be checked individually
      final cfg = buildConfigJson(
        servers: [BuildServer(tag, p.config, isEndpoint: p.isEndpoint)],
      );
      File('$out/$name.json').writeAsStringSync(cfg);
      stdout.writeln(
        'ok   $name -> ${p.name} (${p.protocol}, ${p.host}:${p.port})',
      );
    } catch (e) {
      failures++;
      stderr.writeln('FAIL parse $name: $e');
    }
  });

  // Specific checks
  final reality = parseLink(samples['vless-reality']!);
  expect(reality.config['flow'] == 'xtls-rprx-vision', 'reality flow');
  expect((reality.config['tls'] as Map)['reality'] != null, 'reality block');
  final vws = parseLink(samples['vless-ws-tls']!);
  final tr = vws.config['transport'] as Map;
  expect(
    tr['path'] == '/vl' && tr['max_early_data'] == 2048,
    'ws early data: $tr',
  );
  final vm = parseLink(samples['vmess']!);
  expect((vm.config['transport'] as Map)['path'] == '/ws', 'vmess ws path');
  expect(
    parseLink(samples['trojan']!).config['password'] == 'pa\$\$word',
    'trojan pw decode',
  );
  expect(parseLink(samples['ss-legacy']!).host == '9.9.9.9', 'ss legacy host');
  expect(
    parseLink(samples['ss-plugin']!).config['plugin'] == 'obfs-local',
    'ss plugin',
  );
  final hp = parseLink(samples['hy2-mport']!);
  expect(
    hp.config['server_ports'] is List && !hp.config.containsKey('server_port'),
    'hy2 mport',
  );
  expect(parseLink(samples['wg-link']!).isEndpoint, 'wg endpoint');

  // Whole-subscription parsing (base64 body of lines)
  final body = b64(samples.values.join('\n'));
  final res = parseServers(body);
  expect(
    res.servers.length == samples.length,
    'subscription base64 count ${res.servers.length}',
  );
  final res2 = parseServers(samples.values.join('\n'));
  expect(res2.servers.length == samples.length, 'plain list count');

  // Unsupported things are skipped, not crashed
  final bad = parseServers(
    'vless://u@h.com:443?type=xhttp&security=tls#x\nfoo://bar\nnot a link',
  );
  expect(
    bad.servers.isEmpty && bad.skipped.length == 2,
    'skips ${bad.skipped}',
  );

  // WireGuard .conf
  const conf = '''
[Interface]
PrivateKey = yAnz5TF+lXXJte14tji3zlMNq+hd2rYUIgJBgB3fBmk=
Address = 10.0.0.2/32
DNS = 1.1.1.1
MTU = 1280
[Peer]
PublicKey = bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo=
AllowedIPs = 0.0.0.0/0
Endpoint = 203.0.113.5:51820
''';
  final wgc = parseServers(conf);
  expect(wgc.servers.length == 1 && wgc.servers.first.isEndpoint, 'wg conf');
  if (wgc.servers.isNotEmpty) {
    File('$out/wg-conf.json').writeAsStringSync(
      buildConfigJson(
        servers: [
          BuildServer('w0', wgc.servers.first.config, isEndpoint: true),
        ],
      ),
    );
  }

  // JSON import
  final js = parseServers(
    jsonEncode({
      'outbounds': [
        {'type': 'direct', 'tag': 'direct'},
        {
          'type': 'trojan',
          'tag': 'J1',
          'server': 'j.example.com',
          'server_port': 443,
          'password': 'x',
          'tls': {'enabled': true},
        },
      ],
    }),
  );
  expect(
    js.servers.length == 1 && js.servers.first.name == 'J1',
    'json import',
  );

  // Combined config: all servers, selected + options variants
  final all = buildConfigJson(
    servers: servers,
    selectedTag: 's3',
    options: const ConfigOptions(
      dnsProvider: DnsProvider.adguard,
      dnsTransport: DnsTransport.dot,
      blockQuic: true,
      ipv6: true,
    ),
  );
  File('$out/all-servers.json').writeAsStringSync(all);
  File('$out/all-default.json')
      .writeAsStringSync(buildConfigJson(servers: servers));
  File('$out/dns-custom.json').writeAsStringSync(
    buildConfigJson(
      servers: servers.take(2).toList(),
      options: const ConfigOptions(
        dnsProvider: DnsProvider.custom,
        customDns: '9.9.9.10',
      ),
    ),
  );

  if (failures > 0) {
    stderr.writeln('$failures FAILURES');
    exit(1);
  }
  stdout.writeln('ALL PURE-DART CHECKS PASSED');
}
