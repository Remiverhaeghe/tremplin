// Mobilité : ce qu'une offre demande en trajet, d'après le moyen de transport
// et le temps maximal choisis sur le téléphone. Estimations hors ligne, sans
// service d'itinéraire, comme sur le PC.

/// Moyen de transport pour aller travailler.
enum TravelMode { car, transit, bike, walk }

/// Ce qu'une offre demande par rapport à la mobilité choisie.
enum Reach { remote, reachable, tooFar, unknown }

/// La route fait en moyenne 1,3 fois la distance à vol d'oiseau.
const roadDetourFactor = 1.3;

/// Vitesses moyennes en kilomètres par heure, du domicile à la porte du travail.
const _citySpeedKmh = 40.0;
const _roadSpeedKmh = 70.0;
const _citySpanKm = 20.0;
const _transitSpeedKmh = 25.0;
const _bikeSpeedKmh = 15.0;
const _walkSpeedKmh = 4.5;

/// Attente et marche aux arrêts, ajoutées au trajet en transports en commun.
const _transitOverheadMinutes = 15;

/// Temps maximal proposé, en minutes ; 0 veut dire sans limite.
const mobilityMaxChoices = [0, 15, 30, 45, 60, 90, 120];

class MobilityProfile {
  const MobilityProfile({this.mode = TravelMode.car, this.maxMinutes = 0, this.remoteOnly = false});

  final TravelMode mode;

  /// Trajet maximal aller, en minutes ; 0 garde toutes les distances.
  final int maxMinutes;

  /// Ne garder que le télétravail : aucun trajet n'est alors demandé.
  final bool remoteOnly;

  /// Vrai dès qu'un réglage limite les offres.
  bool get limiting => remoteOnly || maxMinutes > 0;

  MobilityProfile copyWith({TravelMode? mode, int? maxMinutes, bool? remoteOnly}) =>
      MobilityProfile(
        mode: mode ?? this.mode,
        maxMinutes: maxMinutes ?? this.maxMinutes,
        remoteOnly: remoteOnly ?? this.remoteOnly,
      );

  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        'maxMinutes': maxMinutes,
        'remoteOnly': remoteOnly,
      };

  /// Relit un profil rangé ; une valeur inconnue ou absente retombe sur le défaut.
  static MobilityProfile fromJson(Object? pJson) {
    if (pJson is! Map) {
      return const MobilityProfile();
    }
    final vMax = pJson['maxMinutes'];

    return MobilityProfile(
      mode: TravelMode.values.firstWhere(
        (vMode) => vMode.name == pJson['mode'],
        orElse: () => TravelMode.car,
      ),
      maxMinutes: vMax is int && mobilityMaxChoices.contains(vMax) ? vMax : 0,
      remoteOnly: pJson['remoteOnly'] == true,
    );
  }
}

/// Minutes de trajet estimées pour [pKm] kilomètres à vol d'oiseau, arrondies à la minute.
int travelMinutes(double pKm, TravelMode pMode) {
  final double vKm = pKm < 0 ? 0 : pKm;
  final vRoadKm = vKm * roadDetourFactor;
  final vMinutes = switch (pMode) {
    TravelMode.car => vRoadKm / (vKm <= _citySpanKm ? _citySpeedKmh : _roadSpeedKmh) * 60,
    TravelMode.transit => vRoadKm / _transitSpeedKmh * 60 + _transitOverheadMinutes,
    TravelMode.bike => vRoadKm / _bikeSpeedKmh * 60,
    TravelMode.walk => vRoadKm / _walkSpeedKmh * 60,
  };

  return vMinutes.round();
}

/// Position de l'offre par rapport au profil. Le télétravail passe avant tout ;
/// sans distance connue, l'offre reste « inconnue » au lieu d'être écartée.
Reach reachOf(Map<String, dynamic> pOffer, MobilityProfile pProfile) {
  if (pOffer['remote'] == true) {
    return Reach.remote;
  }
  final vKm = pOffer['distance_km'];
  if (vKm is! num) {
    return Reach.unknown;
  }
  if (pProfile.remoteOnly) {
    return Reach.tooFar;
  }
  if (pProfile.maxMinutes == 0) {
    return Reach.reachable;
  }

  return travelMinutes(vKm.toDouble(), pProfile.mode) <= pProfile.maxMinutes
      ? Reach.reachable
      : Reach.tooFar;
}

/// Offres à ma portée : le télétravail, ce qui tient dans le temps choisi et ce
/// dont le lieu est inconnu (à vérifier sur l'annonce). Télétravail d'abord, puis
/// le trajet le plus court ; l'ordre d'origine départage.
List<Map<String, dynamic>> withinReach(
  List<Map<String, dynamic>> pOffers,
  MobilityProfile pProfile,
) {
  int rank(Map<String, dynamic> pOffer) => switch (reachOf(pOffer, pProfile)) {
        Reach.remote => 0,
        Reach.reachable => 1,
        Reach.unknown => 2,
        Reach.tooFar => 3,
      };
  final vKept = [
    for (final vOffer in pOffers)
      if (reachOf(vOffer, pProfile) != Reach.tooFar) vOffer,
  ];
  final vIndexed = [for (var vIndex = 0; vIndex < vKept.length; vIndex++) (vIndex, vKept[vIndex])];
  vIndexed.sort((pA, pB) {
    final vByRank = rank(pA.$2).compareTo(rank(pB.$2));
    if (vByRank != 0) {
      return vByRank;
    }
    final vKmA = pA.$2['distance_km'];
    final vKmB = pB.$2['distance_km'];
    if (vKmA is num && vKmB is num && vKmA != vKmB) {
      return vKmA.compareTo(vKmB);
    }

    return pA.$1.compareTo(pB.$1);
  });

  return [for (final vEntry in vIndexed) vEntry.$2];
}
