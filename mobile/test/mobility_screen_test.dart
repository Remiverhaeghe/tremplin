import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jobboard_revision/logic/mobility.dart';
import 'package:jobboard_revision/revision_state.dart';
import 'package:jobboard_revision/screens/offers_screen.dart';

import 'support/fake_reminders.dart';
import 'support/sample_data.dart';

Map<String, dynamic> offer(String pId, String pTitle, {num? pKm, bool? pRemote}) => {
      'source': 'test',
      'source_id': pId,
      'title': pTitle,
      'distance_km': pKm,
      'remote': pRemote,
    };

RevisionState stateWith(List<Map<String, dynamic>> pOffers) =>
    RevisionState(MemoryRevisionStore(), reminders: FakeReminders())..offers = pOffers;

void main() {
  final vOffers = [
    offer('1', 'Loin', pKm: 80),
    offer('2', 'Proche', pKm: 6),
    offer('3', 'Distance', pKm: 300, pRemote: true),
    offer('4', 'Inconnu'),
  ];

  testWidgets('À ma portée écarte le trop loin et met le télétravail en tête', (pTester) async {
    final vState = stateWith(vOffers);
    await vState.savePreference(
      mobilityPreference,
      const MobilityProfile(mode: TravelMode.transit, maxMinutes: 45).toJson(),
    );
    await pTester.pumpWidget(MaterialApp(home: OffersScreen(state: vState)));

    expect(find.text('Loin'), findsOneWidget);

    await pTester.tap(find.byKey(const Key('offers-reach')));
    await pTester.pumpAndSettle();

    expect(find.text('Loin'), findsNothing);
    expect(find.text('Distance'), findsOneWidget);
    expect(find.text('Proche'), findsOneWidget);
    expect(find.text('Inconnu'), findsOneWidget);
    expect(
      pTester.getTopLeft(find.text('Distance')).dy < pTester.getTopLeft(find.text('Proche')).dy,
      isTrue,
    );
    expect(find.text('Télétravail'), findsOneWidget);
    expect(find.text('Lieu à vérifier'), findsOneWidget);
    expect(find.byKey(const Key('offer-reach-2')), findsOneWidget);
  });

  testWidgets('le réglage de la mobilité se range et sert tout de suite', (pTester) async {
    final vState = stateWith(vOffers);
    await pTester.pumpWidget(MaterialApp(home: OffersScreen(state: vState)));

    await pTester.tap(find.byKey(const Key('offers-mobility')));
    await pTester.pumpAndSettle();
    await pTester.tap(find.byKey(const Key('mobility-mode-walk')));
    await pTester.pumpAndSettle();
    await pTester.tap(find.byKey(const Key('mobility-max-30')));
    await pTester.pumpAndSettle();

    expect(vState.mobility.mode, TravelMode.walk);
    expect(vState.mobility.maxMinutes, 30);

    await pTester.tap(find.byKey(const Key('mobility-remote-only')));
    await pTester.pumpAndSettle();
    expect(vState.mobility.remoteOnly, isTrue);

    await pTester.tap(find.byKey(const Key('mobility-reset')));
    await pTester.pumpAndSettle();
    expect(vState.mobility.limiting, isFalse);
    expect(vState.mobility.mode, TravelMode.walk);
  });

  test('filterOffers sans mobilité garde toutes les offres', () {
    expect(filterOffers(vOffers), hasLength(4));
    expect(filterOffers(vOffers, pMobility: const MobilityProfile(remoteOnly: true)), hasLength(2));
  });

  test('filterOffers garde seulement les offres venues des alertes e-mail', () {
    final vMixed = [
      {'source': 'alert', 'source_id': '1'},
      {'source': 'remotive', 'source_id': '2'},
    ];

    expect(filterOffers(vMixed, pAlertsOnly: true), hasLength(1));
    expect(filterOffers(vMixed, pAlertsOnly: true).single['source'], 'alert');
    expect(filterOffers(vMixed), hasLength(2));
  });
}
