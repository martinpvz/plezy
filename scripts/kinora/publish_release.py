#!/usr/bin/env python3
"""Publishes a Kinora release that the app's own updater can install.

    scripts/kinora/publish_release.py --phone app-arm64.apk --tv app-arm.apk \\
        --notes-es "…" --notes-en "…" --tag kinora-v2.26.0-161 [--dry-run]

Checks both APKs (package, versions, ABI, signing key), writes version.json and
creates a GitHub release with kinora-phone.apk, kinora-tv.apk and version.json:
a draft first, published as "latest" once everything is uploaded. Needs the
Android SDK (aapt2, apksigner) and, unless --dry-run, an authenticated `gh`.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = "martinpvz/plezy"
PACKAGE = "com.kinora.app"
CERT_SHA256 = "2369c8cc10f53ce4fbc18819eea6e1709823631b5c243fcb0dde0c7c0ec2bf25"
# Argument, ABI, asset name, and the thousands `flutter build apk --split-per-abi`
# adds to that ABI's versionCode.
TARGETS = (("phone", "arm64-v8a", "kinora-phone.apk", 2000), ("tv", "armeabi-v7a", "kinora-tv.apk", 1000))


class PublishError(Exception):
    pass


def run(*command: str, **kwargs) -> subprocess.CompletedProcess:
    return subprocess.run(command, capture_output=True, text=True, **kwargs)


def build_tool(name: str) -> str:
    sdk = Path(os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or "/opt/android-sdk")
    versions = sorted(
        (path for path in (sdk / "build-tools").glob(f"*/{name}")),
        key=lambda path: [int(n) for n in re.findall(r"\d+", path.parent.name)],
    )
    if versions:
        return str(versions[-1])
    found = shutil.which(name)
    if not found:
        raise PublishError(f"{name} not found: set ANDROID_HOME")
    return found


def parse_badging(output: str) -> dict:
    package = re.search(r"^package: name='([^']*)' versionCode='(\d+)' versionName='([^']*)'", output, re.M)
    native = re.search(r"^native-code:(.*)$", output, re.M)
    if not package:
        raise PublishError("aapt2 printed no package line")
    return {
        "package": package[1],
        "versionCode": int(package[2]),
        "versionName": package[3],
        "abis": re.findall(r"'([^']+)'", native[1]) if native else [],
    }


def certificates(output: str) -> set[str]:
    return set(re.findall(r"certificate SHA-256 digest: ([0-9a-f]{64})", output))


def inspect(path: Path) -> dict:
    badging = run(build_tool("aapt2"), "dump", "badging", str(path))
    if badging.returncode != 0:
        raise PublishError(f"aapt2 cannot read {path}: {badging.stderr.strip()}")
    verify = run(build_tool("apksigner"), "verify", "--print-certs", str(path))
    if verify.returncode != 0:
        raise PublishError(f"{path} is not properly signed: {verify.stderr.strip()}")
    return {**parse_badging(badging.stdout), "certificates": certificates(verify.stdout)}


def base_code(codes: dict[str, int]) -> int:
    """The build number behind the APKs' versionCodes: the same in both, or
    offset per ABI as --split-per-abi does."""
    if len(set(codes.values())) == 1:
        return next(iter(codes.values()))
    bases = {codes[abi] - offset for _, abi, _, offset in TARGETS}
    if len(bases) != 1 or not 0 < next(iter(bases)) < 1000:
        raise PublishError(f"The APKs are different builds: versionCode {codes}")
    return next(iter(bases))


def build_manifest(apks: dict[str, dict], notes: dict[str, str], tag: str, latest: dict | None) -> dict:
    """[apks] by ABI, each with what [inspect] returns plus size and sha256."""
    for _, abi, asset, _ in TARGETS:
        apk = apks[abi]
        if apk["package"] != PACKAGE:
            raise PublishError(f"{asset}: package is {apk['package']}, not {PACKAGE}")
        if apk["abis"] != [abi]:
            raise PublishError(f"{asset}: has ABIs {apk['abis']}, expected only {abi}")
        if apk["certificates"] != {CERT_SHA256}:
            raise PublishError(f"{asset}: not signed with Kinora's key ({apk['certificates']})")
    names = {apk["versionName"] for apk in apks.values()}
    if len(names) != 1:
        raise PublishError(f"The APKs have different versionName: {names}")
    codes = {abi: apk["versionCode"] for abi, apk in apks.items()}
    base = base_code(codes)

    if latest:
        for abi, code in codes.items():
            entry = latest.get("apks", {}).get(abi, {})
            previous = entry.get("versionCode", latest.get("versionCode", 0))
            if code <= previous:
                raise PublishError(
                    f"{abi}: versionCode {code} is not above the latest release's {previous}; "
                    "raise `version: x+N` in pubspec.yaml"
                )

    download = f"https://github.com/{REPO}/releases/download/{tag}"
    entries = {}
    for _, abi, asset, _ in TARGETS:
        entry = {"url": f"{download}/{asset}", "size": apks[abi]["size"], "sha256": apks[abi]["sha256"]}
        if codes[abi] != base:
            entry["versionCode"] = codes[abi]
        entries[abi] = entry
    return {"versionName": names.pop(), "versionCode": base, "notes": notes, "apks": entries}


def gh(*arguments: str) -> str:
    result = run("gh", "api", *arguments)
    if result.returncode != 0:
        raise PublishError(f"gh api {' '.join(arguments)}: {(result.stderr or result.stdout).strip()}")
    return result.stdout


def latest_manifest() -> dict | None:
    """version.json of the latest release; None when there is none yet."""
    result = run("gh", "api", f"repos/{REPO}/releases/latest")
    if result.returncode != 0:
        if "HTTP 404" in result.stderr:
            return None
        raise PublishError(f"Cannot read the latest release: {result.stderr.strip()}")
    for asset in json.loads(result.stdout).get("assets", []):
        if asset["name"] == "version.json":
            return json.loads(gh("-H", "Accept: application/octet-stream", f"repos/{REPO}/releases/assets/{asset['id']}"))
    return None


def publish(tag: str, files: dict[str, Path], notes: dict[str, str], target: str | None) -> str:
    create = ["-X", "POST", f"repos/{REPO}/releases", "-f", f"tag_name={tag}", "-f", f"name={tag}"]
    create += ["-f", f"body={notes['es']}\n\n{notes['en']}", "-F", "draft=true"]
    if target:
        create += ["-f", f"target_commitish={target}"]
    release = json.loads(gh(*create))
    try:
        for name, path in files.items():
            print(f"Uploading {name}…")
            gh(
                "-X", "POST", "-H", "Content-Type: application/octet-stream",
                f"https://uploads.github.com/repos/{REPO}/releases/{release['id']}/assets?name={name}",
                "--input", str(path),
            )  # fmt: skip
        published = gh(
            "-X", "PATCH", f"repos/{REPO}/releases/{release['id']}", "-F", "draft=false", "-f", "make_latest=true"
        )
    except PublishError:
        print(f"The release stays a draft (id {release['id']}): delete it before trying again.", file=sys.stderr)
        raise
    return json.loads(published)["html_url"]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--phone", required=True, type=Path, help="arm64-v8a APK")
    parser.add_argument("--tv", required=True, type=Path, help="armeabi-v7a APK")
    parser.add_argument("--notes-es", required=True)
    parser.add_argument("--notes-en", required=True)
    parser.add_argument("--tag", required=True, help="new release tag, e.g. kinora-v2.26.0-161")
    parser.add_argument("--target", help="commit or branch the tag points to (default: the default branch)")
    parser.add_argument("--dry-run", action="store_true", help="check and print version.json; publish nothing")
    args = parser.parse_args(argv)
    try:
        if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", args.tag):
            raise PublishError("The tag may only have letters, digits, '.', '_' and '-'")
        sources = {"arm64-v8a": args.phone, "armeabi-v7a": args.tv}
        apks = {}
        for abi, path in sources.items():
            with path.open("rb") as stream:
                digest = hashlib.file_digest(stream, "sha256").hexdigest()
            apks[abi] = {**inspect(path), "size": path.stat().st_size, "sha256": digest}

        try:
            latest = latest_manifest()
        except (PublishError, OSError) as error:
            if not args.dry_run:
                raise
            print(f"Warning: versionCode not compared with the latest release ({error})", file=sys.stderr)
            latest = None

        notes = {"es": args.notes_es.strip(), "en": args.notes_en.strip()}
        for language, text in notes.items():
            if len(text) > 300:
                print(f"Warning: the app shows only 300 characters of the {language} notes", file=sys.stderr)
        manifest = build_manifest(apks, notes, args.tag, latest)
        text = json.dumps(manifest, ensure_ascii=False, indent=2) + "\n"
        print(text, end="")
        if args.dry_run:
            return 0

        with tempfile.TemporaryDirectory() as directory:
            manifest_path = Path(directory) / "version.json"
            manifest_path.write_text(text, encoding="utf-8")
            files = {asset: sources[abi] for _, abi, asset, _ in TARGETS}
            files["version.json"] = manifest_path
            print(publish(args.tag, files, notes, args.target))
        return 0
    except (PublishError, OSError) as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
