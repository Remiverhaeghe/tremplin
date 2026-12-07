// Tâche d'arrière-plan lancée par Android : synchronise avec le PC, ce qui
// envoie les réponses en attente et signale les nouvelles offres.

import 'app_log.dart';

import 'package:workmanager/workmanager.dart';

import '../revision_state.dart';
import 'file_store.dart';
import 'local_reminders.dart';

@pragma('vm:entry-point')
void checkOffersInBackground() {
  Workmanager().executeTask((pTask, _) async {
    final vStore = FileRevisionStore();
    await appLog.attach(vStore.readText, vStore.writeText);
    log('vérification des offres en arrière-plan', name: 'offres');
    final vState = RevisionState(vStore, reminders: LocalReminders());

    await vState.load();

    if (vState.offerAlertsEnabled) {
      await vState.synchronizeQuietly();
    }

    log('Tâche $pTask terminée', name: 'offres');

    return true;
  });
}
