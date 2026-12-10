// Envoi automatique du journal : échéance, dépôt, échec silencieux.

import 'package:flutter_test/flutter_test.dart';
import 'package:jobboard_revision/logic/app_log.dart';
import 'package:jobboard_revision/services/app_log.dart';
import 'package:jobboard_revision/services/auto_log_send.dart';
import 'package:jobboard_revision/services/pc_link.dart';

final _now = DateTime(2026, 12, 10, 20);

const _bridge = PcBridge(host: '192.168.1.50', port: 8765, token: 'jeton-de-test', auto: true);

class _FakeLink implements PcLink {
  _FakeLink({this.fails = false});

  final bool fails;
  final sent = <String>[];

  @override
  Future<void> send(PcBridge pBridge, String pFileName, String pText) async {
    if (fails) {
      throw const PcLinkException('récepteur injoignable');
    }
    sent.add(pFileName);
  }
}

void main() {
  test('dû seulement si réglé, valide et vieux de six heures', () {
    expect(autoSendDue(_bridge, _now), isTrue);
    expect(autoSendDue(_bridge.copyWith(auto: false), _now), isFalse);
    expect(autoSendDue(const PcBridge(auto: true), _now), isFalse);
    expect(
      autoSendDue(_bridge.copyWith(lastSent: _now.subtract(const Duration(hours: 5))), _now),
      isFalse,
    );
    expect(
      autoSendDue(_bridge.copyWith(lastSent: _now.subtract(autoSendGap)), _now),
      isTrue,
    );
  });

  test('le réglage et la date du dernier dépôt se relisent', () {
    final vBack = parsePcBridge(pcBridgeJson(_bridge.copyWith(lastSent: _now)));

    expect(vBack.auto, isTrue);
    expect(vBack.lastSent, _now);
    expect(parsePcBridge('{"host":"192.168.1.50"}').auto, isFalse);
    expect(parsePcBridge('{"host":"192.168.1.50"}').lastSent, isNull);
  });

  test('un dépôt est fait puis noté ; le suivant attend six heures', () async {
    final vStore = MemoryBridgeStore(_bridge);
    final vLink = _FakeLink();
    final vLog = AppLog(pNow: () => _now);

    final vFirst = await autoSendLog(pStore: vStore, pLink: vLink, pLog: vLog, pNow: () => _now);
    final vSecond = await autoSendLog(
      pStore: vStore,
      pLink: vLink,
      pLog: vLog,
      pNow: () => _now.add(const Duration(hours: 1)),
    );

    expect(vFirst, isTrue);
    expect(vSecond, isFalse);
    expect(vLink.sent, hasLength(1));
    expect(vStore.bridge.lastSent, _now);
  });

  test('un échec reste silencieux et ne note pas de dépôt', () async {
    final vStore = MemoryBridgeStore(_bridge);

    final vSent = await autoSendLog(
      pStore: vStore,
      pLink: _FakeLink(fails: true),
      pLog: AppLog(pNow: () => _now),
      pNow: () => _now,
    );

    expect(vSent, isFalse);
    expect(vStore.bridge.lastSent, isNull);
  });
}
