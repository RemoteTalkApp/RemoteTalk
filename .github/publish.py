"""Promote a verified draft in this repository. Never run code from an uploaded app."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile
import xml.etree.ElementTree as ET

REPO = "RemoteTalkApp/RemoteTalk"
SPARKLE_KEY = "3Saqy8/GUlLtkiDul6ZvYkDrjhd30F6eXU4lUGYcMPQ="
NS = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"


def require(ok, message):
    if not ok:
        raise ValueError(message)


def api(path, *args):
    return json.loads(subprocess.check_output(["gh", "api", f"repos/{REPO}/{path}", *args]))


def version(tag):
    require(re.fullmatch(r"v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)", tag, re.ASCII), "Invalid version")
    return tuple(map(int, tag[1:].split(".")))


def verify(folder, tag, feed_sha):
    archive = folder / f"RemoteTalk-{tag[1:]}-arm64.zip"
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    require(archive.with_suffix(".zip.sha256").read_bytes() == f"{digest}  {archive.name}\n".encode(), "Bad checksum")
    feed = (folder / "appcast.xml").read_bytes()
    require(hashlib.sha256(feed).hexdigest() == feed_sha, "Feed differs from the release Mac")
    body, _, block = feed.rpartition(b"<!-- sparkle-signatures:\n")
    sig = re.fullmatch(rb"edSignature: (\S+)\nlength: (\d+)\n-->\n", block)
    require(sig and int(sig[2]) == len(body), "Missing signed appcast")
    item = ET.fromstring(body).find("channel/item")
    enclosure = item.find("enclosure")
    require(item.findtext(NS + "shortVersionString") == tag[1:] and
            enclosure.get("url") == f"https://github.com/{REPO}/releases/download/{tag}/{archive.name}" and
            int(enclosure.get("length")) == archive.stat().st_size, "Wrong update target")
    signed = folder / "signed-feed"
    signed.write_bytes(body)
    subprocess.run(["xcrun", "swift", "-", SPARKLE_KEY, str(signed), sig[1].decode(),
                    str(archive), enclosure.attrib[NS + "edSignature"]], check=True, text=True, input="""
import CryptoKit
import Foundation
let args = CommandLine.arguments
let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: args[1])!)
for i in [2, 4] {
    let data = try Data(contentsOf: URL(fileURLWithPath: args[i]))
    guard let sig = Data(base64Encoded: args[i+1]), key.isValidSignature(sig, for: data) else { exit(1) }
}
""")
    app = folder / "bundle/RemoteTalk.app"
    subprocess.run(["ditto", "-xk", archive, app.parent], check=True)
    subprocess.run(["codesign", "--verify", "--strict", "--deep", app], check=True)
    subprocess.run(["xcrun", "stapler", "validate", app], check=True)
    subprocess.run(["spctl", "--assess", "--type", "execute", app], check=True)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    build = item.findtext(NS + "version")
    require(info["CFBundleIdentifier"] == "local.remotetalk.mac" and info["SUPublicEDKey"] == SPARKLE_KEY and
            info["CFBundleVersion"] == build and info["CFBundleShortVersionString"] == tag[1:], "Wrong bundle")
    return item.findtext("description").strip() + f"\n\nmacOS 14+ · Apple Silicon · Build {build}"


def main():
    tag, rid = os.environ["TAG"], os.environ["DRAFT_ID"]
    require(re.fullmatch("[1-9][0-9]*", rid), "Invalid draft ID")
    require(version(tag) > version(api("releases/latest")["tag_name"]), "Expected a newer version")
    path = "releases/" + rid
    draft = api(path)
    archive = f"RemoteTalk-{tag[1:]}-arm64.zip"
    names = {archive, archive + ".sha256", "appcast.xml"}
    require(draft["draft"] and not draft["prerelease"] and draft["tag_name"] == tag and
            draft["author"]["login"] == "remotetalkapp-byte" and draft["name"] == "RemoteTalk " + tag[1:] and
            draft["target_commitish"] == os.environ["GITHUB_SHA"], "Unexpected release or source revision")
    require(len(draft["assets"]) == 3 and {a["name"] for a in draft["assets"]} == names, "Unexpected assets")
    with tempfile.TemporaryDirectory() as temp:
        folder = Path(temp)
        for asset in draft["assets"]:
            require(asset["state"] == "uploaded" and 0 < asset["size"] <= 100_000_000, "Invalid upload")
            data = subprocess.check_output(["gh", "api", f"repos/{REPO}/releases/assets/{asset['id']}",
                                            "-H", "Accept: application/octet-stream"])
            require("sha256:" + hashlib.sha256(data).hexdigest() == asset["digest"], "Asset digest mismatch")
            (folder / asset["name"]).write_bytes(data)
        notes = verify(folder, tag, os.environ["FEED_SHA256"])
    require(draft["body"].replace("\r\n", "\n") == notes, "Release notes differ from the signed feed")
    require(not any(r["ref"] == "refs/tags/" + tag for r in api("git/matching-refs/tags/" + tag)), "Tag exists")
    require(api("commits/main")["sha"] == draft["target_commitish"], "Main changed")
    current = api(path)
    for field in ("draft", "prerelease", "tag_name", "name", "body", "target_commitish"):
        require(current[field] == draft[field], "Draft changed during verification")
    def identity(release):
        return sorted((a["id"], a["name"], a["digest"], a["state"]) for a in release["assets"])
    require(identity(current) == identity(draft), "Assets changed during verification")
    result = api(path, "-X", "PATCH", "-F", "draft=false", "-f", "make_latest=true")
    require(not result["draft"] and identity(result) == identity(draft), "Verify the published release")
    print(result["html_url"])


if __name__ == "__main__":
    main()
