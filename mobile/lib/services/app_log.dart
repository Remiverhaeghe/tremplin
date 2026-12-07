// Journal local : tout ce que l'application note passe par [log], qui écrit aussi dans la console
// de développement. Le fichier tourne (400 lignes) et reste sur le téléphone, sauf si l'on choisit
// de l'envoyer au PC.

import 'dart:async';
import 'dart:developer' as developer;

import '../logic/app_log.dart';

typedef LogReader = Future<String?> Function(String pName);
typedef LogWriter = Future<void> Function(String pName, String pText);

/// Nom du fichier (ou de la clé du navigateur) du journal.
const logFile = 'journal.txt';

class AppLog {
  AppLog({DateTime Function()? pNow}) : _now = pNow ?? DateTime.now;

  final DateTime Function() _now;
  LogReader? _read;
  LogWriter? _write;
  var _memory = '';
  Future<void> _queue = Future<void>.value();

  /// Branche le journal sur le stockage de l'application. Les lignes notées avant sont gardées.
  Future<void> attach(LogReader pRead, LogWriter pWrite) async {
    _read = pRead;
    _write = pWrite;
    final vEarly = _memory;
    _memory = '';
    if (vEarly.isNotEmpty) {
      await _append(vEarly);
    }
  }

  /// Note une ligne ; l'écriture ne bloque jamais l'appelant et n'échoue jamais bruyamment.
  void note(String pTopic, String pMessage) => _enqueue(logLine(_now(), pTopic, pMessage));

  /// Note une erreur non rattrapée, avec les lignes de pile de l'application.
  void error(Object pError, StackTrace? pStack) => _enqueue(errorLogEntry(_now(), pError, pStack));

  void _enqueue(String pEntry) {
    _queue = _queue.then((_) => _append(pEntry)).catchError((Object _) {
      // Le journal ne doit jamais faire échouer ce qu'il observe.
    });
  }

  Future<void> _append(String pEntry) async {
    final vRead = _read;
    final vWrite = _write;
    if (vRead == null || vWrite == null) {
      _memory = appendLog(_memory, pEntry);

      return;
    }
    // Relu avant chaque ajout : la tâche d'arrière-plan écrit dans le même fichier.
    await vWrite(logFile, appendLog(await vRead(logFile) ?? '', pEntry));
  }

  /// Texte du journal, une fois les écritures en cours terminées.
  Future<String> read() async {
    await _queue;
    final vRead = _read;

    return vRead == null ? _memory : (await vRead(logFile)) ?? '';
  }

  Future<void> clear() async {
    await _queue;
    _memory = '';
    await _write?.call(logFile, '');
  }
}

/// Le journal de l'application ; branché sur le stockage au démarrage.
final AppLog appLog = AppLog();

/// Remplace `log` de `dart:developer` : même appel, mais la ligne va aussi au journal local.
void log(String pMessage, {String name = ''}) {
  developer.log(pMessage, name: name);
  appLog.note(name, pMessage);
}
