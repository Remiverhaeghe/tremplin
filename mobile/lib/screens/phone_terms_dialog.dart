// Mots cherchés par le téléphone sur Remotive : séparés par des virgules, trois au plus
// sont utilisés à chaque recherche.

import 'package:flutter/material.dart';

import '../l10n/texts.dart';
import '../logic/phone_offers.dart';
import '../revision_state.dart';
import '../services/phone_offer_source.dart';

/// Mots saisis, nettoyés : sans vide ni doublon, dans la limite des mots utilisés.
List<String> parseTerms(String pText) {
  final vSeen = <String>{};

  return [
    for (final vPart in pText.split(RegExp(r'[,;\n]')))
      if (vPart.trim().isNotEmpty && vSeen.add(vPart.trim().toLowerCase())) vPart.trim(),
  ].take(HttpPhoneOfferSource.maxTerms).toList();
}

/// Les mots sont rangés dans les préférences ; une saisie vide revient aux mots par défaut.
Future<void> showPhoneTermsDialog(BuildContext pContext, RevisionState pState) =>
    showDialog<void>(
      context: pContext,
      builder: (_) => _PhoneTermsDialog(state: pState),
    );

class _PhoneTermsDialog extends StatefulWidget {
  const _PhoneTermsDialog({required this.state});

  final RevisionState state;

  @override
  State<_PhoneTermsDialog> createState() => _PhoneTermsDialogState();
}

class _PhoneTermsDialogState extends State<_PhoneTermsDialog> {
  late final TextEditingController controller = TextEditingController(
    text: widget.state.phoneTerms.join(', '),
  );

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final vTerms = parseTerms(controller.text);
    await widget.state.savePreference(
      phoneTermsPreference,
      vTerms.isEmpty ? defaultPhoneTerms : vTerms,
    );
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final vTexts = context.texts;

    return AlertDialog(
      title: Text(vTexts.phoneTermsTitre),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(vTexts.phoneTermsAide),
          const SizedBox(height: 12),
          TextField(
            key: const Key('phone-terms-field'),
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(hintText: defaultPhoneTerms.join(', ')),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(vTexts.commonAnnuler)),
        FilledButton(
          key: const Key('phone-terms-save'),
          onPressed: save,
          child: Text(vTexts.offerDetailGarder),
        ),
      ],
    );
  }
}
