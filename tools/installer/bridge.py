"""Configure the bundled Companion and sync its local exports."""

from __future__ import annotations

import json
import os
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

from import_companion import character_folders, parse_summary, safe_name, write_changed
from import_companion import main as import_history


def set_property(path: Path, key: str, value: str) -> None:
    lines = path.read_text(encoding="latin-1").splitlines() if path.is_file() else []
    lines = [line for line in lines if line.partition("=")[0].strip() != key]
    lines.append(key + "=" + value)
    write_changed(path, "\n".join(lines) + "\n")


def java_path(path: Path) -> str:
    return json.dumps(path.as_posix(), ensure_ascii=True)[1:-1]


def configure_companion(program: Path, history: Path, game: Path) -> None:
    preferences = history / "preferences"
    preferences.mkdir(parents=True, exist_ok=True)
    params = program / "Companion" / "app" / "data" / "config" / "params.txt"
    set_property(params, "user.data.root.dir", java_path(history))
    config = preferences / "DatConfiguration.properties"
    set_property(config, "__name__", "DatConfiguration")
    set_property(config, "ClientPath", java_path(game))


def safe_component(name: str) -> bool:
    return (safe_name(name) and not name.endswith((" ", ".")) and
            not os.path.isreserved(name) and name.lower() not in {"allservers", "allcharacters"})


def inside(path: Path, parent: Path) -> bool:
    return path.resolve().is_relative_to(parent.resolve())


def enable_autoload(profile: Path) -> None:
    path = profile / "PluginOptions.xml"
    if path.is_file():
        root = ET.parse(path, parser=ET.XMLParser(
            target=ET.TreeBuilder(insert_comments=True))).getroot()
    else:
        root = ET.Element("PluginOptions")
    if root.tag != "PluginOptions":
        return
    options = root.find("AutoloadOptions")
    if options is None:
        options = ET.SubElement(root, "AutoloadOptions")
    plugin = next((item for item in options.findall("Plugin")
                   if item.get("Name", "").lower() == "deedsnavigator"), None)
    if plugin is None:
        plugin = ET.SubElement(options, "Plugin", Name="DeedsNavigator")
    elif plugin.get("AllCharacters") == "true":
        return
    plugin.set("AllCharacters", "true")
    ET.indent(root, space="  ")
    text = ET.tostring(root, encoding="unicode")
    write_changed(path, '<?xml version="1.0" encoding="UTF-8"?>\n' + text + "\n")


def game_profiles(plugin_data: Path):
    for account in plugin_data.iterdir():
        if not account.is_dir() or not safe_component(account.name) or not inside(account, plugin_data):
            continue
        for profile in account.iterdir():
            if (profile.is_dir() and safe_component(profile.name) and inside(profile, account) and
                    ((profile / "AllCharacters").is_dir() or (profile / "PluginOptions.xml").is_file())):
                yield profile


def prepare_imported_profiles(source: Path, plugin_data: Path) -> None:
    for folder in character_folders(source):
        if not (folder / "deedsStatus.xml").is_file():
            continue
        try:
            summary = parse_summary(folder / "summary.xml")
        except (OSError, ValueError, ET.ParseError):
            continue
        account = summary.get("account", "")
        server = summary.get("server", "")
        if not safe_component(account) or not safe_component(server):
            continue
        profile = plugin_data / account / server
        if inside(profile, plugin_data):
            (profile.parent / "AllServers").mkdir(parents=True, exist_ok=True)
            (profile / "AllCharacters").mkdir(parents=True, exist_ok=True)


def sync(history: Path, plugin_data: Path, game_running: bool) -> int:
    plugin_data.mkdir(parents=True, exist_ok=True)
    source = history / "characters"
    if source.is_dir():
        prepare_imported_profiles(source, plugin_data)
    if not game_running:
        for profile in game_profiles(plugin_data):
            try:
                enable_autoload(profile)
            except (OSError, ET.ParseError):
                # The client can update an options file during sign-in or exit.
                continue
    if source.is_dir():
        sys.argv = [sys.argv[0], "--automatic", "--companion", str(source), "--plugin-data", str(plugin_data)]
        return import_history()
    return 0


def main() -> int:
    command, program_string = sys.argv[1:3]
    program = Path(program_string)
    game, documents = (program / "folders.txt").read_text(encoding="utf-8-sig").splitlines()
    history = program.parent / "History"
    if command == "configure":
        configure_companion(program, history, Path(game))
        return 0
    if command == "sync":
        return sync(history, Path(documents) / "PluginData", game_running=sys.argv[3] == "running")
    return 2


if __name__ == "__main__":
    sys.exit(main())
