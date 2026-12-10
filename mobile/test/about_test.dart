// Écran « À propos » : version suivie de pubspec.yaml, langue choisie, entrée du menu Plus.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jobboard_revision/l10n/texts.dart';
import 'package:jobboard_revision/logic/app_info.dart';
import 'package:jobboard_revision/screens/about_screen.dart';
import 'package:jobboard_revision/screens/hub_tabs.dart';
import 'package:jobboard_revision/screens/logs_screen.dart';

import 'widget_test.dart' show buildState;

void main() {
  test('La version affichée suit celle de pubspec.yaml', () {
    final vLine =
        File('pubspec.yaml').readAsLinesSync().firstWhere((pLine) => pLine.startsWith('version:'));

    expect(vLine.split(':').last.trim().split('+').first, appVersion);
  });

  test('La langue choisie se lit dans la langue affichée', () {
    final vFrench = lookupAppLocalizations(const Locale('fr'));
    final vEnglish = lookupAppLocalizations(const Locale('en'));

    expect(languageName(vFrench, 'system'), 'Comme le téléphone');
    expect(languageName(vEnglish, 'system'), 'Same as the phone');
    expect(languageName(vFrench, 'en'), 'English');
  });

  test('Le signalement prérempli porte la version et la question, rien de personnel', () {
    final vUri = reportIssueUri(pQuestion: ' Combien font 2 + 2 ? ');

    expect(vUri.toString(), startsWith('$sourceUrl/issues/new?'));
    expect(vUri.queryParameters['title'], 'Question fausse : Combien font 2 + 2 ?');
    expect(vUri.queryParameters['body'], contains('Version : $appVersion'));
    expect(vUri.queryParameters['body'], contains('Question : Combien font 2 + 2 ?'));
    expect(reportIssueUri().queryParameters['title'], 'Question fausse');
    expect(reportIssueUri().queryParameters['body'], isNot(contains('Question :')));
  });

  testWidgets('Le menu Plus mène à l écran À propos', (pTester) async {
    final vState = await pTester.runAsync(buildState);

    await pTester.pumpWidget(MaterialApp(home: MoreTab(state: vState!, onExam: null)));
    // La tuile est la dernière de la liste : on la fait entrer en entier avant de la toucher
    final vTile = find.widgetWithText(ListTile, 'À propos');
    await pTester.scrollUntilVisible(vTile, 200);
    await pTester.ensureVisible(vTile);
    await pTester.pumpAndSettle();
    await pTester.tap(vTile);
    await pTester.pumpAndSettle();

    expect(find.byType(AboutScreen), findsOneWidget);
    expect(find.text('Version $appVersion'), findsOneWidget);
    expect(find.text('Comme le téléphone'), findsOneWidget);
    expect(find.text(sourceUrl), findsOneWidget);
  });

  testWidgets('À propos ouvre le journal', (pTester) async {
    final vState = await pTester.runAsync(buildState);

    await pTester.pumpWidget(MaterialApp(home: AboutScreen(state: vState!)));
    await pTester.tap(find.byKey(const Key('about-logs')));
    await pTester.pumpAndSettle();

    expect(find.byType(LogsScreen), findsOneWidget);
  });
}
