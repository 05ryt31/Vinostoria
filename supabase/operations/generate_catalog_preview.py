#!/usr/bin/env python3
"""Export the catalog from the local Supabase database for an iOS Debug build."""

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from uuid import UUID


SQL = Path(__file__).with_name("catalog_preview.sql")
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


def read_catalog(port):
    # Ignore ambient libpq routing such as PGHOSTADDR and PGSERVICE.
    env = {key: value for key, value in os.environ.items() if not key.startswith("PG")}
    if "PGPASSWORD" in os.environ:
        env["PGPASSWORD"] = os.environ["PGPASSWORD"]
    env["PGCLIENTENCODING"] = "UTF8"
    env["PGOPTIONS"] = "-c default_transaction_read_only=on"
    result = subprocess.run(
        ["psql", "-XAt", "--host=127.0.0.1", f"--port={port}", "--username=postgres",
         "--dbname=postgres", "--set=ON_ERROR_STOP=1", "--file", str(SQL)],
        env=env, check=True, capture_output=True, encoding="utf-8",
    )
    return json.loads(result.stdout)


def write_seed(entries, output, image_dir):
    if not entries:
        raise ValueError("Local catalog is empty. Run install-mvp-catalog first.")
    ids = [str(UUID(entry["id"])) for entry in entries]
    if len(set(ids)) != len(ids):
        raise ValueError("Local catalog returned duplicate cuvée IDs.")
    if output.exists():
        raise FileExistsError(f"Output already exists: {output}")

    with tempfile.TemporaryDirectory(dir=output.parent) as work_dir:
        seed = Path(work_dir) / output.name
        images = seed / "images"
        images.mkdir(parents=True)
        for entry, cuvee_id in zip(entries, ids):
            entry["id"] = cuvee_id
            filename = f"{cuvee_id}.png"
            source = image_dir / filename if image_dir is not None else None
            entry["hasImage"] = source is not None and source.is_file()
            if entry["hasImage"]:
                with source.open("rb") as image:
                    if image.read(len(PNG_SIGNATURE)) != PNG_SIGNATURE:
                        raise ValueError(f"Invalid PNG signature: {source}")
                shutil.copyfile(source, images / filename)
        (seed / "catalog.json").write_text(json.dumps(entries, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        seed.rename(output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="new seed directory in an existing parent directory")
    parser.add_argument("--db-port", type=int, default=55322, help="local Supabase PostgreSQL port (default: 55322)")
    parser.add_argument("--image-dir", type=Path, help="optional local directory of verified <cuvee UUID>.png files")
    args = parser.parse_args()
    if args.image_dir is not None and not args.image_dir.is_dir():
        parser.error(f"Image directory does not exist: {args.image_dir}")
    if not 1 <= args.db_port <= 65535:
        parser.error("--db-port must be between 1 and 65535")

    try:
        entries = read_catalog(args.db_port)
        write_seed(entries, args.output, args.image_dir)
    except subprocess.CalledProcessError as error:
        parser.exit(1, error.stderr)
    except (ValueError, OSError) as error:
        parser.exit(1, f"{error}\n")
    print(f"Wrote {len(entries)} cuvées and {sum(entry['hasImage'] for entry in entries)} images to {args.output}")


if __name__ == "__main__":
    main()
