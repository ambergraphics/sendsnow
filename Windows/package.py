"""Cross-publish an offline-installable Windows preview. No upload or signing."""
from hashlib import sha256
import json
from pathlib import Path
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
import zipfile

root = Path(__file__).resolve().parent.parent
build = root / "build"
sdk = build / "win-sdk/dotnet/dotnet"
project = root / "Windows/Desktop/SendSnow.csproj"
version = ET.parse(project).findtext("./PropertyGroup/Version")
machines = {"win-x64": 0x8664, "win-arm64": 0xAA64}


def notices(rid):
    assets = json.loads((project.parent / "obj/project.assets.json").read_text())
    packages = {key.split("/")[0].lower(): value["path"]
                for key, value in assets["libraries"].items() if value["type"] == "package"}
    for framework in assets["project"]["frameworks"].values():
        for dep in framework.get("downloadDependencies", []):
            name = dep["name"].lower()
            packages[name] = name + "/" + dep["version"].lstrip("[").split(",")[0]
    sections = []
    for key, files in (
        ("mqttnet", ["LICENSE"]),
        ("bouncycastle.cryptography", ["LICENSE.md"]),
        ("microsoft.netcore.app.runtime." + rid, ["LICENSE.TXT", "THIRD-PARTY-NOTICES.TXT"]),
        ("microsoft.windowsdesktop.app.runtime." + rid, ["LICENSE"]),
    ):
        for filename in files:
            path = next(Path(folder, packages[key], filename) for folder in assets["packageFolders"]
                        if Path(folder, packages[key], filename).is_file())
            sections.append(packages[key] + "\n\n" + path.read_text(encoding="utf-8-sig"))
    return "\n\n".join(sections)


def package(rid):
    tag = f"SendSnow-Windows-{version}-{rid.removeprefix('win-')}"
    target = build / "Windows" / rid
    target.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=build) as temp:
        out = Path(temp)
        subprocess.run([str(sdk) if sdk.exists() else "dotnet", "publish", str(project),
                        "--nologo", "-c", "Release", "-r", rid, "--self-contained", "true",
                        "-p:PublishSingleFile=true", "-p:DebugType=none", "-p:DebugSymbols=false",
                        "-warnaserror", "-o", str(out)], cwd=root, check=True)
        app = out / "SendSnow.exe"
        with app.open("rb") as stream:
            header = stream.read(1024)
        offset, = struct.unpack_from("<I", header, 60)
        if (header[:2] != b"MZ" or header[offset:offset+4] != b"PE\0\0" or
                struct.unpack_from("<H", header, offset+4)[0] != machines[rid] or
                struct.unpack_from("<H", header, offset+24+68)[0] != 2 or
                app.stat().st_size < 30_000_000 or list(out.glob("*.dll"))):
            raise ValueError("Invalid architecture or missing single-file runtime")
        shutil.copyfile(root / "Windows/Start-here.txt", out / "Start here.txt")
        (out / "Notices.txt").write_text(notices(rid), encoding="utf-8")
        files = ["SendSnow.exe", "Start here.txt", "Notices.txt"]
        archive = out / (tag + ".zip")
        with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
            for filename in files:
                z.write(out / filename, filename)
        with zipfile.ZipFile(archive) as z:
            if z.namelist() != files or z.testzip() is not None:
                raise ValueError("Damaged archive")
        for filename in files:
            os.replace(out / filename, target / filename)
        result = build / archive.name
        os.replace(archive, result)
        print(result, result.stat().st_size, "bytes", "SHA-256", sha256(result.read_bytes()).hexdigest())


if __name__ == "__main__":
    requested = sys.argv[1:] or ["win-x64"]
    if any(rid not in machines for rid in requested):
        sys.exit("Usage: python3 Windows/package.py [win-x64] [win-arm64]")
    for rid in requested:
        package(rid)
