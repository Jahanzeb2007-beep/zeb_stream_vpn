import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/vpn_controller.dart';
import 'qr_scan_screen.dart';
import 'theme.dart';

class AddServerScreen extends StatefulWidget {
  const AddServerScreen({super.key, required this.controller});
  final VpnController controller;

  @override
  State<AddServerScreen> createState() => _AddServerScreenState();
}

class _AddServerScreenState extends State<AddServerScreen> {
  final _links = TextEditingController();
  final _subUrl = TextEditingController();
  final _subName = TextEditingController();
  bool _working = false;

  VpnController get c => widget.controller;

  @override
  void dispose() {
    _links.dispose();
    _subUrl.dispose();
    _subName.dispose();
    super.dispose();
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if (d?.text != null) setState(() => _links.text = d!.text!);
  }

  Future<void> _importLinks([String? text]) async {
    final t = (text ?? _links.text).trim();
    if (t.isEmpty) {
      _toast('Paste a link first');
      return;
    }
    setState(() => _working = true);
    try {
      final r = await c.importText(t);
      _toast(r.summary());
      if (r.added > 0 && mounted) Navigator.of(context).pop();
    } catch (e) {
      _toast('Import failed: $e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _scan() async {
    final v = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => const QrScanScreen()),
    );
    if (v == null || v.isEmpty) return;
    final t = v.trim();
    if (t.startsWith('http://') || t.startsWith('https://')) {
      setState(() => _subUrl.text = t);
      _toast('Subscription URL scanned – press "Add subscription"');
    } else {
      await _importLinks(t);
    }
  }

  Future<void> _addSub() async {
    final url = _subUrl.text.trim();
    if (url.isEmpty) {
      _toast('Enter the subscription URL');
      return;
    }
    setState(() => _working = true);
    try {
      final r = await c.addSubscription(url, name: _subName.text);
      _toast(r.summary());
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      _toast('Subscription failed: $e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add servers')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          const Text(
            'Paste links or config',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text(
            'vless://  vmess://  trojan://  ss://  hy2://  tuic://  wg://  '
            '— one per line. A WireGuard .conf text, sing-box JSON or the full text '
            'of an OpenVPN .ovpn file also works.',
            style: TextStyle(color: Brand.textDim, fontSize: 12),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _links,
            minLines: 4,
            maxLines: 8,
            decoration: const InputDecoration(hintText: 'vless://…'),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _working ? null : _paste,
                  icon: const Icon(Icons.paste),
                  label: const Text('Paste'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _working ? null : _scan,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Scan QR'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: _working ? null : _importLinks,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
            ),
            child: _working
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Import'),
          ),
          const SizedBox(height: 32),
          const Text(
            'Subscription URL',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text(
            'Your provider\'s link. Servers update when you refresh it in Settings.',
            style: TextStyle(color: Brand.textDim, fontSize: 12),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _subUrl,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(hintText: 'https://…'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _subName,
            decoration: const InputDecoration(hintText: 'Name (optional)'),
          ),
          const SizedBox(height: 10),
          FilledButton.tonal(
            onPressed: _working ? null : _addSub,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
            ),
            child: const Text('Add subscription'),
          ),
        ],
      ),
    );
  }
}
