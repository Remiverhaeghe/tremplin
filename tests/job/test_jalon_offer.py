"""Tests du fichier d'offre pour Jalon"""

import json

from job.jalon_offer import (
    build_jalon_offer,
    get_annual_gross,
    get_jalon_file_name,
    get_jalon_skills,
    write_jalon_offer,
)


def build_offer(**pValues):
    """Construit une offre fictive avec un salaire annuel et des compétences."""

    rOffer = {
        "company": "Société Exemple",
        "title": "Développeur Python",
        "salary_min": 40000,
        "salary_max": 46000,
        "salary_currency": "EUR",
        "salary_period": "year",
        "skills": ["Python", "Docker"],
        "detected_skills": [],
    }

    rOffer.update(pValues)

    return rOffer


def test_offer_becomes_jalon_file():
    """Vérifie le nom, le brut moyen, le 13e mois et les compétences."""

    vContent = build_jalon_offer(build_offer(has_13th_month=1))

    assert vContent == {
        "format": "jalon-offre",
        "version": 1,
        "name": "Société Exemple",
        "annualGross": 43000,
        "months": 13,
        "skills": ["Python", "Docker"],
    }


def test_monthly_and_hourly_salaries_are_made_annual():
    """Vérifie la conversion d'un mensuel et d'un horaire en brut annuel."""

    assert (
        get_annual_gross(
            build_offer(salary_min=3000, salary_max=None, salary_period="month")
        )
        == 36000
    )
    assert (
        get_annual_gross(
            build_offer(salary_min=20, salary_max=20, salary_period="hour")
        )
        == 36401
    )


def test_unusable_salary_is_left_out():
    """Vérifie qu'un salaire hors plage, en devise étrangère ou sans période est ignoré."""

    assert get_annual_gross(build_offer(salary_min=900, salary_max=900)) is None
    assert get_annual_gross(build_offer(salary_currency="USD")) is None
    assert get_annual_gross(build_offer(salary_period=None)) is None
    assert (
        get_annual_gross(build_offer(salary_min=float("nan"), salary_max=None)) is None
    )


def test_skills_are_cleaned_and_bounded():
    """Vérifie les doublons, les noms trop longs et la limite de vingt compétences."""

    vSkills = ["Python", " Python ", "x" * 31, ""] + [
        f"Outil {vAt}" for vAt in range(30)
    ]

    vKept = get_jalon_skills(build_offer(skills=vSkills))

    assert vKept[0] == "Python"
    assert len(vKept) == 20
    assert "x" * 31 not in vKept


def test_offer_without_anything_useful_gives_nothing():
    """Vérifie qu'une offre sans nom, salaire ni compétence n'est pas exportée."""

    vOffer = build_offer(
        company=None, title=None, salary_min=None, salary_max=None, skills=[]
    )

    assert build_jalon_offer(vOffer) is None


def test_file_name_and_content_are_plain():
    """Vérifie le nom du fichier sans accent et le JSON en UTF-8."""

    assert get_jalon_file_name(build_offer()) == "offre-societe-exemple.json"
    assert (
        get_jalon_file_name(build_offer(company=None, title=None))
        == "offre-tremplin.json"
    )

    vBytes = write_jalon_offer({"format": "jalon-offre", "name": "Société"})

    assert json.loads(vBytes.decode("utf-8"))["name"] == "Société"
