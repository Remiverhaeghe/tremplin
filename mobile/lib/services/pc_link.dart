// Dépôt du journal sur le PC de la maison : HTTP vers le récepteur `tools/recevoir_diagnostic.py`,
// jamais vers autre chose qu'une adresse de réseau privé. Le jeton part dans l'en-tête et n'est
// jamais noté dans le journal.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../logic/app_log.dart';
import 'app_log.dart';

/// Pourquoi un dépôt a échoué, en une phrase qu'on peut afficher.
class PcLinkException implements Exception {
  const PcLinkException(this.reason);

  final String reason;

  @override
  String toString() => reason;
}

/// Dépôt d'un texte sur le PC ; remplacé par un faux dans les tests.
abstract interface class PcLink {
  Future<void> send(PcBridge pBridge, String pFileName, String pText);
}

class HttpPcLink implements PcLink {
  HttpPcLink({http.Client? pClient}) : _client = pClient ?? http.Client();

  final http.Client _client;

  static const timeout = Duration(seconds: 8);

  @override
  Future<void> send(PcBridge pBridge, String pFileName, String pText) async {
    if (!pBridge.isValid) {
      throw const PcLinkException('adresse, port ou jeton non valide');
    }
    final vBytes = utf8.encode(pText).length;
    if (vBytes > maxBridgeBytes) {
      throw const PcLinkException('fichier trop gros');
    }
    final vTag = 'PC ${maskHost(pBridge.host)}';
    final vUri = Uri(
      scheme: 'http',
      host: pBridge.host.trim(),
      port: pBridge.port,
      path: '/depot',
      queryParameters: {'appli': 'tremplin', 'nom': pFileName},
    );
    try {
      final vResponse = await _client
          .post(
            vUri,
            headers: {
              'Authorization': 'Bearer ${pBridge.token.trim()}',
              'Content-Type': 'text/plain; charset=utf-8',
            },
            body: pText,
          )
          .timeout(timeout);
      if (vResponse.statusCode == 401) {
        log('$vTag : jeton refusé', name: 'pont');
        throw const PcLinkException('jeton refusé par le récepteur');
      }
      if (vResponse.statusCode != 200) {
        log('$vTag : réponse ${vResponse.statusCode}', name: 'pont');
        throw PcLinkException('le récepteur a répondu ${vResponse.statusCode}');
      }
      log('$vTag : $pFileName déposé', name: 'pont');
    } on TimeoutException {
      log('$vTag : pas de réponse en ${timeout.inSeconds} s', name: 'pont');
      throw const PcLinkException('pas de réponse (le récepteur tourne-t-il ?)');
    } on http.ClientException catch (vError) {
      log('$vTag : injoignable (${vError.message})', name: 'pont');
      throw const PcLinkException('récepteur injoignable');
    }
  }
}

/// Où vit le pont : adresse, port et jeton, dans le stockage chiffré du système.
abstract interface class BridgeStore {
  Future<PcBridge> load();

  Future<void> save(PcBridge pBridge);
}

class SecureBridgeStore implements BridgeStore {
  SecureBridgeStore({FlutterSecureStorage? pStorage})
      : _storage = pStorage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const key = 'pc_bridge';

  @override
  Future<PcBridge> load() async => parsePcBridge(await _storage.read(key: key));

  @override
  Future<void> save(PcBridge pBridge) => _storage.write(key: key, value: pcBridgeJson(pBridge));
}

class MemoryBridgeStore implements BridgeStore {
  MemoryBridgeStore([this.bridge = const PcBridge()]);

  PcBridge bridge;

  @override
  Future<PcBridge> load() async => bridge;

  @override
  Future<void> save(PcBridge pBridge) async => bridge = pBridge;
}
