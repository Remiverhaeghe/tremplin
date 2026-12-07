import 'package:flutter_test/flutter_test.dart';
import 'package:jobboard_revision/logic/mobility.dart';

Map<String, dynamic> offer(String pId, {num? pKm, bool? pRemote}) => {
      'source': 'test',
      'source_id': pId,
      'distance_km': pKm,
      'remote': pRemote,
    };

void main() {
  group('travelMinutes', () {
    test('en voiture, ville puis route', () {
      expect(travelMinutes(10, TravelMode.car), 20);
      expect(travelMinutes(50, TravelMode.car), 56);
    });

    test('en transports en commun, avec l\'attente aux arrêts', () {
      expect(travelMinutes(10, TravelMode.transit), 46);
    });

    test('à vélo et à pied', () {
      expect(travelMinutes(10, TravelMode.bike), 52);
      expect(travelMinutes(2, TravelMode.walk), 35);
    });

    test('une distance négative compte pour zéro', () {
      expect(travelMinutes(-3, TravelMode.bike), 0);
    });
  });

  group('MobilityProfile', () {
    test('sans réglage, rien ne limite', () {
      expect(const MobilityProfile().limiting, isFalse);
      expect(const MobilityProfile(maxMinutes: 30).limiting, isTrue);
      expect(const MobilityProfile(remoteOnly: true).limiting, isTrue);
    });

    test('aller-retour par JSON', () {
      const vProfile = MobilityProfile(mode: TravelMode.transit, maxMinutes: 45, remoteOnly: true);

      final vBack = MobilityProfile.fromJson(vProfile.toJson());

      expect(vBack.mode, TravelMode.transit);
      expect(vBack.maxMinutes, 45);
      expect(vBack.remoteOnly, isTrue);
    });

    test('une valeur inconnue retombe sur le défaut', () {
      final vBack = MobilityProfile.fromJson({'mode': 'fusée', 'maxMinutes': 7});

      expect(vBack.mode, TravelMode.car);
      expect(vBack.maxMinutes, 0);
      expect(MobilityProfile.fromJson(null).limiting, isFalse);
    });
  });

  group('reachOf', () {
    const vProfile = MobilityProfile(mode: TravelMode.transit, maxMinutes: 60);

    test('le télétravail passe avant la distance', () {
      expect(reachOf(offer('a', pKm: 500, pRemote: true), vProfile), Reach.remote);
    });

    test('sans distance, l\'offre est inconnue et non écartée', () {
      expect(reachOf(offer('a'), vProfile), Reach.unknown);
    });

    test('dans le temps choisi ou trop loin', () {
      expect(reachOf(offer('a', pKm: 10), vProfile), Reach.reachable);
      expect(reachOf(offer('a', pKm: 40), vProfile), Reach.tooFar);
    });

    test('sans limite, toute distance connue est à portée', () {
      expect(reachOf(offer('a', pKm: 900), const MobilityProfile()), Reach.reachable);
    });

    test('télétravail seul : une offre sur place est trop loin', () {
      expect(reachOf(offer('a', pKm: 1), const MobilityProfile(remoteOnly: true)), Reach.tooFar);
    });
  });

  group('withinReach', () {
    test('écarte le trop loin, met le télétravail en tête puis le plus court', () {
      const vProfile = MobilityProfile(mode: TravelMode.transit, maxMinutes: 60);
      final vOffers = [
        offer('loin', pKm: 40),
        offer('inconnue'),
        offer('proche', pKm: 5),
        offer('moyenne', pKm: 12),
        offer('remote', pKm: 300, pRemote: true),
      ];

      final vIds = [for (final vOffer in withinReach(vOffers, vProfile)) vOffer['source_id']];

      expect(vIds, ['remote', 'proche', 'moyenne', 'inconnue']);
    });

    test('à rang égal, l\'ordre d\'origine est gardé', () {
      final vOffers = [offer('b'), offer('a')];

      final vIds = [
        for (final vOffer in withinReach(vOffers, const MobilityProfile())) vOffer['source_id'],
      ];

      expect(vIds, ['b', 'a']);
    });
  });
}
