import 'package:flutter/material.dart';

import '../core/ovpn.dart';
import '../services/vpn_controller.dart';
import 'add_server_screen.dart';
import 'theme.dart';

class ServersScreen extends StatelessWidget {
  const ServersScreen({super.key, required this.controller});
  final VpnController controller;

  VpnController get c => controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            title: const Text('Servers'),
            actions: [
              IconButton(
                tooltip: 'Get VPN Gate servers',
                onPressed: c.busy ? null : () => _vpnGate(context, c),
                icon: c.busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.public),
              ),
              IconButton(
                tooltip: 'Test speed',
                onPressed: c.testing || c.serverCount == 0 ? null : c.testAll,
                icon: c.testing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.speed),
              ),
              IconButton(
                tooltip: 'Use fastest',
                onPressed: c.fastestId == null
                    ? null
                    : () => c.select(c.fastestId),
                icon: const Icon(Icons.bolt),
              ),
              IconButton(
                tooltip: 'Add',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AddServerScreen(controller: c),
                  ),
                ),
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
          body: c.serverCount == 0 ? _Empty(c: c) : _List(c: c),
        );
      },
    );
  }
}

Future<void> _vpnGate(BuildContext context, VpnController c) async {
  final m = ScaffoldMessenger.of(context);
  m.showSnackBar(
    const SnackBar(content: Text('Downloading VPN Gate servers…')),
  );
  try {
    final r = await c.refreshVpnGate();
    m
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('VPN Gate: ${r.added} servers loaded')),
      );
  } catch (e) {
    m
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('VPN Gate failed: ${e.toString().replaceFirst('Exception: ', '')}')),
      );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.c});
  final VpnController c;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.dns_outlined, size: 64, color: Brand.textDim),
            const SizedBox(height: 16),
            const Text(
              'No servers yet',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'Add your own server link (vless://, trojan://, ss://, hy2://, wg://), '
              'a subscription URL, a QR code or an .ovpn file - or load the '
              'free public VPN Gate (OpenVPN) servers.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Brand.textDim),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AddServerScreen(controller: c),
                ),
              ),
              icon: const Icon(Icons.add),
              label: const Text('Add server'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: c.busy ? null : () => _vpnGate(context, c),
              icon: const Icon(Icons.public),
              label: const Text('Get VPN Gate servers'),
            ),
          ],
        ),
      ),
    );
  }
}

class _List extends StatelessWidget {
  const _List({required this.c});
  final VpnController c;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        if (c.servers.isNotEmpty) Card(
          child: ListTile(
            leading: const Icon(Icons.auto_awesome, color: Brand.turquoise),
            title: const Text('Automatic (fastest)'),
            subtitle: const Text(
              'Engine tests all servers and picks the quickest',
            ),
            trailing: c.selectedId == null
                ? const Icon(Icons.check_circle, color: Brand.turquoise)
                : null,
            onTap: () => c.select(null),
          ),
        ),
        if (c.servers.isNotEmpty) const SizedBox(height: 10),
        for (final s in c.servers) ...[
          Dismissible(
            key: ValueKey(s.id),
            direction: DismissDirection.endToStart,
            background: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 20),
              decoration: BoxDecoration(
                color: Brand.danger.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Icon(Icons.delete, color: Colors.white),
            ),
            onDismissed: (_) => c.deleteServer(s.id),
            child: Card(
              child: ListTile(
                onTap: () => c.select(s.id),
                leading: CircleAvatar(
                  backgroundColor: Brand.navy2,
                  child: Text(
                    s.protocol.toUpperCase().substring(
                      0,
                      s.protocol.length > 3 ? 3 : s.protocol.length,
                    ),
                    style: const TextStyle(
                      fontSize: 11,
                      color: Brand.turquoise,
                    ),
                  ),
                ),
                title: Text(
                  s.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${s.host}:${s.port}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _Latency(ms: c.latency[s.id], testable: s.tcpTestable),
                    if (c.selectedId == s.id) ...[
                      const SizedBox(width: 8),
                      const Icon(Icons.check_circle, color: Brand.turquoise),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (c.ovpnServers.isNotEmpty) _OvpnSection(c: c),
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'Swipe left to delete. Ping shows TCP time; hy2/tuic/wg show '
            'real latency after you connect.',
            style: TextStyle(color: Brand.textDim, fontSize: 12),
          ),
        ),
      ],
    );
  }
}

class _Latency extends StatelessWidget {
  const _Latency({required this.ms, required this.testable});
  final int? ms;
  final bool testable;

  @override
  Widget build(BuildContext context) {
    if (ms == null) {
      return Text(
        testable ? '' : 'UDP',
        style: const TextStyle(color: Brand.textDim, fontSize: 12),
      );
    }
    if (ms! < 0) {
      return const Text('✕', style: TextStyle(color: Brand.danger));
    }
    final color = ms! < 150
        ? Brand.turquoise
        : (ms! < 400 ? Brand.warn : Brand.danger);
    return Text(
      '$ms ms',
      style: TextStyle(color: color, fontWeight: FontWeight.w600),
    );
  }
}

class _OvpnSection extends StatelessWidget {
  const _OvpnSection({required this.c});
  final VpnController c;

  @override
  Widget build(BuildContext context) {
    final countries = c.ovpnCountries;
    final list = c.visibleOvpn;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(2, 10, 2, 6),
          child: Text(
            'OpenVPN / VPN Gate',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: const Text('All'),
                  selected: c.ovpnCountry == null,
                  onSelected: (_) => c.setOvpnCountry(null),
                ),
              ),
              for (final k in countries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(k),
                    selected: c.ovpnCountry == k,
                    onSelected: (_) => c.setOvpnCountry(k),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        for (final o in list) ...[
          Dismissible(
            key: ValueKey(o.id),
            direction: DismissDirection.endToStart,
            background: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 20),
              decoration: BoxDecoration(
                color: Brand.danger.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Icon(Icons.delete, color: Colors.white),
            ),
            onDismissed: (_) => c.deleteOvpn(o.id),
            child: Card(
              child: ListTile(
                onTap: () => c.select(o.id),
                leading: CircleAvatar(
                  backgroundColor: Brand.navy2,
                  child: Text(o.flag, style: const TextStyle(fontSize: 20)),
                ),
                title: Text(
                  o.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  _ovpnSub(o),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (c.latency[o.id] != null)
                      _Latency(ms: c.latency[o.id], testable: o.tcpTestable),
                    if (c.selectedId == o.id) ...[
                      const SizedBox(width: 8),
                      const Icon(Icons.check_circle, color: Brand.turquoise),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  String _ovpnSub(OvpnProfile o) {
    final parts = <String>[o.countryLabel, o.proto.toUpperCase()];
    if (o.pingMs > 0) parts.add('${o.pingMs} ms');
    if (o.speedBps > 0) {
      parts.add('${(o.speedBps / 1000000).toStringAsFixed(0)} Mbps');
    }
    return parts.join(' · ');
  }
}
