// Journal local de l'application et pont vers le PC : règles pures, sans Flutter, testées seules.

import 'dart:convert';

import '../services/discovery.dart' show isPrivateAddress;
import 'app_info.dart';

/// Lignes gardées dans le journal ; les plus anciennes sont écartées.
const maxLogLines = 400;

/// Longueur maximale d'un message dans le journal.
const maxLogMessage = 240;

/// Port que le récepteur du PC écoute par défaut.
const defaultBridgePort = 8765;

/// Taille maximale d'un dépôt ; le récepteur la refuse aussi.
const maxBridgeBytes = 25 * 1024 * 1024;

final _ipv4 = RegExp(r'\b\d{1,3}(?:\.\d{1,3}){3}\b');
final _email = RegExp(r'[\w.+-]+@[\w-]+(?:\.[\w-]+)+');
final _bearer = RegExp(r'Bearer\s+\S+', caseSensitive: false);
final _longSecret = RegExp(r'\b[A-Za-z0-9_\-+/=]{24,}\b');
final _spaces = RegExp(r'\s+');

/// Message prêt pour le journal : adresses réseau, courriels, jetons et longues suites opaques
/// masqués, une seule ligne, longueur limitée. Un journal doit pouvoir se partager sans fuite.
String cleanLogMessage(String pMessage) {
  final vMasked = pMessage
      .replaceAll(_bearer, 'Bearer ***')
      .replaceAll(_email, '***@***')
      .replaceAll(_ipv4, '***')
      .replaceAll(_longSecret, '***')
      .replaceAll(_spaces, ' ')
      .trim();
  final rMessage =
      vMasked.length <= maxLogMessage ? vMasked : '${vMasked.substring(0, maxLogMessage)}…';

  return rMessage;
}

String _two(int pValue) => pValue.toString().padLeft(2, '0');

/// `2026-12-07 10:42:13`.
String logTimestamp(DateTime pAt) => '${pAt.year}-${_two(pAt.month)}-${_two(pAt.day)} '
    '${_two(pAt.hour)}:${_two(pAt.minute)}:${_two(pAt.second)}';

/// Une ligne du journal : date, thème entre crochets, message nettoyé.
String logLine(DateTime pAt, String pTopic, String pMessage) {
  final vTopic = pTopic.trim().isEmpty ? 'appli' : pTopic.trim();

  return '${logTimestamp(pAt)} [$vTopic] ${cleanLogMessage(pMessage)}';
}

/// Les premières lignes de la pile qui viennent de l'appli elle-même.
List<String> appFrames(StackTrace? pStack, {int pMax = 4}) => [
      for (final vLine in (pStack?.toString() ?? '').split('\n'))
        if (vLine.contains('package:jobboard_revision/')) vLine.trim(),
    ].take(pMax).toList();

/// Une erreur non rattrapée : type, message nettoyé, puis les lignes de la pile qui sont à nous.
String errorLogEntry(DateTime pAt, Object pError, StackTrace? pStack) {
  final vLines = [
    logLine(pAt, 'erreur', '${pError.runtimeType} $pError'),
    for (final vFrame in appFrames(pStack)) '    $vFrame',
  ];

  return vLines.join('\n');
}

/// Ajoute des lignes au journal et ne garde que les [pMax] dernières.
String appendLog(String pLog, String pEntry, {int pMax = maxLogLines}) {
  final vJoined = pLog.isEmpty ? pEntry : '$pLog\n$pEntry';
  final vLines = vJoined.split('\n');
  final rLog = vLines.length <= pMax ? vJoined : vLines.sublist(vLines.length - pMax).join('\n');

  return rLog;
}

/// Texte déposé sur le PC : la version de l'appli en tête, puis le journal.
String logReport(String pLog) => 'Tremplin $appVersion\n${pLog.isEmpty ? '(journal vide)' : pLog}';

/// Adresse pour le journal : début et fin, sans le troisième nombre (`192.168.x.42`).
String maskHost(String pHost) {
  final vParts = pHost.trim().split('.');

  return vParts.length == 4 ? '${vParts[0]}.${vParts[1]}.x.${vParts[3]}' : '?';
}

/// Où déposer : adresse, port et jeton du récepteur (`tools/recevoir_diagnostic.py`).
class PcBridge {
  const PcBridge({
    this.host = '',
    this.port = defaultBridgePort,
    this.token = '',
    this.auto = false,
    this.lastSent,
  });

  final String host;
  final int port;
  final String token;

  /// Envoi du journal au PC à l'ouverture de l'appli, sans geste, au plus toutes les six heures.
  final bool auto;

  /// Dernier dépôt réussi, tous modes confondus.
  final DateTime? lastSent;

  /// Prêt à servir : une adresse de réseau privé, un port valide et un jeton d'au moins 8 signes.
  bool get isValid =>
      isPrivateAddress(host.trim()) && port >= 1024 && port <= 65535 && token.trim().length >= 8;

  PcBridge copyWith({String? host, int? port, String? token, bool? auto, DateTime? lastSent}) =>
      PcBridge(
        host: host ?? this.host,
        port: port ?? this.port,
        token: token ?? this.token,
        auto: auto ?? this.auto,
        lastSent: lastSent ?? this.lastSent,
      );
}

/// Écart minimal entre deux envois automatiques du journal.
const autoSendGap = Duration(hours: 6);

/// L'envoi automatique est-il dû ? Réglé, valide, et le dernier dépôt date de plus de six heures.
bool autoSendDue(PcBridge pBridge, DateTime pNow) {
  final vLast = pBridge.lastSent;

  return pBridge.auto &&
      pBridge.isValid &&
      (vLast == null || pNow.difference(vLast) >= autoSendGap);
}

String pcBridgeJson(PcBridge pBridge) => jsonEncode({
      'version': 1,
      'host': pBridge.host,
      'port': pBridge.port,
      'token': pBridge.token,
      'auto': pBridge.auto,
      if (pBridge.lastSent != null) 'lastSent': pBridge.lastSent!.millisecondsSinceEpoch,
    });

/// Relit le pont rangé ; un texte abîmé ou absent donne un pont vide.
PcBridge parsePcBridge(String? pText) {
  if (pText == null) {
    return const PcBridge();
  }
  try {
    final vDecoded = jsonDecode(pText);
    if (vDecoded is! Map<String, dynamic>) {
      return const PcBridge();
    }
    final vHost = vDecoded['host'];
    final vPort = vDecoded['port'];
    final vToken = vDecoded['token'];

    return PcBridge(
      host: vHost is String ? vHost : '',
      port: vPort is int ? vPort : defaultBridgePort,
      token: vToken is String ? vToken : '',
      auto: vDecoded['auto'] == true,
      lastSent: vDecoded['lastSent'] is int
          ? DateTime.fromMillisecondsSinceEpoch(vDecoded['lastSent'] as int)
          : null,
    );
  } on FormatException {
    return const PcBridge();
  }
}

/// Nom du fichier déposé, jamais deux fois le même : `tremplin-journal-20261207-104213.txt`.
String bridgeFileName(DateTime pAt) => 'tremplin-journal-${pAt.year}${_two(pAt.month)}'
    '${_two(pAt.day)}-${_two(pAt.hour)}${_two(pAt.minute)}${_two(pAt.second)}.txt';
