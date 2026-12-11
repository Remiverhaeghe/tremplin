// Application Android : fichiers, notifications, widget et vérification des offres.

import 'dart:async';

import 'package:workmanager/workmanager.dart';

import '../revision_state.dart';
import '../services/android_home_widget.dart';
import '../services/app_log.dart';
import '../services/file_store.dart';
import '../services/local_reminders.dart';
import '../services/offer_checks.dart';
import '../services/phone_offer_source.dart';

/// État de l'application, avec ce que le téléphone sait faire.
RevisionState createRevisionState() {
  final vStore = FileRevisionStore();
  unawaited(appLog.attach(vStore.readText, vStore.writeText));

  return _build(vStore);
}

RevisionState _build(FileRevisionStore pStore) => RevisionState(
      pStore,
      reminders: LocalReminders(),
      homeWidget: AndroidHomeWidget(),
      phoneOffers: HttpPhoneOfferSource(),
    );

/// Point d'entrée de la vérification des offres, lancée par Android même application fermée.
Future<void> startBackgroundTasks() => Workmanager().initialize(checkOffersInBackground);
