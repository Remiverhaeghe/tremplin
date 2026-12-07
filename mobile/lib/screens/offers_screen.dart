// Nouvelles offres de la semaine, les mieux notées en tête, puis offres retenues
// gardées hors ligne : lecture, ouverture de l'annonce et statut envoyé au PC à
// la synchronisation.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/texts.dart';
import '../logic/mobility.dart';
import '../revision_state.dart';
import '../theme.dart';
import 'cv_apply_screen.dart';
import 'mobility_sheet.dart';
import 'phone_terms_dialog.dart';
import 'offer_detail_screen.dart';
import 'triage_screen.dart';

/// Ouvre l'annonce dans le navigateur ; seules les adresses web sont ouvertes.
Future<void> openOfferUrl(BuildContext pContext, Map<String, dynamic> pOffer) async {
  final vMessenger = ScaffoldMessenger.of(pContext);
  final vFailed = pContext.texts.offersAnnonceNPasPu;
  final vUri = Uri.tryParse('${pOffer['url'] ?? ''}');

  final vOpened = vUri != null &&
      (vUri.scheme == 'https' || vUri.scheme == 'http') &&
      await launchUrl(vUri, mode: LaunchMode.externalApplication);

  if (!vOpened) {
    vMessenger.showSnackBar(SnackBar(content: Text(vFailed)));
  }
}

/// Offres affichées selon les filtres : près de chez moi, retenues, venues des alertes e-mail, et à ma
/// portée selon la mobilité choisie (télétravail d'abord, puis le trajet le plus court).
List<Map<String, dynamic>> filterOffers(
  List<Map<String, dynamic>> pOffers, {
  bool pNearOnly = false,
  bool pRetainedOnly = false,
  bool pAlertsOnly = false,
  MobilityProfile? pMobility,
}) {
  final vKept = [
    for (final vOffer in pOffers)
      if ((!pNearOnly || vOffer['near'] == true) &&
          (!pRetainedOnly || retainedStatuses.contains(vOffer['status'])) &&
          (!pAlertsOnly || vOffer['source'] == 'alert'))
        vOffer,
  ];

  return pMobility == null ? vKept : withinReach(vKept, pMobility);
}

class OffersScreen extends StatefulWidget {
  const OffersScreen({super.key, required this.state});

  final RevisionState state;

  @override
  State<OffersScreen> createState() => _OffersScreenState();
}

class _OffersScreenState extends State<OffersScreen> {
  /// Seules les offres dans le rayon des alertes réglé sur le PC.
  bool nearOnly = false;

  /// Seules les offres retenues, lisibles même sans réseau.
  bool retainedOnly = false;

  /// Seules les offres à portée de la mobilité choisie, le télétravail en tête.
  bool reachOnly = false;

  /// Seules les offres tirées des alertes e-mail du PC, à trier.
  bool alertsOnly = false;

  @override
  void initState() {
    super.initState();
    // Des offres en télétravail cherchées par le téléphone, au plus toutes les six heures
    unawaited(widget.state.refreshPhoneOffers());
  }

  Future<void> searchNow() async {
    final vMessenger = ScaffoldMessenger.of(context);
    final vTexts = context.texts;
    final vCount = await widget.state.refreshPhoneOffers(pForce: true);
    vMessenger.showSnackBar(
      SnackBar(
        content: Text(
          vCount == 0 ? vTexts.offersAucuneNouvelleTrouvee : vTexts.offersNouvellesTrouvees(vCount),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vState = widget.state;

    final rScreen = Scaffold(
      appBar: AppBar(
        title: Text(context.texts.offersOffres),
        actions: [
          IconButton(
            key: const Key('offers-search'),
            tooltip: context.texts.offersChercher,
            icon: const Icon(Icons.travel_explore),
            onPressed: searchNow,
          ),
          IconButton(
            key: const Key('offers-terms'),
            tooltip: context.texts.phoneTermsTitre,
            icon: const Icon(Icons.manage_search),
            onPressed: () => showPhoneTermsDialog(context, vState),
          ),
          IconButton(
            key: const Key('offers-mobility'),
            tooltip: context.texts.offersMobilite,
            icon: const Icon(Icons.directions_walk),
            onPressed: () => showMobilitySheet(context, vState),
          ),
          IconButton(
            tooltip: context.texts.commonTriRapide,
            icon: const Icon(Icons.swipe),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => TriageScreen(state: vState)),
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: vState,
        builder: (_, __) {
          final vHasNear = vState.offers.any((vOffer) => vOffer['near'] == true);
          final vHasAlerts = vState.offers.any((vOffer) => vOffer['source'] == 'alert');
          final vOffers = filterOffers(
            vState.offers,
            pNearOnly: nearOnly,
            pRetainedOnly: retainedOnly,
            pAlertsOnly: alertsOnly,
            pMobility: reachOnly ? vState.mobility : null,
          );

          if (vState.offers.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  context.texts.offersAucuneOffreRecueOffres,
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              Wrap(
                spacing: 8,
                children: [
                  FilterChip(
                    avatar: const Icon(Icons.bookmark_outline, size: 18),
                    label: Text(context.texts.offersRetenues),
                    selected: retainedOnly,
                    onSelected: (pSelected) => setState(() => retainedOnly = pSelected),
                  ),
                  FilterChip(
                    key: const Key('offers-reach'),
                    avatar: const Icon(Icons.accessible_forward, size: 18),
                    label: Text(context.texts.offersAMaPortee),
                    selected: reachOnly,
                    onSelected: (pSelected) => setState(() => reachOnly = pSelected),
                  ),
                  // Ce filtre n'apparaît qu'avec des offres venues des alertes e-mail.
                  if (vHasAlerts)
                    FilterChip(
                      key: const Key('offers-alerts'),
                      avatar: const Icon(Icons.mail_outline, size: 18),
                      label: Text(context.texts.offersAlertes),
                      selected: alertsOnly,
                      onSelected: (pSelected) => setState(() => alertsOnly = pSelected),
                    ),
                  // Ce filtre n'apparaît qu'avec un domicile et un rayon réglés sur le PC.
                  if (vHasNear)
                    FilterChip(
                      avatar: const Icon(Icons.place_outlined, size: 18),
                      label: Text(context.texts.offersPresChezMoi),
                      selected: nearOnly,
                      onSelected: (pSelected) => setState(() => nearOnly = pSelected),
                    ),
                ],
              ),
              if (vOffers.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(context.texts.offersAucuneOffrePourCes, textAlign: TextAlign.center),
                ),
              for (final vOffer in vOffers) OfferCard(state: vState, offer: vOffer),
            ],
          );
        },
      ),
    );

    return rScreen;
  }
}

/// Une offre : poste, entreprise, lieu, correspondance et statut à choisir.
class OfferCard extends StatelessWidget {
  const OfferCard({super.key, required this.state, required this.offer});

  final RevisionState state;
  final Map<String, dynamic> offer;

  Future<void> open(BuildContext pContext) => openOfferUrl(pContext, offer);

  @override
  Widget build(BuildContext context) {
    final vTheme = Theme.of(context);
    final vScore = offer['match_score'];
    final vStatus = offer['status'] as String?;
    final vDistance = offer['distance_km'];
    final vSimilarTo = offer['similar_to'];
    // Un entretien se décide sur le PC : le statut s'affiche sans menu.
    final vLocked = vStatus != null && !offerStatuses.containsKey(vStatus);
    final vStatusLabel = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Text(
        offerStatusLabels[vStatus] ?? 'Statut',
        style: TextStyle(
          color: vStatus == 'APPLIED' || vLocked
              ? successColorOf(context)
              : vTheme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    final vReach = reachOf(offer, state.mobility);
    final vReachText = switch (vReach) {
      Reach.remote => context.texts.offersReachRemote,
      // Sans réglage de mobilité, un lieu inconnu n'a rien à signaler
      Reach.unknown => state.mobility.limiting ? context.texts.offersReachUnknown : null,
      _ => offer['distance_km'] is num
          ? context.texts.offersReachMinutes(
              '${travelMinutes((offer['distance_km'] as num).toDouble(), state.mobility.mode)}',
            )
          : null,
    };
    final vDetails = [
      offer['company'],
      offer['location'],
      if (vDistance != null) '$vDistance km',
      offer['contract'],
      if (vSimilarTo != null) context.texts.offersProche('$vSimilarTo'),
    ].where((vValue) => vValue != null && '$vValue'.isNotEmpty).join(' · ');

    final rCard = Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => OfferDetailScreen(
              offer: offer,
              onOpen: () => open(context),
              onNote: (pText) => state.addOfferNote(offer, pText),
              onApply: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CvApplyScreen(state: state, offer: offer),
                ),
              ),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${offer['title'] ?? ''}', style: vTheme.textTheme.titleMedium),
              if (vDetails.isNotEmpty) Text(vDetails, style: vTheme.textTheme.bodySmall),
              const SizedBox(height: 8),
              // Les pastilles passent à la ligne sur un écran étroit
              Wrap(
                spacing: 6,
                children: [
                  if (vScore != null)
                    Chip(
                      label: Text(context.texts.offersCorrespondance('$vScore')),
                      visualDensity: VisualDensity.compact,
                    ),
                  if (vReachText != null)
                    Chip(
                      key: Key('offer-reach-${offer['source_id']}'),
                      label: Text(vReachText),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
              Row(
                children: [
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => open(context),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: Text(context.texts.offersOuvrir),
                  ),
                  if (vLocked)
                    vStatusLabel
                  else
                    PopupMenuButton<String>(
                      tooltip: context.texts.offersChangerStatut,
                      onSelected: (pStatus) => state.setOfferStatus(offer, pStatus),
                      itemBuilder: (_) => [
                        for (final vEntry in offerStatuses.entries)
                          CheckedPopupMenuItem(
                            value: vEntry.key,
                            checked: vEntry.key == vStatus,
                            child: Text(vEntry.value),
                          ),
                      ],
                      child: vStatusLabel,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    return rCard;
  }
}
