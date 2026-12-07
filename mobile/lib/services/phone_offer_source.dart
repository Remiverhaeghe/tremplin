// Recherche d'offres en télétravail directement depuis le téléphone, sur les API
// publiques de Remotive et de Jobicy (sans clé, sans compte). Seuls ces deux
// serveurs sont appelés, avec des mots de recherche, jamais de donnée personnelle.

import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:http/http.dart' as http;

import '../logic/phone_offers.dart';

class HttpPhoneOfferSource implements PhoneOfferSource {
  HttpPhoneOfferSource({http.Client? pClient}) : client = pClient ?? http.Client();

  final http.Client client;

  static const timeout = Duration(seconds: 12);

  /// Remotive demande d'espacer les appels : trois mots au plus par recherche.
  static const maxTerms = 3;

  Future<Object?> getJson(Uri pUri) async {
    final vResponse = await client
        .get(pUri, headers: const {'Accept': 'application/json'})
        .timeout(timeout);
    if (vResponse.statusCode != 200) {
      throw http.ClientException('code ${vResponse.statusCode}', pUri);
    }

    return jsonDecode(utf8.decode(vResponse.bodyBytes));
  }

  @override
  Future<List<Map<String, dynamic>>> fetch(List<String> pTerms) async {
    final rOffers = <Map<String, dynamic>>[];

    for (final vTerm in pTerms.take(maxTerms)) {
      try {
        final vData = await getJson(
          Uri.https('remotive.com', '/api/remote-jobs', {'search': vTerm, 'limit': '50'}),
        );
        final vJobs = vData is Map ? vData['jobs'] : null;
        for (final vJob in vJobs is List ? vJobs : const []) {
          final vOffer = parseRemotiveJob(vJob);
          if (vOffer != null) {
            rOffers.add(vOffer);
          }
        }
      } on Exception catch (vException) {
        log('Remotive non lu ($vTerm) : $vException', name: 'offers');
      }
    }

    try {
      final vData = await getJson(
        Uri.https('jobicy.com', '/api/v2/remote-jobs', {'count': '50', 'geo': 'france'}),
      );
      final vJobs = vData is Map ? vData['jobs'] : null;
      for (final vJob in vJobs is List ? vJobs : const []) {
        final vOffer = parseJobicyJob(vJob);
        if (vOffer != null) {
          rOffers.add(vOffer);
        }
      }
    } on Exception catch (vException) {
      log('Jobicy non lu : $vException', name: 'offers');
    }

    return rOffers;
  }
}
