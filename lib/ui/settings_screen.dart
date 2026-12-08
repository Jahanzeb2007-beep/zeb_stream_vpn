import 'package:flutter/material.dart';

import '../core/config_builder.dart';
import '../services/vpn_controller.dart';
import 'theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});
  final VpnController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _pkg;
  late final TextEditingController _dns;
  String _core = '…';
  bool _batteryOk = false;

  VpnController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _pkg = TextEditingController(text: c.settings.targetPackage);
    _dns = TextEditingController(text: c.settings.customDns);
    c.coreVersion().then((v) {
      if (mounted) setState(() => _core = v);
    });
    _refreshBattery();
  }

  Future<void> _refreshBattery() async {
    final ok = await c.native.isIgnoringBatteryOptimizations();
    if (mounted) setState(() => _batteryOk = ok);
  }

  @override
  void dispose() {
    _pkg.dispose();
    _dns.dispose();
    super.dispose();
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  void _requireOff() => _toast('Changes apply the next time you connect.');

  Widget _section(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
    child: Text(
      t.toUpperCase(),
      style: const TextStyle(
        color: Brand.turquoise,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final s = c.settings;
        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(title: const Text('Settings')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              _section('Streaming target'),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      title: const Text('Only ZEB Player uses the VPN'),
                      subtitle: const Text(
                        'Everything else on the phone stays normal and fast',
                      ),
                      value: s.perApp,
                      onChanged: (v) {
                        c.updateSettings(s.copyWith(perApp: v));
                        _requireOff();
                      },
                    ),
                    if (s.perApp)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                        child: TextField(
                          controller: _pkg,
                          autocorrect: false,
                          decoration: InputDecoration(
                            labelText: 'App package name',
                            suffixIcon: IconButton(
                              icon: const Icon(Icons.check),
                              onPressed: () async {
                                final p = _pkg.text.trim();
                                if (p.isEmpty) return;
                                await c.updateSettings(
                                  s.copyWith(targetPackage: p),
                                );
                                final ok = await c.native.isInstalled(p);
                                _toast(
                                  ok
                                      ? 'Saved – app found'
                                      : 'Saved – but this app is NOT installed',
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              _section('Speed & streaming'),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      title: const Text('Block QUIC (UDP 443)'),
                      subtitle: const Text(
                        'Turn on if video buffers: forces the faster, steadier TCP path on some servers',
                      ),
                      value: s.blockQuic,
                      onChanged: (v) {
                        c.updateSettings(s.copyWith(blockQuic: v));
                        _requireOff();
                      },
                    ),
                    SwitchListTile(
                      title: const Text('IPv6'),
                      subtitle: const Text(
                        'Leave off unless your server supports IPv6',
                      ),
                      value: s.ipv6,
                      onChanged: (v) {
                        c.updateSettings(s.copyWith(ipv6: v));
                        _requireOff();
                      },
                    ),
                  ],
                ),
              ),
              _section('DNS (private, no leaks)'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DropdownButton<DnsProvider>(
                        isExpanded: true,
                        value: s.dnsProvider,
                        items: const [
                          DropdownMenuItem(
                            value: DnsProvider.cloudflare,
                            child: Text('Cloudflare 1.1.1.1'),
                          ),
                          DropdownMenuItem(
                            value: DnsProvider.google,
                            child: Text('Google 8.8.8.8'),
                          ),
                          DropdownMenuItem(
                            value: DnsProvider.quad9,
                            child: Text('Quad9 9.9.9.9'),
                          ),
                          DropdownMenuItem(
                            value: DnsProvider.adguard,
                            child: Text('AdGuard (blocks ads)'),
                          ),
                          DropdownMenuItem(
                            value: DnsProvider.custom,
                            child: Text('Custom IP'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v == null) return;
                          c.updateSettings(s.copyWith(dnsProvider: v));
                          _requireOff();
                        },
                      ),
                      const SizedBox(height: 10),
                      if (s.dnsProvider == DnsProvider.custom)
                        TextField(
                          controller: _dns,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'DNS server IP (e.g. 9.9.9.10)',
                            suffixIcon: IconButton(
                              icon: const Icon(Icons.check),
                              onPressed: () {
                                c.updateSettings(
                                  s.copyWith(customDns: _dns.text.trim()),
                                );
                                _requireOff();
                              },
                            ),
                          ),
                        )
                      else
                        SegmentedButton<DnsTransport>(
                          segments: const [
                            ButtonSegment(
                              value: DnsTransport.doh,
                              label: Text('DoH'),
                            ),
                            ButtonSegment(
                              value: DnsTransport.dot,
                              label: Text('DoT'),
                            ),
                          ],
                          selected: {s.dnsTransport},
                          onSelectionChanged: (v) {
                            c.updateSettings(s.copyWith(dnsTransport: v.first));
                            _requireOff();
                          },
                        ),
                      const SizedBox(height: 8),
                      const Text(
                        'All DNS requests go through the tunnel, so the websites you open are not visible to your ISP.',
                        style: TextStyle(color: Brand.textDim, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
              _section('Safety & background'),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      title: const Text('Kill switch'),
                      subtitle: const Text(
                        'Blocks the selected apps if the tunnel drops, instead of leaking your real country',
                      ),
                      value: s.killSwitch,
                      onChanged: (v) {
                        c.updateSettings(s.copyWith(killSwitch: v));
                        _requireOff();
                      },
                    ),
                    ListTile(
                      leading: Icon(
                        _batteryOk ? Icons.battery_full : Icons.battery_alert,
                        color: _batteryOk ? Brand.turquoise : Brand.warn,
                      ),
                      title: const Text('Keep running in background'),
                      subtitle: Text(
                        _batteryOk
                            ? 'Battery optimisation is off for this app'
                            : 'Tap to stop Android from killing the VPN',
                      ),
                      onTap: _batteryOk
                          ? null
                          : () async {
                              await c.native
                                  .requestIgnoreBatteryOptimizations();
                              await Future<void>.delayed(
                                const Duration(seconds: 1),
                              );
                              _refreshBattery();
                            },
                    ),
                  ],
                ),
              ),
              _section('Subscriptions'),
              if (c.subs.isEmpty)
                const Card(
                  child: ListTile(
                    title: Text('No subscriptions'),
                    subtitle: Text('Add one from Servers → +'),
                  ),
                )
              else
                for (final sub in c.subs) ...[
                  Card(
                    child: ListTile(
                      title: Text(
                        sub.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        sub.updated == null
                            ? 'Never updated'
                            : 'Updated ${sub.updated!.toLocal().toString().substring(0, 16)}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Refresh',
                            onPressed: c.busy
                                ? null
                                : () async {
                                    try {
                                      final r = await c.refreshSubscription(
                                        sub.id,
                                      );
                                      _toast(r.summary());
                                    } catch (e) {
                                      _toast('Refresh failed: $e');
                                    }
                                  },
                            icon: const Icon(Icons.refresh),
                          ),
                          IconButton(
                            tooltip: 'Remove',
                            onPressed: () => c.removeSubscription(sub.id),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              _section('Data'),
              Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.delete_forever,
                    color: Brand.danger,
                  ),
                  title: const Text('Delete all servers'),
                  onTap: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Delete all servers?'),
                        content: const Text(
                          'Servers and subscriptions will be removed from this phone.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancel'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Delete'),
                          ),
                        ],
                      ),
                    );
                    if (ok == true) await c.deleteAllServers();
                  },
                ),
              ),
              _section('About'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'ZEB Stream VPN\n'
                    'Engine: sing-box $_core\n'
                    'No ads. No analytics. No accounts. Your servers and keys never leave this phone.\n'
                    'Licensed under GPL-3.0.',
                    style: const TextStyle(color: Brand.textDim, height: 1.5),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
