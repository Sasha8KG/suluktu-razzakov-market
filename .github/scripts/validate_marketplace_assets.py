#!/usr/bin/env python3
"""Validate that Flutter categories, translations, SQL constraints and launcher assets agree."""
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
APP = (ROOT / "lib/app.dart").read_text(encoding="utf-8")
LOCALIZATIONS = (ROOT / "lib/core/config/app_localizations.dart").read_text(encoding="utf-8")
MIGRATION = ROOT / "supabase/migrations/202612280001_allow_service_subcategories.sql"
SQL = MIGRATION.read_text(encoding="utf-8")

def fail(message: str) -> None:
    print(f"MARKETPLACE VALIDATION FAILED: {message}", file=sys.stderr)
    raise SystemExit(1)

    match = re.search(r"(\d+)(?:\+(\d+))?x(\d+)(?:\+(\d+))?", result.stdout)
    r"static const List<String> _categoryKeys = \[(.*?)\];", APP, re.S
)
if not category_match:
    fail("Could not find _categoryKeys in lib/app.dart")
app_categories = set(re.findall(r"'([^']+)'", category_match.group(1)))

sql_match = re.search(r"check\s*\(category\s+in\s*\((.*?)\)\s*\)", SQL, re.I | re.S)
if not sql_match:
    fail("Could not find the category CHECK constraint in the latest category migration")
sql_categories = set(re.findall(r"'([^']+)'", sql_match.group(1)))
if app_categories != sql_categories:
    fail(
        "Flutter/SQL category mismatch. "
        f"Missing in SQL: {sorted(app_categories - sql_categories)}; "
        f"unused in app: {sorted(sql_categories - app_categories)}"
    )

language_blocks = {}
for match in re.finditer(r"'(ky|ru|uz|tg)'\s*:\s*\{(.*?)(?=\n\s{4}\},)", LOCALIZATIONS, re.S):
    language_blocks[match.group(1)] = set(re.findall(r"'([^']+)'\s*:", match.group(2)))
for language in ("ky", "ru", "uz", "tg"):
    keys = language_blocks.get(language)
    if keys is None:
        fail(f"Missing {language} localization block")
    missing = sorted(app_categories - keys)
    if missing:
        fail(f"Missing {language} category translations: {missing}")

expected = {
    "mdpi": 48,
    "hdpi": 72,
    "xhdpi": 96,
    "xxhdpi": 144,
    "xxxhdpi": 192,
}
for density, pixels in expected.items():
    icon = ROOT / f"assets/android-icons/mipmap-{density}/ic_launcher.webp"
    if not icon.is_file() or icon.stat().st_size == 0:
        fail(f"Missing or empty launcher icon: {icon.relative_to(ROOT)}")
    result = subprocess.run(["file", str(icon)], check=True, capture_output=True, text=True)
    # file(1) may report WebP alpha dimensions as "47+1x47+1" instead of "48x48".
    match = re.search(r"(\\d+)(?:\\+(\\d+))?x(\\d+)(?:\\+(\\d+))?", result.stdout)
    if not match:
        fail(f"Could not read launcher icon dimensions for {density}: {result.stdout.strip()}")
    width = int(match.group(1)) + int(match.group(2) or 0)
    height = int(match.group(3)) + int(match.group(4) or 0)
    if (width, height) != (pixels, pixels):
        fail(f"Expected {pixels}x{pixels} launcher icon for {density}, got {width}x{height}: {result.stdout.strip()}")

print(
    f"Marketplace validation passed: {len(app_categories)} categories match SQL, "
    "all 4 languages are translated, and all 5 launcher icon sizes are valid."
)
