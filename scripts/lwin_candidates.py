"""Find LWIN-7 review candidates in a Liv-ex workbook without modifying the catalog."""

import argparse
from collections import defaultdict
from contextlib import closing
import json
from pathlib import Path
import re
import unicodedata

from openpyxl import load_workbook


LWIN_SHEET = "LWINdatabase"
LWIN_COLUMNS = frozenset({
    "LWIN", "STATUS", "TYPE", "DISPLAY_NAME", "PRODUCER_TITLE", "PRODUCER_NAME",
    "WINE", "COUNTRY", "REGION", "SUB_REGION", "COLOUR", "SUB_TYPE", "CLASSIFICATION",
})
CATALOG_DIR = Path(__file__).resolve().parents[1] / "supabase/functions/install-mvp-catalog"


def text_or_none(value):
    if value in (None, "", "NA"):
        return None
    return str(value)


def normalize(value):
    if not value:
        return ""
    decomposed = unicodedata.normalize("NFKD", value.casefold())
    folded = re.sub(r"([a-z])[\u0300-\u036f]+", r"\1", decomposed)
    return " ".join(re.findall(r"[^\W_]+", unicodedata.normalize("NFC", folded)))


def normalize_country(value):
    country = normalize(value)
    if country in {"us", "usa", "united states of america"}:
        return "united states"
    return country


def parse_id(value, row_number):
    if type(value) is float and value.is_integer():
        value = int(value)
    identifier = str(value)
    if re.fullmatch(r"[0-9]{7}", identifier) is None:
        raise ValueError(f"invalid LWIN-7 at workbook row {row_number}")
    return identifier


def catalog_keys(entry):
    country = entry["country"]
    kind = "Sparkling" if entry.get("isSparkling", False) else "Still"
    style = entry["style"]
    name = entry["name"]
    yield country, normalize(entry["producer"]), normalize(name), style, kind

    brand = re.fullmatch(r"\[([^\]]+)\]\s+(.+)", name)
    if brand:
        yield country, normalize(brand[1]), normalize(brand[2]), style, kind


def lwin_keys(row, country):
    producer = normalize(row["PRODUCER_NAME"])
    title = normalize(row["PRODUCER_TITLE"])
    name = normalize(row["WINE"])
    if not producer or not name:
        return
    producers = {producer}
    if title:
        producers.add(f"{title} {producer}")
    names = {name}
    for place in {normalize(row["REGION"]), normalize(row["SUB_REGION"])} - {""}:
        if f" {place} " not in f" {name} ":
            names.update((f"{place} {name}", f"{name} {place}"))
    style = normalize(row["COLOUR"])
    for owner in producers:
        for label in names:
            yield country, owner, label, style, row["SUB_TYPE"]


def find_candidates(workbook_path, catalog, country_codes):
    codes = {normalize_country(name): code for name, code in country_codes.items()}
    index = defaultdict(list)
    for position, entry in enumerate(catalog):
        for key in set(catalog_keys(entry)):
            index[key].append(position)

    candidates_by_entry = defaultdict(dict)
    seen_ids = set()
    with closing(load_workbook(workbook_path, read_only=True, data_only=True, keep_links=False)) as book:
        if LWIN_SHEET not in book.sheetnames:
            raise ValueError(f"missing worksheet {LWIN_SHEET}")

        rows = iter(book[LWIN_SHEET].values)
        headers = next(rows, ())
        missing = LWIN_COLUMNS - set(headers)
        if missing:
            raise ValueError(f"missing workbook columns: {', '.join(sorted(missing))}")
        if any(headers.count(column) != 1 for column in LWIN_COLUMNS):
            raise ValueError("duplicate LWIN workbook column")
        columns = {name: headers.index(name) for name in LWIN_COLUMNS}

        for row_number, values in enumerate(rows, start=2):
            if values[columns["STATUS"]] != "Live" or values[columns["TYPE"]] != "Wine":
                continue
            identifier = parse_id(values[columns["LWIN"]], row_number)
            if identifier in seen_ids:
                raise ValueError(f"duplicate LWIN-7 {identifier} at workbook row {row_number}")
            seen_ids.add(identifier)

            row = {name: text_or_none(values[position]) for name, position in columns.items()}
            country = codes.get(normalize_country(row["COUNTRY"]))
            if not country:
                continue
            for key in lwin_keys(row, country):
                for position in index.get(key, ()):
                    candidates_by_entry[position][identifier] = {
                        "lwin7": identifier,
                        "displayName": row["DISPLAY_NAME"],
                        "region": row["REGION"],
                        "subregion": row["SUB_REGION"],
                        "classification": row["CLASSIFICATION"],
                    }

    return [
        {
            "producerSlug": entry["producerSlug"],
            "slug": entry["slug"],
            "name": entry.get("nameJa", entry["name"]),
            "candidates": sorted(candidates_by_entry[position].values(), key=lambda match: match["lwin7"]),
        }
        for position, entry in enumerate(catalog)
    ]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbook", type=Path, help="downloaded LWINdatabase.xlsx")
    parser.add_argument("--catalog-dir", type=Path, default=CATALOG_DIR)
    args = parser.parse_args()
    base = json.loads((args.catalog_dir / "catalog.json").read_text(encoding="utf-8"))
    expansion = json.loads((args.catalog_dir / "catalog-expansion.json").read_text(encoding="utf-8"))
    codes = {item["name"]: item["code"] for item in expansion["referenceData"]["countries"]}
    catalog = {
        (entry["producerSlug"], entry["slug"]): entry
        for entry in base + expansion["entries"]
    }
    results = find_candidates(args.workbook, list(catalog.values()), codes)
    print(json.dumps(results, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
