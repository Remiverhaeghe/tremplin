# Envoyer une offre à Jalon

Sur la fiche d'une offre (page Préparation), le bouton **Envoyer à Jalon** télécharge un petit
fichier JSON que Jalon sait lire : `offre-<entreprise>.json`. À déposer dans le dossier
`a-envoyer` du pont PC de Jalon ; dans « Et si j'allais ailleurs… », son bouton **Tremplin** le
reprend, remplit le formulaire (avec « Annuler ») et compare l'offre au poste actuel.

## Contenu

```json
{
  "format": "jalon-offre",
  "version": 1,
  "name": "Société Exemple",
  "annualGross": 43000,
  "months": 13,
  "skills": ["Python", "Docker"]
}
```

- `name` : l'entreprise, sinon l'intitulé (80 caractères au plus).
- `annualGross` : le milieu de la fourchette annoncée, en euros par an. Un taux mensuel est
  multiplié par 12, un taux horaire par 151,67 heures puis par 12. Hors de 10 000 à 500 000 €,
  dans une autre devise ou sans période connue, le champ est omis.
- `months` : 13 seulement quand l'offre annonce un 13e mois.
- `skills` : les compétences de l'offre (source et texte), 20 au plus, 30 caractères chacune.

Une offre sans nom, sans salaire exploitable et sans compétence n'est pas exportée. Les autres
réglages de Jalon (taux d'activité, congés, avantages) ne figurent pas dans une annonce et restent
à saisir. Le format est décrit côté Jalon dans `docs/echange-offre.md`.

Code : `job/jalon_offer.py`, route `/offer/jalon`.
