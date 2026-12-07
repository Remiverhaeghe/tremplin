// Réglage de la mobilité : moyen de transport, trajet maximal, télétravail seul.
// Chaque changement est rangé tout de suite et s'applique à la liste des offres.

import 'package:flutter/material.dart';

import '../l10n/texts.dart';
import '../logic/mobility.dart';
import '../revision_state.dart';

/// Ouvre le réglage de la mobilité en bas de l'écran.
Future<void> showMobilitySheet(BuildContext pContext, RevisionState pState) =>
    showModalBottomSheet<void>(
      context: pContext,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => MobilitySheet(state: pState),
    );

class MobilitySheet extends StatelessWidget {
  const MobilitySheet({super.key, required this.state});

  final RevisionState state;

  Future<void> save(MobilityProfile pProfile) =>
      state.savePreference(mobilityPreference, pProfile.toJson());

  @override
  Widget build(BuildContext context) {
    final vTexts = context.texts;
    final vTheme = Theme.of(context);
    final vModeLabels = {
      TravelMode.car: vTexts.mobilityCar,
      TravelMode.transit: vTexts.mobilityTransit,
      TravelMode.bike: vTexts.mobilityBike,
      TravelMode.walk: vTexts.mobilityWalk,
    };

    return SafeArea(
      child: ListenableBuilder(
        listenable: state,
        builder: (_, __) {
          final vProfile = state.mobility;

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(vTexts.offersMobilite, style: vTheme.textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(vTexts.mobilityIntro, style: vTheme.textTheme.bodySmall),
                const SizedBox(height: 16),
                Text(vTexts.mobilityMode, style: vTheme.textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final vEntry in vModeLabels.entries)
                      ChoiceChip(
                        key: Key('mobility-mode-${vEntry.key.name}'),
                        label: Text(vEntry.value),
                        selected: vProfile.mode == vEntry.key,
                        onSelected: (_) => save(vProfile.copyWith(mode: vEntry.key)),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(vTexts.mobilityMax, style: vTheme.textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final vMinutes in mobilityMaxChoices)
                      ChoiceChip(
                        key: Key('mobility-max-$vMinutes'),
                        label: Text(
                          vMinutes == 0
                              ? vTexts.mobilityNoLimit
                              : vTexts.mobilityMinutes('$vMinutes'),
                        ),
                        selected: vProfile.maxMinutes == vMinutes,
                        onSelected: (_) => save(vProfile.copyWith(maxMinutes: vMinutes)),
                      ),
                  ],
                ),
                SwitchListTile(
                  key: const Key('mobility-remote-only'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(vTexts.mobilityRemoteOnly),
                  subtitle: Text(vTexts.mobilityRemoteOnlyHelp),
                  value: vProfile.remoteOnly,
                  onChanged: (pOn) => save(vProfile.copyWith(remoteOnly: pOn)),
                ),
                if (vProfile.limiting)
                  TextButton(
                    key: const Key('mobility-reset'),
                    onPressed: () => save(vProfile.copyWith(maxMinutes: 0, remoteOnly: false)),
                    child: Text(vTexts.mobilityReset),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
