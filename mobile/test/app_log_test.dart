// Journal local et pont vers le PC : masquage, rotation, dépôt HTTP simulé, écran.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jobboard_revision/l10n/texts.dart';
import 'package:jobboard_revision/logic/app_info.dart';
import 'package:jobboard_revision/logic/app_log.dart';
import 'package:jobboard_revision/screens/logs_screen.dart';
import 'package:jobboard_revision/services/app_log.dart';
import 'package:jobboard_revision/services/pc_link.dart';

final _fixed = DateTime(2026, 12, 7, 10, 42, 13);

const _bridge = PcBridge(host: '192.168.1.50', port: 8765, token: 'jeton-de-test');

/// Un journal branché sur une table en mémoire, comme le stockage de l'appli.
(AppLog, Map<String, String>) memoryLog() {
  final vFiles = <String, String>{};
  final vLog = AppLog(pNow: () => _fixed);

  return (vLog, vFiles);
}

Future<void> attachTo(AppLog pLog, Map<String, String> pFiles) =>
    pLog.attach((pName) async => pFiles[pName], (pName, pText) async => pFiles[pName] = pText);

class FakePcLink implements PcLink {
  final sent = <(PcBridge, String, String)>[];
  PcLinkException? failure;

  @override
  Future<void> send(PcBridge pBridge, String pFileName, String pText) async {
    if (failure != null) {
      throw failure!;
    }
    sent.add((pBridge, pFileName, pText));
  }
}

void main() {
  group('masquage', () {
    test('adresses, courriels et jetons ne sortent pas du journal', () {
      final vClean = cleanLogMessage(
        'GET http://192.168.1.80:8000/api Bearer abc.def-123 de moi@exemple.fr '
        'clé AbCdEfGhIjKlMnOpQrStUvWxYz0123',
      );

      expect(vClean, isNot(contains('192.168')));
      expect(vClean, isNot(contains('abc.def')));
      expect(vClean, isNot(contains('moi@')));
      expect(vClean, isNot(contains('AbCdEf')));
      expect(vClean, contains('Bearer ***'));
    });

    test('un message tient sur une ligne et reste court', () {
      final vClean = cleanLogMessage('ligne 1\n  ligne 2 ${'x ' * 400}');

      expect(vClean, isNot(contains('\n')));
      expect(vClean.length, lessThanOrEqualTo(maxLogMessage + 1));
      expect(vClean, endsWith('…'));
    });

    test('l\'adresse du PC s\'écrit sans son troisième nombre', () {
      expect(maskHost('192.168.1.50'), '192.168.x.50');
      expect(maskHost('pas une adresse'), '?');
    });
  });

  group('journal', () {
    test('une ligne porte la date, le thème et le message', () {
      expect(logLine(_fixed, 'sync', 'Terminé'), '2026-12-07 10:42:13 [sync] Terminé');
      expect(logLine(_fixed, '  ', 'x'), '2026-12-07 10:42:13 [appli] x');
    });

    test('seules les dernières lignes sont gardées', () {
      var vLog = '';
      for (var vIndex = 0; vIndex < maxLogLines + 50; vIndex++) {
        vLog = appendLog(vLog, 'ligne $vIndex');
      }

      final vLines = vLog.split('\n');
      expect(vLines, hasLength(maxLogLines));
      expect(vLines.last, 'ligne ${maxLogLines + 49}');
      expect(vLines.first, 'ligne 50');
    });

    test('une erreur garde son type, un message nettoyé et la pile de l\'appli', () {
      final vStack = StackTrace.fromString(
        '#0 f (package:jobboard_revision/a.dart:1:1)\n#1 g (package:flutter/x.dart:2:2)',
      );

      final vEntry = errorLogEntry(_fixed, const FormatException('adresse 10.0.0.5'), vStack);

      expect(vEntry, contains('[erreur] FormatException'));
      expect(vEntry, isNot(contains('10.0.0.5')));
      expect(vEntry, contains('package:jobboard_revision/a.dart'));
      expect(vEntry, isNot(contains('package:flutter/x.dart')));
    });

    test('le texte déposé commence par la version', () {
      expect(logReport('abc'), 'Tremplin $appVersion\nabc');
      expect(logReport(''), contains('(journal vide)'));
    });

    test('avant le branchement, le journal est en mémoire puis passe au stockage', () async {
      final (vLog, vFiles) = memoryLog();
      vLog.note('démarrage', 'tôt');
      expect(await vLog.read(), contains('tôt'));

      await attachTo(vLog, vFiles);
      vLog.note('sync', 'tard');

      final vText = await vLog.read();
      expect(vText, contains('[démarrage] tôt'));
      expect(vText, contains('[sync] tard'));
      expect(vFiles[logFile], vText);
    });

    test('une écriture qui échoue ne fait rien échouer', () async {
      final vLog = AppLog(pNow: () => _fixed);
      await vLog.attach((pName) async => null, (pName, pText) async => throw StateError('plein'));

      vLog.note('sync', 'x');

      expect(await vLog.read(), '');
    });

    test('un autre processus qui écrit dans le même fichier n\'est pas écrasé', () async {
      final (vLog, vFiles) = memoryLog();
      await attachTo(vLog, vFiles);
      vFiles[logFile] = 'ligne du fond';

      vLog.note('sync', 'ligne de l\'écran');

      expect(await vLog.read(), contains('ligne du fond'));
      expect(await vLog.read(), contains('ligne de l\'écran'));
    });

    test('effacer vide le fichier', () async {
      final (vLog, vFiles) = memoryLog();
      await attachTo(vLog, vFiles);
      vLog.note('sync', 'x');

      await vLog.clear();

      expect(await vLog.read(), '');
    });

    test('log() écrit aussi dans le journal de l\'appli', () async {
      await appLog.clear();

      log('essai du journal', name: 'test');

      expect(await appLog.read(), contains('[test] essai du journal'));
      await appLog.clear();
    });
  });

  group('pont', () {
    test('une adresse hors réseau privé, un port ou un jeton trop courts sont refusés', () {
      expect(_bridge.isValid, isTrue);
      expect(_bridge.copyWith(host: '8.8.8.8').isValid, isFalse);
      expect(_bridge.copyWith(port: 80).isValid, isFalse);
      expect(_bridge.copyWith(token: 'court').isValid, isFalse);
      expect(const PcBridge().isValid, isFalse);
    });

    test('le pont se range et se relit, un texte abîmé donne un pont vide', () {
      expect(parsePcBridge(pcBridgeJson(_bridge)).token, _bridge.token);
      expect(parsePcBridge(pcBridgeJson(_bridge)).host, _bridge.host);
      expect(parsePcBridge('pas du json').host, '');
      expect(parsePcBridge('[1]').host, '');
      expect(parsePcBridge(null).port, defaultBridgePort);
    });

    test('le nom du fichier porte la date et l\'heure', () {
      expect(bridgeFileName(_fixed), 'tremplin-journal-20261207-104213.txt');
    });

    test('le dépôt part en POST vers /depot avec le jeton dans l\'en-tête', () async {
      late http.Request vSeen;
      final vLink = HttpPcLink(
        pClient: MockClient((pRequest) async {
          vSeen = pRequest;

          return http.Response('ok', 200);
        }),
      );

      await vLink.send(_bridge, 'tremplin-journal-x.txt', 'contenu é');

      expect(vSeen.method, 'POST');
      expect(vSeen.url.host, '192.168.1.50');
      expect(vSeen.url.port, 8765);
      expect(vSeen.url.path, '/depot');
      expect(vSeen.url.queryParameters, {'appli': 'tremplin', 'nom': 'tremplin-journal-x.txt'});
      expect(vSeen.headers['Authorization'], 'Bearer jeton-de-test');
      expect(utf8.decode(vSeen.bodyBytes), 'contenu é');
    });

    test('rien ne part vers une adresse publique', () async {
      var vCalled = false;
      final vLink = HttpPcLink(
        pClient: MockClient((_) async {
          vCalled = true;

          return http.Response('ok', 200);
        }),
      );

      await expectLater(
        vLink.send(_bridge.copyWith(host: '8.8.8.8'), 'x.txt', 'a'),
        throwsA(isA<PcLinkException>()),
      );
      expect(vCalled, isFalse);
    });

    test('chaque échec du dépôt dit pourquoi, sans le jeton ni l\'adresse', () async {
      Future<PcLinkException> failWith(http.Client pClient) async {
        try {
          await HttpPcLink(pClient: pClient).send(_bridge, 'x.txt', 'a');
        } on PcLinkException catch (vError) {
          return vError;
        }
        throw StateError('aurait dû échouer');
      }

      final vRefused = await failWith(MockClient((_) async => http.Response('', 401)));
      final vOther = await failWith(MockClient((_) async => http.Response('', 413)));
      final vDown = await failWith(MockClient((_) async => throw http.ClientException('refusé')));

      expect(vRefused.reason, contains('jeton'));
      expect(vOther.reason, contains('413'));
      expect(vDown.reason, contains('injoignable'));
      await appLog.clear();
      await failWith(MockClient((_) async => http.Response('', 401)));
      expect(await appLog.read(), isNot(contains('jeton-de-test')));
      expect(await appLog.read(), isNot(contains('192.168.1.50')));
      await appLog.clear();
    });
  });

  group('écran du journal', () {
    Future<(AppLog, FakePcLink, MemoryBridgeStore)> open(
      WidgetTester pTester, {
      PcBridge pBridge = _bridge,
    }) async {
      final (vLog, vFiles) = memoryLog();
      await attachTo(vLog, vFiles);
      vLog.note('sync', 'Synchronisation terminée');
      final vLink = FakePcLink();
      final vStore = MemoryBridgeStore(pBridge);
      await pTester.pumpWidget(
        MaterialApp(
          locale: const Locale('fr'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: LogsScreen(pLog: vLog, pLink: vLink, pBridgeStore: vStore, clock: () => _fixed),
        ),
      );
      await pTester.pumpAndSettle();

      return (vLog, vLink, vStore);
    }

    testWidgets('le journal s\'affiche, vide il le dit', (pTester) async {
      final (vLog, _, _) = await open(pTester);
      expect(find.textContaining('Synchronisation terminée'), findsOneWidget);

      await pTester.tap(find.byKey(const Key('logs-clear')));
      await pTester.pumpAndSettle();

      expect(find.text('Rien de noté pour l\'instant.'), findsOneWidget);
      expect(await vLog.read(), '');
    });

    testWidgets('envoyer dépose le journal sous un nom daté', (pTester) async {
      final (_, vLink, _) = await open(pTester);

      await pTester.tap(find.byKey(const Key('logs-send')));
      await pTester.pumpAndSettle();

      final (vBridge, vName, vText) = vLink.sent.single;
      expect(vBridge.host, '192.168.1.50');
      expect(vName, 'tremplin-journal-20261207-104213.txt');
      expect(vText, startsWith('Tremplin $appVersion'));
      expect(vText, contains('Synchronisation terminée'));
      expect(find.text('Journal déposé sur le PC'), findsOneWidget);
    });

    testWidgets('un dépôt refusé le dit', (pTester) async {
      final (_, vLink, _) = await open(pTester);
      vLink.failure = const PcLinkException('jeton refusé par le récepteur');

      await pTester.tap(find.byKey(const Key('logs-send')));
      await pTester.pumpAndSettle();

      expect(find.text('Dépôt impossible : jeton refusé par le récepteur'), findsOneWidget);
    });

    testWidgets('sans pont réglé, l\'envoi demande d\'abord le PC', (pTester) async {
      final (_, vLink, vStore) = await open(pTester, pBridge: const PcBridge());

      await pTester.tap(find.byKey(const Key('logs-send')));
      await pTester.pumpAndSettle();
      await pTester.enterText(find.byKey(const Key('bridge-host')), '192.168.1.77');
      await pTester.enterText(find.byKey(const Key('bridge-token')), 'un-jeton-valide');
      await pTester.tap(find.byKey(const Key('bridge-save')));
      await pTester.pumpAndSettle();

      expect(vStore.bridge.host, '192.168.1.77');
      expect(vLink.sent, hasLength(1));
    });

    testWidgets('régler le PC avec une adresse publique le signale', (pTester) async {
      await open(pTester);

      await pTester.tap(find.byKey(const Key('logs-pc')));
      await pTester.pumpAndSettle();
      await pTester.enterText(find.byKey(const Key('bridge-host')), '8.8.8.8');
      await pTester.tap(find.byKey(const Key('bridge-save')));
      await pTester.pumpAndSettle();

      expect(find.textContaining('Adresse, port ou jeton non valide'), findsOneWidget);
    });
  });
}
