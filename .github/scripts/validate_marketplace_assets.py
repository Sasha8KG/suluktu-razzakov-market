#!/usr/bin/env python3
"""Validate category keys, translations, SQL constraint and Android launcher icons."""
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]


def fail(message: str) -> None:
    print(f"MARKETPLACE VALIDATION FAILED: {message}", file=sys.stderr)
    raise SystemExit(1)


app_path = ROOT / "lib/app.dart"
localizations_path = ROOT / "lib/core/config/app_localizations.dart"
migration_path = ROOT / "supabase/migrations/202612280001_allow_service_subcategories.sql"

# Supabase CLI requires every migration version prefix to be unique.
migration_dir = ROOT / "supabase/migrations"
migration_versions = {}
for migration in sorted(migration_dir.glob("*.sql")):
    version = migration.name.split("_", 1)[0]
    if version in migration_versions:
        fail(
            f"Duplicate Supabase migration version {version}: "
            f"{migration_versions[version].name} and {migration.name}"
        )
    migration_versions[version] = migration

for path in (app_path, localizations_path, migration_path):
    if not path.is_file():
        fail(f"Required source file is missing: {path.relative_to(ROOT)}")

app = app_path.read_text(encoding="utf-8")
localizations = localizations_path.read_text(encoding="utf-8")
sql = migration_path.read_text(encoding="utf-8")

category_match = re.search(
    r"static const List<String> _categoryKeys = \[(.*?)\];",
    app,
    re.S,
)
if category_match is None:
    fail("Could not find _categoryKeys in lib/app.dart")
app_categories = set(re.findall(r"'([^']+)'", category_match.group(1)))
if not app_categories:
    fail("_categoryKeys is empty or could not be parsed")

sql_match = re.search(
    r"check\s*\(category\s+in\s*\((.*?)\)\s*\)",
    sql,
    re.I | re.S,
)
if sql_match is None:
    fail("Could not find category CHECK constraint in the category migration")
sql_categories = set(re.findall(r"'([^']+)'", sql_match.group(1)))
if app_categories != sql_categories:
    fail(
        "Flutter/SQL category mismatch. "
        f"Missing in SQL: {sorted(app_categories - sql_categories)}; "
        f"unused in app: {sorted(sql_categories - app_categories)}"
    )

language_blocks = {}
for match in re.finditer(
    r"^\s{4}'(ky|ru|uz|tg)'\s*:\s*\{(.*?)^\s{4}\},",
    localizations,
    re.M | re.S,
):
    language_blocks[match.group(1)] = set(
        re.findall(r"'([^']+)'\s*:", match.group(2))
    )

for language in ("ky", "ru", "uz", "tg"):
    keys = language_blocks.get(language)
    if keys is None:
        fail(f"Missing {language} localization block")
    missing = sorted(app_categories - keys)
    if missing:
        fail(f"Missing {language} category translations: {missing}")

expected_sizes = {
    "mdpi": 48,
    "hdpi": 72,
    "xhdpi": 96,
    "xxhdpi": 144,
    "xxxhdpi": 192,
}
for density, expected in expected_sizes.items():
    icon = ROOT / f"assets/android-icons/mipmap-{density}/ic_launcher.webp"
    if not icon.is_file() or icon.stat().st_size == 0:
        fail(f"Missing or empty launcher icon: {icon.relative_to(ROOT)}")
    result = subprocess.run(
        ["file", str(icon)],
        check=True,
        capture_output=True,
        text=True,
    )
    # file(1) can report alpha dimensions as 47+1x47+1; sum both parts.
    dimensions = re.search(
        r"(\d+)(?:\+(\d+))?x(\d+)(?:\+(\d+))?",
        result.stdout,
    )
    if dimensions is None:
        fail(
            f"Could not read launcher icon dimensions for {density}: "
            f"{result.stdout.strip()}"
        )
    width = int(dimensions.group(1)) + int(dimensions.group(2) or 0)
    height = int(dimensions.group(3)) + int(dimensions.group(4) or 0)
    if (width, height) != (expected, expected):
        fail(
            f"Expected {expected}x{expected} launcher icon for {density}, "
            f"got {width}x{height}: {result.stdout.strip()}"
        )

print(
    f"Marketplace validation passed: {len(app_categories)} categories match SQL, "
    "all 4 languages contain every category key, and all 5 launcher icon sizes are valid."
)
