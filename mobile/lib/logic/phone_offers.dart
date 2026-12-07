// Offres en télétravail cherchées par le téléphone lui-même, sans le PC : lecture
// des réponses publiques de Remotive et de Jobicy, tri de ce qui est ouvert depuis
// la France, et fusion avec les offres reçues du PC.

/// Mots cherchés sur Remotive, à une requête chacun.
const defaultPhoneTerms = ['developer', 'flutter', 'symfony'];

/// Au plus cette fréquence entre deux recherches : les deux sites demandent d'espacer les appels.
const phoneSearchEvery = Duration(hours: 6);

/// Offres cherchées par le téléphone gardées au plus, les plus récentes d'abord.
const maxLocalOffers = 150;

/// Description gardée, comme pour les offres envoyées par le PC.
const maxLocalDescription = 4000;

/// Source des offres cherchées par le téléphone ; remplacée dans les tests.
abstract class PhoneOfferSource {
  Future<List<Map<String, dynamic>>> fetch(List<String> pTerms);
}

String offerIdOf(Map<String, dynamic> pOffer) => '${pOffer['source']}/${pOffer['source_id']}';

/// Texte lisible d'une description HTML : balises retirées, entités courantes
/// décodées, lignes vides réduites.
String htmlToText(Object? pHtml) {
  var vText = '${pHtml ?? ''}'
      .replaceAll(RegExp(r'<\s*(br|/p|/li|/h[1-6]|/div)\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<\s*li[^>]*>', caseSensitive: false), '- ')
      .replaceAll(RegExp(r'<[^>]*>'), '');
  const vEntities = {
    '&nbsp;': ' ',
    '&amp;': '&',
    '&lt;': '<',
    '&gt;': '>',
    '&quot;': '"',
    '&#39;': "'",
    '&rsquo;': "'",
    '&eacute;': 'é',
    '&egrave;': 'è',
  };
  vEntities.forEach((pEntity, pChar) => vText = vText.replaceAll(pEntity, pChar));
  final rText = vText
      .split('\n')
      .map((pLine) => pLine.trim())
      .join('\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();

  return rText.length > maxLocalDescription ? rText.substring(0, maxLocalDescription) : rText;
}

/// Vrai si le lieu demandé laisse un candidat en France postuler : monde entier,
/// Europe, France, ou aucun lieu donné.
bool openToFrance(String? pLocation) {
  final vLocation = (pLocation ?? '').toLowerCase().trim();
  if (vLocation.isEmpty) {
    return true;
  }

  return RegExp(r'worldwide|anywhere|global|europe|\beu\b|emea|france|francophone|remote$')
      .hasMatch(vLocation);
}

/// Offre Remotive au format de l'application, ou null sans identifiant ni titre.
Map<String, dynamic>? parseRemotiveJob(Object? pJob) {
  if (pJob is! Map || pJob['id'] == null || '${pJob['title'] ?? ''}'.isEmpty) {
    return null;
  }
  final vLocation = pJob['candidate_required_location'] as String?;
  if (!openToFrance(vLocation)) {
    return null;
  }
  final vSalary = '${pJob['salary'] ?? ''}'.trim();

  return {
    'source': 'remotive',
    'source_id': '${pJob['id']}',
    'title': pJob['title'],
    'company': pJob['company_name'],
    'location': vLocation,
    'contract': pJob['job_type'] == 'freelance' ? 'FREELANCE' : null,
    'url': pJob['url'],
    'remote': true,
    'salary': vSalary.isEmpty ? null : vSalary,
    'description': htmlToText(pJob['description']),
    'published_at': pJob['publication_date'],
    'local': true,
  };
}

/// Offre Jobicy au format de l'application, ou null sans identifiant ni titre.
Map<String, dynamic>? parseJobicyJob(Object? pJob) {
  if (pJob is! Map || pJob['id'] == null || '${pJob['jobTitle'] ?? ''}'.isEmpty) {
    return null;
  }
  final vMin = pJob['salaryMin'];
  final vMax = pJob['salaryMax'];
  final vCurrency = '${pJob['salaryCurrency'] ?? ''}';
  final vSalary = vMin is num && vMax is num ? '$vMin à $vMax $vCurrency'.trim() : null;
  final vType = pJob['jobType'];

  return {
    'source': 'jobicy',
    'source_id': '${pJob['id']}',
    'title': pJob['jobTitle'],
    'company': pJob['companyName'],
    'location': '${pJob['jobGeo'] ?? ''}'.trim().isEmpty ? null : '${pJob['jobGeo']}'.trim(),
    'contract': vType is List && vType.isNotEmpty ? '${vType.first}' : null,
    'url': pJob['url'],
    'remote': true,
    'salary': vSalary,
    'description': htmlToText(pJob['jobDescription']),
    'published_at': pJob['pubDate'],
    'local': true,
  };
}

/// Offres reçues du PC, puis celles cherchées par le téléphone qui n'y sont pas ;
/// le statut donné sur le téléphone est gardé, les plus récentes d'abord et
/// [maxLocalOffers] au plus pour les secondes.
List<Map<String, dynamic>> mergeLocalOffers(
  List<Map<String, dynamic>> pServer,
  List<Map<String, dynamic>> pLocal,
) {
  final vServerIds = {for (final vOffer in pServer) offerIdOf(vOffer)};
  final vSeen = <String>{};
  final vKept = <Map<String, dynamic>>[];
  for (final vOffer in pLocal) {
    final vId = offerIdOf(vOffer);
    if (vOffer['local'] == true && !vServerIds.contains(vId) && vSeen.add(vId)) {
      vKept.add(vOffer);
    }
  }
  vKept.sort(
    (pA, pB) => '${pB['published_at'] ?? ''}'.compareTo('${pA['published_at'] ?? ''}'),
  );

  return [...pServer, ...vKept.take(maxLocalOffers)];
}

/// Offres de [pFound] pas encore connues, dans [pKnown].
List<Map<String, dynamic>> unknownOffers(
  List<Map<String, dynamic>> pKnown,
  List<Map<String, dynamic>> pFound,
) {
  final vKnown = {for (final vOffer in pKnown) offerIdOf(vOffer)};
  final vSeen = <String>{};

  return [
    for (final vOffer in pFound)
      if (!vKnown.contains(offerIdOf(vOffer)) && vSeen.add(offerIdOf(vOffer))) vOffer,
  ];
}

/// Vrai si la dernière recherche date d'assez longtemps (ou n'a jamais eu lieu).
bool isSearchDue(String? pLastIso, DateTime pNow) {
  final vLast = pLastIso == null ? null : DateTime.tryParse(pLastIso);

  return vLast == null || pNow.difference(vLast) >= phoneSearchEvery;
}
