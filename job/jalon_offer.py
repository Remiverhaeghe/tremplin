"""Fichier d'offre pour Jalon : le format `jalon-offre` que l'appli lit dans « Et si j'allais ailleurs… »

Jalon reprend le nom, le brut annuel, le 13e mois et les compétences de l'offre. Toute valeur
absente ou hors des plages qu'elle accepte est laissée de côté : le fichier ne ment jamais.
"""

import json
import re
import unicodedata

import pandas as pd

from job.preparation import get_offer_skills
from job.salary import MONTHLY_FACTORS

FORMAT_NAME = "jalon-offre"

# Plages acceptées par Jalon (docs/echange-offre.md de son dépôt)
MIN_ANNUAL_GROSS = 10_000
MAX_ANNUAL_GROSS = 500_000
MAX_NAME_LENGTH = 80
MAX_SKILLS = 20
MAX_SKILL_LENGTH = 30


def is_missing(pValue):
    """Indique qu'une valeur d'offre est vide ou n'est pas un nombre (NaN compris)."""

    rMissing = bool(pd.isna(pValue))

    return rMissing


def get_annual_gross(pOffer):
    """Retourne le brut annuel annoncé en euros, arrondi, ou None s'il est absent ou invraisemblable."""

    vAmounts = [
        float(pOffer[vKey])
        for vKey in ("salary_min", "salary_max")
        if not is_missing(pOffer.get(vKey))
    ]
    vCurrency = pOffer.get("salary_currency")
    vPeriod = pOffer.get("salary_period")
    rAnnual = None

    if vAmounts and vPeriod in MONTHLY_FACTORS and vCurrency in (None, "", "EUR"):
        vAnnual = sum(vAmounts) / len(vAmounts) * MONTHLY_FACTORS[vPeriod] * 12

        if MIN_ANNUAL_GROSS <= vAnnual <= MAX_ANNUAL_GROSS:
            rAnnual = round(vAnnual)

    return rAnnual


def get_offer_name(pOffer):
    """Retourne le nom de l'offre dans Jalon : l'entreprise, sinon l'intitulé."""

    vName = str(pOffer.get("company") or pOffer.get("title") or "").strip()

    return vName[:MAX_NAME_LENGTH]


def get_jalon_skills(pOffer):
    """Retourne les compétences de l'offre que Jalon accepte, sans doublon."""

    vSkills = [
        re.sub(r"\s+", " ", str(vSkill)).strip() for vSkill in get_offer_skills(pOffer)
    ]
    vKept = [vSkill for vSkill in vSkills if 0 < len(vSkill) <= MAX_SKILL_LENGTH]

    rSkills = list(dict.fromkeys(vKept))[:MAX_SKILLS]

    return rSkills


def build_jalon_offer(pOffer):
    """Construit le contenu du fichier d'offre pour Jalon, ou None quand l'offre n'a rien d'utile."""

    vContent = {"format": FORMAT_NAME, "version": 1}
    vName = get_offer_name(pOffer)
    vAnnual = get_annual_gross(pOffer)
    vSkills = get_jalon_skills(pOffer)

    if vName:
        vContent["name"] = vName

    if vAnnual is not None:
        vContent["annualGross"] = vAnnual

        if pOffer.get("has_13th_month") in (1, True):
            vContent["months"] = 13

    if vSkills:
        vContent["skills"] = vSkills

    rContent = vContent if len(vContent) > 2 else None

    return rContent


def get_jalon_file_name(pOffer):
    """Retourne le nom du fichier : `offre-` suivi du nom de l'entreprise sans accents ni symboles."""

    vName = unicodedata.normalize("NFKD", get_offer_name(pOffer).lower())
    vSlug = re.sub(r"[^a-z0-9]+", "-", vName.encode("ascii", "ignore").decode()).strip(
        "-"
    )

    rFileName = f"offre-{vSlug or 'tremplin'}.json"

    return rFileName


def write_jalon_offer(pContent):
    """Sérialise le contenu en JSON UTF-8, lisible, prêt à être déposé dans `a-envoyer`."""

    rBytes = (json.dumps(pContent, ensure_ascii=False, indent=2) + "\n").encode("utf-8")

    return rBytes
