// Journal de l'application : lire, copier, effacer, et le déposer sur le PC par le pont.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/texts.dart';
import '../logic/app_log.dart';
import '../services/app_log.dart';
import '../services/pc_link.dart';

class LogsScreen extends StatefulWidget {
  LogsScreen({super.key, AppLog? pLog, PcLink? pLink, BridgeStore? pBridgeStore, this.clock})
      : log = pLog ?? appLog,
        link = pLink ?? HttpPcLink(),
        bridgeStore = pBridgeStore ?? SecureBridgeStore();

  final AppLog log;
  final PcLink link;
  final BridgeStore bridgeStore;
  final DateTime Function()? clock;

  @override
  State<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends State<LogsScreen> {
  var _text = '';
  var _loading = true;
  var _sending = false;
  var _auto = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final vText = await widget.log.read();
    if (mounted) {
      setState(() {
        _text = vText;
        _loading = false;
      });
    }
    unawaited(_loadAuto());
  }

  /// L'interrupteur se renseigne à part : le journal s'affiche sans attendre le stockage chiffré.
  Future<void> _loadAuto() async {
    try {
      final vBridge = await widget.bridgeStore.load();
      if (mounted) {
        setState(() => _auto = vBridge.auto);
      }
    } on Object {
      // Sans stockage chiffré disponible, l'interrupteur reste éteint.
    }
  }

  Future<void> _copy(AppLocalizations pTexts) async {
    await Clipboard.setData(ClipboardData(text: logReport(_text)));
    if (mounted) {
      setState(() => _message = pTexts.logsCopied);
    }
  }

  Future<void> _clear() async {
    await widget.log.clear();
    await _reload();
  }

  Future<PcBridge?> _askBridge(AppLocalizations pTexts, PcBridge pCurrent) async {
    final vHost = TextEditingController(text: pCurrent.host);
    final vPort = TextEditingController(text: '${pCurrent.port}');
    final vToken = TextEditingController(text: pCurrent.token);
    final rBridge = await showDialog<PcBridge>(
      context: context,
      builder: (pDialog) => AlertDialog(
        title: Text(pTexts.logsSetPc),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(pTexts.logsSetPcHint),
              TextField(
                key: const Key('bridge-host'),
                controller: vHost,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: pTexts.logsHost),
              ),
              TextField(
                key: const Key('bridge-port'),
                controller: vPort,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: pTexts.logsPort),
              ),
              TextField(
                key: const Key('bridge-token'),
                controller: vToken,
                obscureText: true,
                decoration: InputDecoration(labelText: pTexts.logsToken),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(pDialog), child: Text(pTexts.logsCancel)),
          FilledButton(
            key: const Key('bridge-save'),
            onPressed: () => Navigator.pop(
              pDialog,
              PcBridge(
                host: vHost.text.trim(),
                port: int.tryParse(vPort.text.trim()) ?? defaultBridgePort,
                token: vToken.text.trim(),
              ),
            ),
            child: Text(pTexts.logsSave),
          ),
        ],
      ),
    );
    // Les contrôleurs ne sont pas libérés ici : le champ sert encore pendant la fermeture animée
    // du dialogue, et ils ne tiennent aucune ressource.
    return rBridge;
  }

  Future<void> _setBridge(AppLocalizations pTexts) async {
    final vNew = await _askBridge(pTexts, await widget.bridgeStore.load());
    if (vNew != null) {
      await widget.bridgeStore.save(vNew);
      if (mounted) {
        setState(() => _message = vNew.isValid ? pTexts.logsPcSaved : pTexts.logsBridgeInvalid);
      }
    }
  }

  Future<void> _setAuto(AppLocalizations pTexts, bool pOn) async {
    var vBridge = await widget.bridgeStore.load();
    if (pOn && !vBridge.isValid) {
      final vAsked = await _askBridge(pTexts, vBridge);
      if (vAsked == null) {
        return;
      }
      vBridge = vAsked;
    }
    await widget.bridgeStore.save(vBridge.copyWith(auto: pOn));
    if (mounted) {
      setState(() => _auto = pOn);
    }
  }

  Future<void> _send(AppLocalizations pTexts) async {
    var vBridge = await widget.bridgeStore.load();
    if (!vBridge.isValid) {
      final vAsked = await _askBridge(pTexts, vBridge);
      if (vAsked == null) {
        return;
      }
      await widget.bridgeStore.save(vAsked);
      vBridge = vAsked;
    }
    setState(() {
      _sending = true;
      _message = null;
    });
    String vResult;
    try {
      await widget.link.send(
        vBridge,
        bridgeFileName((widget.clock ?? DateTime.now)()),
        logReport(await widget.log.read()),
      );
      vResult = pTexts.logsSent;
    } on PcLinkException catch (vError) {
      vResult = pTexts.logsSendFailed(vError.reason);
    }
    if (mounted) {
      setState(() {
        _sending = false;
        _message = vResult;
      });
    }
  }

  @override
  Widget build(BuildContext pContext) {
    final vTexts = pContext.texts;

    return Scaffold(
      appBar: AppBar(title: Text(vTexts.logsTitle)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(vTexts.logsHint),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      key: const Key('logs-send'),
                      onPressed: _sending ? null : () => _send(vTexts),
                      child: Text(vTexts.logsSend),
                    ),
                    OutlinedButton(
                      key: const Key('logs-pc'),
                      onPressed: () => _setBridge(vTexts),
                      child: Text(vTexts.logsSetPc),
                    ),
                    OutlinedButton(
                      key: const Key('logs-copy'),
                      onPressed: () => _copy(vTexts),
                      child: Text(vTexts.logsCopy),
                    ),
                    OutlinedButton(
                      key: const Key('logs-clear'),
                      onPressed: _clear,
                      child: Text(vTexts.logsClear),
                    ),
                  ],
                ),
                SwitchListTile(
                  key: const Key('logs-auto'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(vTexts.logsAuto),
                  subtitle: Text(vTexts.logsAutoHint),
                  value: _auto,
                  onChanged: (pOn) => _setAuto(vTexts, pOn),
                ),
                if (_message != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(_message!, key: const Key('logs-message')),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      SelectableText(
                        _text.isEmpty ? vTexts.logsEmpty : _text,
                        key: const Key('logs-text'),
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
