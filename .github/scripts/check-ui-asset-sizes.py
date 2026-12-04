import argparse
from pathlib import Path
import re
import subprocess
import sys


CATALOG = Path("Vinostoria/Assets.xcassets")
POLICY = Path("docs/ui-assets.md")
LIMIT_ROW = re.compile(r"^\| [^|]+ \(`(photo|artwork|badge|total)`\) \| ([1-9][0-9]*) (KB|MB) \|$", re.M)


def read_limits():
    limits = {}
    for name, value, unit in LIMIT_ROW.findall(POLICY.read_text(encoding="utf-8")):
        if name in limits:
            raise ValueError(f"{POLICY}: duplicate limit for {name}")
        limits[name] = int(value) * {"KB": 1000, "MB": 1000000}[unit]
    if limits.keys() != {"photo", "artwork", "badge", "total"}:
        raise ValueError(f"{POLICY}: expected all four image size limits")
    return limits


def imageset(path):
    if path.name == "Contents.json":
        return None
    return next((parent for parent in path.parents if parent.suffix == ".imageset"), None)


def category(path):
    if imageset(path).stem.startswith("AchievementBadge"):
        return "badge"
    if path.suffix.lower() in {".jpg", ".jpeg", ".heic"}:
        return "photo"
    return "artwork"


def git_paths(*args):
    output = subprocess.check_output(["git", *args], text=True)
    return [entry for entry in output.split("\0") if entry]


def base_snapshot(ref):
    if not ref or not ref.strip("0"):
        return {}, set()
    commit = subprocess.check_output(
        ["git", "rev-parse", "--verify", "--end-of-options", f"{ref}^{{commit}}"], text=True
    ).strip()
    sizes = {}
    for entry in git_paths("ls-tree", "-r", "-l", "-z", commit, "--", str(CATALOG)):
        metadata, name = entry.split("\t", 1)
        _, kind, _, size = metadata.split()
        path = Path(name)
        if kind == "blob" and imageset(path):
            sizes[path] = int(size)
    changed = {Path(name) for name in git_paths("diff", "--name-only", "-z", commit, "--", str(CATALOG))}
    return sizes, changed


def check(base):
    limits = read_limits()
    base_sizes, changed = base_snapshot(base)
    if not CATALOG.is_dir():
        raise ValueError(f"{CATALOG}: asset catalog not found")
    sizes = {path: path.stat().st_size for path in CATALOG.rglob("*") if path.is_file() and imageset(path)}
    errors = []
    legacy_count = 0
    for path, size in sorted(sizes.items()):
        limit = limits[category(path)]
        if size <= limit:
            continue
        previous = base_sizes.get(path, 0)
        if size < previous or (size == previous and path not in changed):
            legacy_count += 1
            continue
        errors.append(f"{path}: {size:,} B exceeds the {limit:,} B file limit")

    total = sum(sizes.values())
    base_total = sum(base_sizes.values())
    if total > limits["total"] and total > base_total:
        errors.append(
            f"{CATALOG}: {total:,} B exceeds the {limits['total']:,} B total limit "
            f"and the {base_total:,} B comparison baseline"
        )
    for error in errors:
        print(error, file=sys.stderr)
    if legacy_count or limits["total"] < total <= base_total:
        print(f"Existing overages: {legacy_count} files. Follow-up: {POLICY}.")
    print(f"Checked {len(sizes)} files, totaling {total:,} B.")
    return bool(errors)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Check bundled UI image sizes.")
    parser.add_argument("--base", help="Compare legacy overages with this Git commit")
    try:
        sys.exit(check(parser.parse_args().base))
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
