"""Build the Windows installer using the clean upstream Windows archives."""

from __future__ import annotations

import hashlib
import os
from pathlib import Path, PurePosixPath
import py_compile
import re
import shutil
import subprocess
from zipfile import ZipFile, ZIP_DEFLATED


PROJECT = Path(__file__).resolve().parents[2]
TOOLS = PROJECT / "tools"
SOURCE = TOOLS / "installer"
CACHE = PROJECT / "cache" / "installer"
COMPANION = PROJECT / "cache" / "companion" / "lotro-companion-24.12.0.50.2.zip"
PYTHON = CACHE / "python-3.14.10-embed-amd64.zip"
ICON = PROJECT / "assets" / "position-guide.ico"
BANNER = PROJECT / "assets" / "journal-kit" / "painel_pergaminho_detalhes.png"
VERSION = "0.3.7"


def verify(path: Path, expected: str) -> None:
    with path.open("rb") as data:
        if hashlib.file_digest(data, "sha256").hexdigest() != expected:
            raise ValueError(f"Divergent distribution archive: {path.name}")


def compile_program(csc: Path, output: Path, files: list[Path], *arguments: str) -> None:
    environment = os.environ.copy()
    environment.update(TEMP=str(CACHE), TMP=str(CACHE))
    subprocess.run([
        str(csc), "/nologo", "/target:winexe", "/platform:x64", "/optimize+",
        "/debug-", "/codepage:65001", f"/win32icon:{ICON}", f"/out:{output}",
        *arguments, *map(str, files),
    ], check=True, env=environment)


def add_upstream(destination: ZipFile, archive: Path, prefix: str, root: str | None = None) -> None:
    with ZipFile(archive) as source:
        for item in source.infolist():
            if item.is_dir():
                continue
            path = PurePosixPath(item.filename)
            if root:
                path = path.relative_to(root)
            if path.is_absolute() or ".." in path.parts or "\\" in item.filename:
                raise ValueError(f"Invalid upstream archive path: {item.filename}")
            if path.suffix.lower() in {".sh", ".pdb", ".log"}:
                continue
            with source.open(item) as read, destination.open(prefix + str(path), "w") as write:
                shutil.copyfileobj(read, write)


def add_plugin(archive: ZipFile) -> None:
    plugin = PROJECT / "plugin" / "DeedsNavigator"
    archive.write(plugin / "LICENSE.txt", "Plugin/LICENSE.txt")
    descriptor = (plugin / "DeedsNavigator.plugin").read_text(encoding="utf-8")
    manifest, count = re.subn(r"<Version>[^<]+</Version>", f"<Version>{VERSION}</Version>", descriptor)
    if count != 1:
        raise ValueError("Invalid plugin descriptor version")
    archive.writestr("Plugin/DeedsNavigator.plugin", manifest)
    for file in sorted((plugin / "Route").rglob("*")):
        if file.is_file() and file.suffix.lower() in {".lua", ".tga", ".jpg"}:
            archive.write(file, "Plugin/" + file.relative_to(plugin).as_posix())


def main() -> None:
    CACHE.mkdir(parents=True, exist_ok=True)
    verify(COMPANION, "7f14250c43199408624b991d066c9297bdff1c69be20ee33b20fde15b6b62054")
    verify(PYTHON, "90905e64a840557d8c1bc4f5b74db3d7ee85e3ffb217611cac1c7813acea4159")
    windows = Path(os.environ["SystemRoot"])
    csc = windows / "Microsoft.NET" / "Framework64" / "v4.0.30319" / "csc.exe"
    automation_root = windows / "Microsoft.NET" / "assembly" / "GAC_MSIL" / "System.Management.Automation"
    automation = next(automation_root.glob("v4.0_3.0.0.0__*/System.Management.Automation.dll"))
    helper = CACHE / "Deeds Navigator.exe"
    compile_program(csc, helper, [
        TOOLS / "PositionLauncher.cs", SOURCE / "InstalledPosition.cs",
        TOOLS / "tracker_text.cs", TOOLS / "minimap_heading.cs", TOOLS / "snapshot_file.cs",
    ], "/define:PACKAGED_INSTALL", f"/reference:{automation}",
        f"/resource:{TOOLS / 'watch_minimap.ps1'},watch_minimap.ps1",
        f"/resource:{TOOLS / 'hud_ocr.ps1'},hud_ocr.ps1")

    bridge_modules = (SOURCE / "bridge.py", TOOLS / "import_companion.py")
    for module in bridge_modules:
        py_compile.compile(str(module), str(CACHE / module.with_suffix(".pyc").name),
                           dfile=module.name, doraise=True, optimize=2)

    print("Preparing clean installer payload", flush=True)
    payload = CACHE / "payload.zip"
    with ZipFile(payload, "w", compression=ZIP_DEFLATED, compresslevel=3) as archive:
        add_plugin(archive)
        archive.write(helper, "Program/Deeds Navigator.exe")
        for module in bridge_modules:
            bytecode = module.with_suffix(".pyc").name
            archive.write(CACHE / bytecode, "Program/Runtime/" + bytecode)
        add_upstream(archive, COMPANION, "Program/Companion/", root="LotRO Companion")
        add_upstream(archive, PYTHON, "Program/Runtime/")

    output = PROJECT / f"DeedsNavigator-Setup-{VERSION}.exe"
    staged_executable = CACHE / output.name
    compile_program(csc, staged_executable, [SOURCE / "Setup.cs"],
                    "/reference:System.IO.Compression.dll",
                    f"/resource:{payload},payload.zip", f"/resource:{BANNER},setup-header.png")
    os.replace(staged_executable, output)
    print(f"{output.name} ({output.stat().st_size / (1024 * 1024):.1f} MiB)")


if __name__ == "__main__":
    main()
