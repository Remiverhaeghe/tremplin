// Version web : stockage du navigateur ; ni notification, ni widget, ni tâche de fond.

import 'dart:async';

import '../revision_state.dart';
import '../services/app_log.dart';
import '../services/web_store.dart';

/// État de l'application dans le navigateur.
RevisionState createRevisionState() {
  final vStore = WebRevisionStore();
  unawaited(appLog.attach(vStore.readText, vStore.writeText));

  return RevisionState(vStore);
}

/// Le navigateur ne relance pas l'application fermée : rien à démarrer.
Future<void> startBackgroundTasks() async {}
