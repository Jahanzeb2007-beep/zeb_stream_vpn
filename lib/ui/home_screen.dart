import 'dart:async';

import 'package:flutter/material.dart';

import '../services/vpn_controller.dart';
import 'theme.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.controller,
    required this.openServers,
  });
  final VpnController controller;
  final VoidCallback openServers;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Re-draw once a second so the session timer moves.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.controller.isOn) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  VpnController get c => widget.controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final on = c.isOn;
        final busy = c.isTransitioning;
        final label = busy
            ? (c.isStarting ? 'Connecting…' : 'Disconnecting…')
            : (on ? 'Connected' : 'Not connected');
        final color = on
            ? Brand.turquoise
            : (busy ? Brand.warn : Brand.textDim);
        final since = c.connectedAt;
        return Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Brand.navy2, Brand.navy],
            ),
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            children: [
              Row(
                children: [
                  Icon(Icons.shield_moon, color: Brand.turquoise, size: 28),
                  const SizedBox(width: 10),
                  const Text(
                    'ZEB Stream VPN',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              if (!c.ready)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(40),
                    child: CircularProgressIndicator(),
                  ),
                )
              else ...[
                Center(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Center(
                  child: Text(
                    on && since != null
                        ? formatDuration(DateTime.now().difference(since))
                        : 'Tap the button to start',
                    style: const TextStyle(color: Brand.textDim),
                  ),
                ),
                const SizedBox(height: 28),
                Center(
                  child: _PowerButton(on: on, busy: busy, onTap: c.toggle),
                ),
                const SizedBox(height: 28),
                if (c.error != null)
                  _ErrorBanner(text: c.error!, onClose: c.clearError),
                _ServerCard(c: c, onTap: widget.openServers),
                const SizedBox(height: 12),
                _ModeCard(c: c),
                const SizedBox(height: 12),
                if (on) _SpeedCard(c: c),
                if (on && c.settings.perApp) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () async {
                      final ok = await c.native.launchApp(
                        c.settings.targetPackage,
                      );
                      if (!ok && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Could not open the app'),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.play_circle_fill),
                    label: const Text('Open ZEB Player'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      backgroundColor: Brand.turquoise,
                      foregroundColor: Brand.navy,
                    ),
                  ),
                ],
              ],
            ],
          ),
        );
      },
    );
  }
}

class _PowerButton extends StatelessWidget {
  const _PowerButton({
    required this.on,
    required this.busy,
    required this.onTap,
  });
  final bool on;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = on ? Brand.turquoise : Brand.textDim;
    return GestureDetector(
      onTap: busy ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        width: 170,
        height: 170,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Brand.card,
          border: Border.all(color: color, width: 4),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: on ? 0.45 : 0.12),
              blurRadius: on ? 40 : 16,
              spreadRadius: on ? 6 : 0,
            ),
          ],
        ),
        child: Center(
          child: busy
              ? const SizedBox(
                  width: 48,
                  height: 48,
                  child: CircularProgressIndicator(strokeWidth: 4),
                )
              : Icon(Icons.power_settings_new, size: 76, color: color),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.text, required this.onClose});
  final String text;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        decoration: BoxDecoration(
          color: Brand.danger.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Brand.danger.withValues(alpha: 0.5)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.error_outline, color: Brand.danger),
            const SizedBox(width: 10),
            Expanded(
              child: SelectableText(text, style: const TextStyle(fontSize: 13)),
            ),
            IconButton(
              onPressed: onClose,
              icon: const Icon(Icons.close, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServerCard extends StatelessWidget {
  const _ServerCard({required this.c, required this.onTap});
  final VpnController c;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final live = c.liveServerName;
    final ms = c.selectedId != null ? c.latency[c.selectedId!] : null;
    return Card(
      child: ListTile(
        onTap: onTap,
        leading: const Icon(Icons.public, color: Brand.turquoise),
        title: Text(
          c.selectedLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          live != null && c.selectedId == null
              ? 'Using: $live'
              : (c.serverCount == 0
                    ? 'No servers yet – add one'
                    : '${c.serverCount} servers'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: ms != null && ms > 0
            ? Text('$ms ms', style: const TextStyle(color: Brand.turquoise))
            : const Icon(Icons.chevron_right),
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({required this.c});
  final VpnController c;

  @override
  Widget build(BuildContext context) {
    final perApp = c.settings.perApp;
    return Card(
      child: ListTile(
        leading: Icon(
          perApp ? Icons.ondemand_video : Icons.phone_android,
          color: Brand.turquoise,
        ),
        title: Text(perApp ? 'Streaming mode' : 'Whole phone mode'),
        subtitle: Text(
          perApp
              ? 'Only ${c.settings.targetPackage} uses the VPN'
              : 'All apps use the VPN',
        ),
      ),
    );
  }
}

class _SpeedCard extends StatelessWidget {
  const _SpeedCard({required this.c});
  final VpnController c;

  @override
  Widget build(BuildContext context) {
    Widget cell(IconData icon, String top, String bottom) => Expanded(
      child: Column(
        children: [
          Icon(icon, color: Brand.turquoise),
          const SizedBox(height: 6),
          Text(top, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(
            bottom,
            style: const TextStyle(color: Brand.textDim, fontSize: 12),
          ),
        ],
      ),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: Row(
          children: [
            cell(
              Icons.arrow_downward,
              formatBps(c.downBps),
              formatBytes(c.downTotal),
            ),
            cell(
              Icons.arrow_upward,
              formatBps(c.upBps),
              formatBytes(c.upTotal),
            ),
          ],
        ),
      ),
    );
  }
}
