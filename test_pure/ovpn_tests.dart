// Run: dart run test_pure/ovpn_tests.dart
import 'dart:convert';
import 'dart:io';

import '../lib/core/ovpn.dart';

int failures = 0;
void expect(bool cond, String msg) {
  if (!cond) {
    failures++;
    stderr.writeln('FAIL: $msg');
  }
}

void main() {
  const cfg = 'client\ndev tun\nproto tcp\nremote 1.2.3.4 443\n'
      '<ca>\nABC\n</ca>\n';
  final b64 = base64.encode(utf8.encode(cfg));
  final b64b = base64.encode(utf8.encode(cfg.replaceAll('1.2.3.4', '5.6.7.8')));
  final csv = '*vpn_servers\n'
      '#HostName,IP,Score,Ping,Speed,CountryLong,CountryShort,NumVpnSessions,'
      'Uptime,TotalUsers,TotalTraffic,LogType,Operator,Message,'
      'OpenVPN_ConfigData_Base64\n'
      'host1,1.2.3.4,900,20,50000000,Japan,JP,5,1,1,1,2weeks,Op,msg,$b64\n'
      'host2,5.6.7.8,100,30,10000000,Korea Republic of,KR,5,1,1,1,2weeks,Op,,$b64b\n'
      '*\n';
  final l = parseVpnGateCsv(csv);
  expect(l.length == 2, 'two servers parsed, got ${l.length}');
  expect(l.first.countryCode == 'JP', 'best score first');
  expect(l.first.proto == 'tcp' && l.first.port == 443, 'proto/port parsed');
  expect(l.first.flag.length == 4, 'flag emoji built');
  expect(looksLikeOvpn(cfg), 'looksLikeOvpn true');
  expect(!looksLikeOvpn('vless://abc@host:443'), 'looksLikeOvpn false for link');
  final m = parseOvpnText(cfg);
  expect(m != null && m.host == '1.2.3.4', 'manual parse');
  final back = OvpnProfile.fromJson(m!.toJson());
  expect(back.id == m.id && back.config == m.config, 'json round trip');
  if (failures == 0) stdout.writeln('ovpn tests OK');
  exit(failures == 0 ? 0 : 1);
}
