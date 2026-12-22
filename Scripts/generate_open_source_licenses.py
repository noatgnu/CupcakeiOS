import argparse
import json
import re
import sys
from pathlib import Path

LICENSE_FILE_NAMES = ["LICENSE", "LICENSE.txt", "LICENSE.md", "LICENCE", "COPYING", "License.txt"]


def detect_license(text):
    if "Permission to use, copy, modify, distribute and sell these word" in text:
        return "SCOWL", "SCOWL License", "http://wordlist.aspell.net/scowl-readme/"
    if "SIL OPEN FONT LICENSE" in text:
        return "OFL-1.1", "SIL Open Font License 1.1", "https://openfontlicense.org"
    if "Apache License" in text and "Version 2.0" in text:
        return "Apache-2.0", "Apache License 2.0", "https://www.apache.org/licenses/LICENSE-2.0"
    if "Permission is hereby granted, free of charge" in text:
        return "MIT", "MIT License", "https://opensource.org/license/mit"
    if "Redistribution and use in source and binary forms" in text:
        if "Neither the name" in text:
            return "BSD-3-Clause", "BSD 3-Clause License", "https://opensource.org/license/bsd-3-clause"
        return "BSD-2-Clause", "BSD 2-Clause License", "https://opensource.org/license/bsd-2-clause"
    if "Mozilla Public License" in text and "2.0" in text:
        return "MPL-2.0", "Mozilla Public License 2.0", "https://www.mozilla.org/MPL/2.0/"
    return "LicenseRef", "License", None


def find_license_file(directory):
    for name in LICENSE_FILE_NAMES:
        candidate = directory / name
        if candidate.is_file():
            return candidate
    return None


def add_license(catalog, key_prefix, text):
    spdx, name, url = detect_license(text)
    key = f"{spdx}-{key_prefix}"
    catalog["licenses"][key] = {"name": name, "url": url, "content": text.strip("\n") + "\n"}
    return key


def owner_from_location(location):
    match = re.search(r"github\.com[/:]([^/]+)/([^/.]+)", location or "")
    return match.group(1) if match else None


def website_from_location(location):
    return re.sub(r"\.git$", "", location) if location else None


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--resolved", required=True, type=Path)
    parser.add_argument("--checkouts", required=True, type=Path)
    parser.add_argument("--config", required=True, type=Path)
    parser.add_argument("--repo-root", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()

    config = json.loads(args.config.read_text())
    resolved = json.loads(args.resolved.read_text())
    excluded = set(config.get("exclude", []))
    overrides = config.get("packages", {})
    catalog = {"libraries": [], "licenses": {}}
    errors = []

    for pin in resolved.get("pins", []):
        identity = pin["identity"]
        if identity in excluded:
            continue
        checkout = args.checkouts / identity
        license_file = find_license_file(checkout)
        if license_file is None:
            errors.append(f"No license file found for Swift package '{identity}' in {checkout}")
            continue
        state = pin.get("state", {})
        version = state.get("version") or (state.get("revision") or "")[:7] or None
        override = overrides.get(identity, {})
        key = add_license(catalog, identity, license_file.read_text(errors="replace"))
        organization = override.get("organization") or owner_from_location(pin.get("location"))
        catalog["libraries"].append({
            "uniqueId": pin.get("location") or identity,
            "artifactVersion": version,
            "name": override.get("name", identity),
            "description": override.get("description"),
            "website": override.get("website") or website_from_location(pin.get("location")),
            "organization": {"name": organization} if organization else None,
            "licenses": [key],
        })

    for component in config.get("components", []):
        license_path = args.repo_root / component["licenseFile"]
        if not license_path.is_file():
            errors.append(f"Missing license file {license_path} for component '{component['name']}'")
            continue
        version = component.get("version")
        if version is None and component.get("versionFrom"):
            source = (args.repo_root / component["versionFrom"]).read_text()
            match = re.search(component["versionPattern"], source)
            version = match.group(1) if match else None
        key = add_license(catalog, component["uniqueId"].replace("/", "-"), license_path.read_text(errors="replace"))
        catalog["libraries"].append({
            "uniqueId": component["uniqueId"],
            "artifactVersion": version,
            "name": component["name"],
            "description": component.get("description"),
            "website": component.get("website"),
            "organization": {"name": component["organization"]} if component.get("organization") else None,
            "licenses": [key],
        })

    if errors:
        for message in errors:
            print(f"error: {message}", file=sys.stderr)
        return 1

    catalog["libraries"].sort(key=lambda library: library["name"].lower())
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(catalog, indent=2, ensure_ascii=False) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
