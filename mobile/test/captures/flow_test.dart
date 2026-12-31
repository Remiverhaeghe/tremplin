// Parcours de l'appli mobile sur des données fictives : chaque écran atteint est photographié et
// son lien avec l'écran d'où l'on vient est noté dans png/flow.json, pour dessiner le parcours.
@Tags(['captures'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jobboard_revision/l10n/texts.dart';
import 'package:jobboard_revision/main.dart';

import '../widget_test.dart' show buildState;
import 'captures_test.dart' show capture, loadFonts;
import 'flow_crawler.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets(
    'parcours de l\'appli mobile',
    timeout: const Timeout(Duration(minutes: 25)),
    (pTester) async {
      pTester.view.physicalSize = const Size(1080, 2340);
      pTester.view.devicePixelRatio = 3;
      addTearDown(pTester.view.reset);
      debugDisableShadows = false;

      final vState = await pTester.runAsync(() async {
        final rState = await buildState();
        for (var vIndex = 0; vIndex < 6; vIndex++) {
          await rState.recordDive(vIndex < 5, pAt: DateTime(2026, 11, 18, 9, vIndex));
        }
        return rState;
      });
      await pTester.pumpWidget(RevisionApp(state: vState!));
      addTearDown(() => aChosenLanguage = 'system');
      await pTester.runAsync(() => vState.setDisplay(pLanguage: 'fr'));

      await crawlScreens(pTester, capture, pMaxDepth: 3);
      // Remis avant le contrôle des variables de dessin, fait avant les addTearDown
      debugDisableShadows = true;
    },
  );
}
