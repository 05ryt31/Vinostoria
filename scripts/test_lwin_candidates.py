from contextlib import redirect_stdout
from io import StringIO
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

from openpyxl import Workbook

from lwin_candidates import find_candidates, main

HEADERS = (
    "LWIN", "STATUS", "TYPE", "DISPLAY_NAME", "PRODUCER_TITLE",
    "PRODUCER_NAME", "WINE", "COUNTRY", "REGION", "SUB_REGION",
    "COLOUR", "SUB_TYPE", "CLASSIFICATION",
)


def entry(slug, producer, name, *, style="white", sparkling=False, country="FR"):
    return {
        "producerSlug": "example-estate",
        "slug": slug,
        "country": country,
        "producer": producer,
        "name": name,
        "style": style,
        "isSparkling": sparkling,
    }


def row(lwin, producer, wine, *, title="NA", place="NA", subplace="NA",
        status="Live", wine_type="Wine", colour="White", subtype="Still",
        classification="NA", country="France"):
    return (
        lwin, status, wine_type, f"{producer}, {wine}", title, producer, wine,
        country, place, subplace, colour, subtype, classification,
    )


def write_workbook(path, rows, headers=HEADERS, sheet_name="LWINdatabase"):
    workbook = Workbook()
    sheet = workbook.active
    sheet.title = sheet_name
    sheet.append(headers)
    for values in rows:
        sheet.append(values)
    workbook.save(path)
    workbook.close()


class LwinCandidatesTest(unittest.TestCase):
    def compare(self, catalog, rows, *, headers=HEADERS, country_codes=None):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "fixture.xlsx"
            write_workbook(path, rows, headers)
            return find_candidates(path, catalog, country_codes or {"France": "FR"})

    def test_live_candidates_can_include_the_producer_title_or_a_place(self):
        catalog = [
            entry("white", "Château Exemple", "Bourgogne Chardonnay"),
            entry("rose", "Exemple", "Rosé Brut", style="rose", sparkling=True),
        ]
        results = self.compare(catalog, [
            row(1234567, "Exemple", "Chardonnay", title="Chateau", subplace="Bourgogne"),
            row(1234568, "Exemple", "Rose Brut", colour="Rose"),
            row(1234569, "Exemple", "Rose Brut", colour="Rose", subtype="Sparkling"),
            row(1234570, "Exemple", "Rose Brut", colour="Rose", subtype="Sparkling", status="Combined"),
            row(1234571, "Exemple", "Rose Brut", colour="Rose", subtype="Sparkling", wine_type="Spirit"),
        ])
        self.assertEqual([r["candidates"][0]["lwin7"] for r in results], ["1234567", "1234569"])
        self.assertEqual([len(r["candidates"]) for r in results], [1, 1])

    def test_us_country_names_and_iso_codes_do_not_match_other_countries(self):
        catalog = [
            entry("us-wine", "Example Estate", "Riesling", country="US"),
            entry("french-wine", "Example Estate", "Riesling", country="FR"),
        ]
        results = self.compare(catalog, [
            row(1234567, "Example Estate", "Riesling", country="USA"),
            row(1234568, "Example Estate", "Riesling", country="France"),
            row(1234569, "Example Estate", "Riesling", country="United States Minor Outlying Islands"),
            row(1234570, "Example Estate", "Riesling", country="United States"),
            row(1234571, "Example Estate", "Riesling", country="United States of America"),
            row(1234572, "Example Estate", "Riesling", country="US"),
        ], country_codes={"United States": "US", "France": "FR"})
        self.assertEqual(
            [[candidate["lwin7"] for candidate in result["candidates"]] for result in results],
            [["1234567", "1234570", "1234571", "1234572"], ["1234568"]],
        )

    def test_ambiguity_is_visible_and_other_editions_are_not_folded_together(self):
        catalog = [
            entry("regular", "Example Estate", "Riesling"),
            entry("branded", "Brand Owner", "[Label Brand] Riesling"),
            entry("missing", "Example Estate", "Estate Riesling"),
        ]
        results = self.compare(catalog, [
            row(1234567, "Example Estate", "Riesling", subplace="First Site", classification="Grand Cru"),
            row(1234568, "Example Estate", "Riesling", subplace="Second Site"),
            row(1234569, "Example Estate", "Riesling Reserve"),
            row(1234570, "Label Brand", "Riesling"),
        ])
        self.assertEqual([len(r["candidates"]) for r in results], [2, 1, 0])
        self.assertEqual(results[0]["candidates"][0]["classification"], "Grand Cru")
        self.assertEqual(results[1]["candidates"][0]["lwin7"], "1234570")

    def test_cli_reports_each_cuvee_once(self):
        with tempfile.TemporaryDirectory() as directory:
            fixture = Path(directory)
            workbook = fixture / "fixture.xlsx"
            write_workbook(workbook, [row(1234567, "Example", "Chardonnay")])
            wine = entry("chardonnay", "Example", "Chardonnay")
            (fixture / "catalog.json").write_text(
                json.dumps([dict(wine, vintage=2024), dict(wine, vintage=2025)]), encoding="utf-8"
            )
            (fixture / "catalog-expansion.json").write_text(
                json.dumps({"referenceData": {"countries": [{"name": "France", "code": "FR"}]}, "entries": []}),
                encoding="utf-8",
            )
            output = StringIO()
            with patch.object(sys, "argv", ["lwin_candidates", str(workbook), "--catalog-dir", directory]), redirect_stdout(output):
                main()
            result = json.loads(output.getvalue())
            self.assertEqual(len(result), 1)
            self.assertEqual(result[0]["candidates"][0]["lwin7"], "1234567")

    def test_duplicate_column_and_missing_sheet_are_reported(self):
        with self.assertRaisesRegex(ValueError, "duplicate LWIN workbook column"):
            self.compare([], [], headers=HEADERS + ("LWIN",))
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "fixture.xlsx"
            write_workbook(path, [], sheet_name="unexpected")
            with self.assertRaisesRegex(ValueError, "missing worksheet LWINdatabase"):
                find_candidates(path, [], {"France": "FR"})

    def test_missing_schema_is_reported(self):
        with self.assertRaisesRegex(ValueError, "SUB_TYPE"):
            self.compare([], [], headers=tuple(h for h in HEADERS if h != "SUB_TYPE"))

    def test_malformed_live_id_is_reported(self):
        with self.assertRaisesRegex(ValueError, "row 2"):
            self.compare([], [row(12345672026, "Exemple", "Chardonnay")])

    def test_duplicate_external_id_is_reported(self):
        with self.assertRaisesRegex(ValueError, "duplicate LWIN-7 1234567"):
            self.compare([], [
                row(1234567, "Exemple", "Chardonnay"),
                row(1234567, "Exemple", "Riesling"),
            ])


if __name__ == "__main__":
    unittest.main()
