#!/usr/bin/env python3
"""Verify local release artifacts and publish them to the private PhotoPick repository."""
import argparse
import gzip
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tarfile
import zipfile
from tempfile import TemporaryDirectory

REPO = "chicogong/photo-pick"
ROOT = Path(__file__).resolve().parents[1]


def run(*args, **kwargs):
    return subprocess.check_output(args, **kwargs).decode().strip()


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def settings(commit):
    config = subprocess.check_output(["git", "show", f"{commit}:project.yml"])
    result = run("ruby", "-ryaml", "-rjson", "-e",
                 'puts YAML.safe_load(STDIN.read)["settings"]["base"].to_json', input=config)
    base = json.loads(result)
    version = base["MARKETING_VERSION"]
    require(re.fullmatch(r"\d+\.\d+\.\d+", version), "Invalid release version")
    return version, str(base["CURRENT_PROJECT_VERSION"])


def stream_digest(stream):
    sha = hashlib.sha256()
    for block in iter(lambda: stream.read(1024 * 1024), b""):
        sha.update(block)
    return sha.hexdigest()


def digest(path):
    with path.open("rb") as stream:
        return stream_digest(stream)


def verify(folder, version, build, commit):
    base = f"PhotoPick-{version}"
    mac = f"{base}-macOS-arm64"
    ios = f"{base}-iOS-unsigned.ipa"
    source = f"{base}-source.tar.gz"
    names = {mac + ".dmg", mac + ".zip", ios, source}
    require({p.name for p in folder.iterdir()} == names | {"SHA256SUMS"}, "Unexpected release contents")
    sums = {name: digest(folder / name) for name in sorted(names)}
    require((folder / "SHA256SUMS").read_text().splitlines() ==
            [f"{checksum}  {name}" for name, checksum in sums.items()], "Checksum manifest mismatch")
    with gzip.open(folder / source, "rb") as stream:
        actual_tree = stream_digest(stream)
    with subprocess.Popen(["git", "archive", "--format=tar", f"--prefix={base}/", commit],
                          stdout=subprocess.PIPE) as git_archive:
        expected_tree = stream_digest(git_archive.stdout)
        require(git_archive.wait() == 0 and actual_tree == expected_tree, "Source archive differs from Git")
    with tarfile.open(folder / source, "r:gz") as archive:
        require(archive.pax_headers.get("comment") == commit, "Source commit mismatch")
        license_text = archive.extractfile(f"{base}/LICENSE").read()
    for name, platform, prefix in [(mac + ".zip", "mac", "PhotoPick.app/Contents/"),
                                    (ios, "ios", "Payload/PhotoPick.app/")]:
        with zipfile.ZipFile(folder / name) as archive:
            require(archive.testzip() is None, f"Corrupt archive: {name}")
            paths = archive.namelist()
            require(not any(p.endswith((".mobileprovision", ".provisionprofile", ".p12", ".jpg", ".mp4")) for p in paths),
                    f"Unexpected profile, key or media in {name}")
            license_path = prefix + ("Resources/" if platform == "mac" else "") + "LICENSE"
            require(archive.read(license_path) == license_text, f"License mismatch: {name}")
            info = plistlib.loads(archive.read(prefix + "Info.plist"))
            require((info["CFBundleIdentifier"], info["CFBundleShortVersionString"], info["CFBundleVersion"]) ==
                    (f"com.chicogong.photopick.{platform}", version, build), f"App identity mismatch: {name}")
            if platform == "ios":
                require(info["DTPlatformName"] == "iphoneos" and int(info["DTPlatformVersion"].split(".")[0]) >= 27,
                        "Expected a physical iPhone build using the release SDK")
                require(not any("/_CodeSignature/" in p for p in paths), "Expected an unsigned IPA")
    with TemporaryDirectory() as tmp:
        mount = Path(tmp) / "mount"
        unpacked = Path(tmp) / "zip"
        mount.mkdir()
        subprocess.run(["ditto", "-x", "-k", folder / (mac + ".zip"), unpacked], check=True)
        subprocess.run(["hdiutil", "verify", "-quiet", folder / (mac + ".dmg")], check=True)
        subprocess.run(["hdiutil", "attach", "-quiet", "-nobrowse", "-readonly", "-mountpoint", mount,
                        folder / (mac + ".dmg")], check=True)
        try:
            require(os.readlink(mount / "Applications") == "/Applications", "Invalid installation shortcut")
            subprocess.run(["diff", "-qr", unpacked / "PhotoPick.app", mount / "PhotoPick.app"], check=True)
            subprocess.run(["codesign", "--verify", "--deep", "--strict", mount / "PhotoPick.app"], check=True)
        finally:
            subprocess.run(["hdiutil", "detach", "-quiet", mount], check=True)
    sums["SHA256SUMS"] = digest(folder / "SHA256SUMS")
    print(f"Verified {len(sums)} files for {version} ({build}) at {commit}")
    return sums


def publish(folder, version, commit, sums, notes, preview):
    repo = json.loads(run("gh", "repo", "view", "--json", "nameWithOwner,visibility,defaultBranchRef"))
    require(repo["nameWithOwner"] == REPO and repo["visibility"] == "PRIVATE", "Expected the private PhotoPick repository")
    branch = repo["defaultBranchRef"]["name"]
    require(run("git", "ls-remote", "origin", f"refs/heads/{branch}").split()[0] == commit,
            "Push the verified source commit before publishing")
    tag = "v" + version
    ref = f"refs/tags/{tag}"
    refs = dict((r.split()[1], r.split()[0]) for r in run("git", "ls-remote", "origin", ref, ref + "^{}").splitlines())
    require(not refs or refs.get(ref + "^{}", refs.get(ref)) == commit, "Existing tag points to a different commit")
    api = f"repos/{REPO}/releases"
    pages = json.loads(run("gh", "api", "--paginate", "--slurp", api + "?per_page=100"))
    release = next((r for page in pages for r in page if r["tag_name"] == tag), None)
    if release is None:
        subprocess.run(["gh", "release", "create", tag, "--repo", REPO, "--draft", "--target", commit,
                        "--title", "PhotoPick " + version, "--notes-file", notes], check=True)
    def read():
        return json.loads(run("gh", "release", "view", tag, "--repo", REPO, "--json",
                              "assets,isDraft,isPrerelease,targetCommitish,url"))
    release = read()
    require(release["targetCommitish"] == commit, "Existing release belongs to a different commit")
    remote = {a["name"]: a["digest"] for a in release["assets"]}
    require(all(n in sums and d == "sha256:" + sums[n] for n, d in remote.items()), "Remote asset conflict")
    missing = sorted(set(sums) - remote.keys())
    if missing:
        require(release["isDraft"], "Published release is missing artifacts")
        subprocess.run(["gh", "release", "upload", tag, "--repo", REPO, *(folder / n for n in missing)], check=True)
    def check_assets(result):
        require({a["name"]: a["digest"] for a in result["assets"]} ==
                {n: "sha256:" + d for n, d in sums.items()}, "Remote SHA-256 mismatch")
    check_assets(read())
    if release["isDraft"]:
        subprocess.run(["gh", "release", "edit", tag, "--repo", REPO, "--notes-file", notes, "--draft=false",
                        "--prerelease=" + str(preview).lower(), "--latest=" + str(not preview).lower()], check=True)
    result = read()
    check_assets(result)
    require(not result["isDraft"] and result["isPrerelease"] == preview, "Release channel mismatch")
    print(result["url"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("version")
    check = commands.add_parser("verify")
    check.add_argument("--directory", type=Path)
    check.add_argument("--commit", default="HEAD")
    ship = commands.add_parser("publish")
    ship.add_argument("--notes", required=True, type=Path)
    ship.add_argument("--prerelease", action="store_true")
    args = parser.parse_args()
    os.chdir(ROOT)
    commit = run("git", "rev-parse", "--verify", getattr(args, "commit", "HEAD") + "^{commit}")
    version, build = settings(commit)
    if args.command == "version":
        print(version)
        return
    folder = (getattr(args, "directory", None) or ROOT / "DerivedData/releases" / ("v" + version)).resolve()
    sums = verify(folder, version, build, commit)
    if args.command == "publish":
        require(not run("git", "status", "--porcelain"), "Commit the release changes first")
        require(args.notes.is_file(), "Missing release notes")
        publish(folder, version, commit, sums, args.notes, args.prerelease)


if __name__ == "__main__":
    main()
