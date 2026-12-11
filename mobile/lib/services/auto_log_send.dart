// Envoi automatique du journal au PC : à l'ouverture de l'appli, si le pont est réglé et si le
// dernier dépôt date de plus de six heures. Un échec n'est jamais montré : le prochain essai viendra
// à la prochaine ouverture.

import '../logic/app_log.dart';
import 'app_log.dart';
import 'pc_link.dart';

/// Renvoie vrai quand un dépôt a eu lieu.
Future<bool> autoSendLog({
  required BridgeStore pStore,
  required PcLink pLink,
  required AppLog pLog,
  DateTime Function()? pNow,
}) async {
  final vNow = (pNow ?? DateTime.now)();
  final vBridge = await pStore.load();
  if (!autoSendDue(vBridge, vNow)) {
    return false;
  }
  try {
    await pLink.send(vBridge, bridgeFileName(vNow), logReport(await pLog.read()));
  } on PcLinkException {
    return false;
  }
  await pStore.save(vBridge.copyWith(lastSent: vNow));

  return true;
}
