import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jobboard_revision/logic/phone_offers.dart';
import 'package:jobboard_revision/revision_state.dart';
import 'package:jobboard_revision/screens/offers_screen.dart';
import 'package:jobboard_revision/screens/phone_terms_dialog.dart';

import 'support/fake_reminders.dart';
import 'support/sample_data.dart';

class _FakeSource implements PhoneOfferSource {
  _FakeSource(this.offers);

  final List<Map<String, dynamic>> offers;
  var calls = 0;
  List<String> lastTerms = const [];

  @override
  Future<List<Map<String, dynamic>>> fetch(List<String> pTerms) async {
    calls++;
    lastTerms = pTerms;

    return offers;
  }
}

Map<String, dynamic> local(String pId, {String pDate = '2026-12-01'}) => {
      'source': 'remotive',
      'source_id': pId,
      'title': 'Dev $pId',
      'published_at': pDate,
      'remote': true,
      'local': true,
    };

RevisionState stateWith(PhoneOfferSource? pSource) =>
    RevisionState(MemoryRevisionStore(), reminders: FakeReminders(), phoneOffers: pSource);

void main() {
  group('lecture des réponses', () {
    test('htmlToText retire les balises et décode les entités', () {
      expect(
        htmlToText('<p>Rejoignez-nous &amp; codez</p><ul><li>Flutter</li><li>Dart</li></ul>'),
        'Rejoignez-nous & codez\n- Flutter\n- Dart',
      );
      expect(htmlToText(null), '');
    });

    test('openToFrance accepte le monde, l\'Europe et la France, refuse le reste', () {
      expect(openToFrance('Worldwide'), isTrue);
      expect(openToFrance('Europe'), isTrue);
      expect(openToFrance(null), isTrue);
      expect(openToFrance('USA Only'), isFalse);
      expect(openToFrance('Canada, Brazil'), isFalse);
    });

    test('une offre Remotive devient une offre en télétravail', () {
      final vOffer = parseRemotiveJob({
        'id': 7,
        'title': 'Flutter Developer',
        'company_name': 'Acme',
        'candidate_required_location': 'Worldwide',
        'url': 'https://remotive.com/job/7',
        'salary': '60k',
        'job_type': 'freelance',
        'description': '<p>Mobile</p>',
        'publication_date': '2026-12-02T08:00:00',
      })!;

      expect(vOffer['source'], 'remotive');
      expect(vOffer['source_id'], '7');
      expect(vOffer['remote'], isTrue);
      expect(vOffer['local'], isTrue);
      expect(vOffer['contract'], 'FREELANCE');
      expect(vOffer['salary'], '60k');
      expect(vOffer['description'], 'Mobile');
    });

    test('Remotive : sans identifiant, sans titre ou fermé à la France, rien', () {
      expect(parseRemotiveJob(null), isNull);
      expect(parseRemotiveJob({'id': 1, 'title': ''}), isNull);
      expect(
        parseRemotiveJob({'id': 1, 'title': 'Dev', 'candidate_required_location': 'USA Only'}),
        isNull,
      );
    });

    test('une offre Jobicy garde salaire, contrat et lieu', () {
      final vOffer = parseJobicyJob({
        'id': 9,
        'jobTitle': 'Backend Engineer',
        'companyName': 'Beta',
        'jobGeo': ' France ',
        'jobType': ['full-time'],
        'salaryMin': 40000,
        'salaryMax': 55000,
        'salaryCurrency': 'EUR',
        'jobDescription': '<b>PHP</b>',
        'pubDate': '2026-12-03',
        'url': 'https://jobicy.com/9',
      })!;

      expect(vOffer['source'], 'jobicy');
      expect(vOffer['location'], 'France');
      expect(vOffer['contract'], 'full-time');
      expect(vOffer['salary'], '40000 à 55000 EUR');
      expect(vOffer['description'], 'PHP');
      expect(parseJobicyJob({'jobTitle': 'x'}), isNull);
    });
  });

  group('fusion', () {
    test('les offres du PC passent d\'abord, un doublon du PC est écarté', () {
      final vMerged = mergeLocalOffers(
        [
          {'source': 'remotive', 'source_id': '1', 'title': 'Du PC'},
        ],
        [local('1'), local('2', pDate: '2026-12-02'), local('3', pDate: '2026-12-05')],
      );

      expect([for (final vOffer in vMerged) vOffer['source_id']], ['1', '3', '2']);
      expect(vMerged.first['title'], 'Du PC');
    });

    test('les offres du téléphone sont limitées en nombre', () {
      final vLocal = [for (var vIndex = 0; vIndex < 200; vIndex++) local('$vIndex')];

      expect(mergeLocalOffers(const [], vLocal), hasLength(maxLocalOffers));
    });

    test('unknownOffers écarte les offres connues et les doublons', () {
      final vNew = unknownOffers([local('1')], [local('1'), local('2'), local('2')]);

      expect([for (final vOffer in vNew) vOffer['source_id']], ['2']);
    });

    test('la recherche est due après six heures', () {
      final vNow = DateTime(2026, 12, 7, 12);

      expect(isSearchDue(null, vNow), isTrue);
      expect(isSearchDue('pas une date', vNow), isTrue);
      expect(isSearchDue(DateTime(2026, 12, 7, 8).toIso8601String(), vNow), isFalse);
      expect(isSearchDue(DateTime(2026, 12, 7, 6).toIso8601String(), vNow), isTrue);
    });
  });

  group('RevisionState', () {
    test('sans source, aucune recherche', () async {
      expect(await stateWith(null).refreshPhoneOffers(), 0);
    });

    test('les offres trouvées s\'ajoutent, sans doublon, et la recherche se range', () async {
      final vSource = _FakeSource([local('1'), local('2')]);
      final vState = stateWith(vSource);
      final vNow = DateTime(2026, 12, 7, 9);

      expect(await vState.refreshPhoneOffers(pNow: vNow), 2);
      expect(vState.offers, hasLength(2));
      expect(vState.offers.first['first_seen_at'], vNow.toIso8601String());
      expect(vSource.lastTerms, defaultPhoneTerms);
      expect(await vState.store.loadOffers(), hasLength(2));

      // Moins de six heures plus tard : pas de nouvel appel
      expect(await vState.refreshPhoneOffers(pNow: vNow.add(const Duration(hours: 1))), 0);
      expect(vSource.calls, 1);

      // Forcée, rien de nouveau
      expect(await vState.refreshPhoneOffers(pForce: true, pNow: vNow), 0);
      expect(vSource.calls, 2);
      expect(vState.offers, hasLength(2));
    });

    test('les mots cherchés sont ceux du réglage quand il existe', () async {
      final vState = stateWith(_FakeSource(const []));
      await vState.savePreference(phoneTermsPreference, ['java', ' ', 'vue']);

      expect(vState.phoneTerms, ['java', 'vue']);
    });

    test('le statut donné à une offre du téléphone est gardé à la recherche suivante', () async {
      final vState = stateWith(_FakeSource([local('1'), local('2')]));
      await vState.refreshPhoneOffers(pNow: DateTime(2026, 12, 7, 9));

      await vState.setOfferStatus(vState.offers.first, 'INTERESTED');
      await vState.refreshPhoneOffers(pForce: true, pNow: DateTime(2026, 12, 7, 20));

      expect(
        [for (final vOffer in vState.offers) vOffer['status']],
        containsAll(['INTERESTED', null]),
      );
    });
  });

  testWidgets('le bouton Chercher des offres ajoute des offres à la liste', (pTester) async {
    final vState = stateWith(_FakeSource([local('1')]));
    await pTester.pumpWidget(MaterialApp(home: OffersScreen(state: vState)));
    await pTester.pumpAndSettle();

    // L'ouverture a déjà cherché une première fois
    expect(find.text('Dev 1'), findsOneWidget);

    await pTester.tap(find.byKey(const Key('offers-search')));
    await pTester.pumpAndSettle();

    expect(find.text('Aucune nouvelle offre trouvée.'), findsOneWidget);
  });

  test('parseTerms nettoie la saisie : vides, doublons et limite de trois', () {
    expect(parseTerms(' Flutter, flutter ;; java\nvue, php'), ['Flutter', 'java', 'vue']);
    expect(parseTerms('  '), isEmpty);
  });

  testWidgets('le dialogue des mots range la saisie, vide revient aux mots par défaut', (
    pTester,
  ) async {
    final vState = stateWith(_FakeSource(const []));
    await pTester.pumpWidget(MaterialApp(home: OffersScreen(state: vState)));
    await pTester.pumpAndSettle();

    await pTester.tap(find.byKey(const Key('offers-terms')));
    await pTester.pumpAndSettle();
    await pTester.enterText(find.byKey(const Key('phone-terms-field')), 'java, vue');
    await pTester.tap(find.byKey(const Key('phone-terms-save')));
    await pTester.pumpAndSettle();

    expect(vState.phoneTerms, ['java', 'vue']);

    await pTester.tap(find.byKey(const Key('offers-terms')));
    await pTester.pumpAndSettle();
    await pTester.enterText(find.byKey(const Key('phone-terms-field')), '');
    await pTester.tap(find.byKey(const Key('phone-terms-save')));
    await pTester.pumpAndSettle();

    expect(vState.phoneTerms, defaultPhoneTerms);
  });
}
