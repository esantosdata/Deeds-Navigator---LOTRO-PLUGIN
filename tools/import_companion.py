#!/usr/bin/env python3
"""Import local LOTRO Companion deed progress into the game's PluginData folder.

Nothing is uploaded. The script reads summary.xml and deedsStatus.xml from a
Companion characters folder and writes DeedsNavigator import files locally.
"""
from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import os
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

IMPORT_KEY = "DeedsNavigator_Import_"
INDEX_KEY = "DeedsNavigator_Characters"


def lua_string(value: str) -> str:
    return '"' + (value.replace("\\", "\\\\").replace('"', '\\"')
                   .replace("\r", "\\r").replace("\n", "\\n")) + '"'


def hex_id(value: str | None) -> str | None:
    if not value:
        return None
    try:
        number = int(value, 10)
    except ValueError:
        try:
            number = int(value, 16)
        except ValueError:
            return None
    if number < 1 or number > 0xFFFFFFFF:
        return None
    return "%08X" % number


def safe_name(value: str) -> bool:
    if not value or value in {".", ".."} or any(c in value for c in '\\/:*?"<>|'):
        return False
    return not any(ord(c) < 32 for c in value)


def parse_summary(path: Path) -> dict[str, str]:
    root = ET.parse(path).getroot()
    character = root if root.tag == "character" else root.find("character")
    if character is None:
        raise ValueError("summary.xml has no <character> element: %s" % path)
    return {key: value for key, value in character.attrib.items()}


def parse_status(path: Path, tag: str) -> tuple[dict[str, bool], dict[str, str]]:
    root = ET.parse(path).getroot()
    completed: dict[str, bool] = {}
    running: dict[str, str] = {}
    for entry in root.findall(".//" + tag):
        ident = hex_id(entry.get("key") or entry.get("id"))
        if ident is None:
            continue
        is_done = entry.get("state") == "COMPLETED"
        try:
            is_done = is_done or float(entry.get("completionCount", "0")) >= 1
        except ValueError:
            pass
        if is_done:
            completed[ident] = True
            continue
        rows: list[str] = []
        for objective in entry.findall(".//objectiveStatus"):
            objective_index = objective.get("index")
            if not objective_index or not objective_index.isdigit():
                continue
            for condition in objective.findall("conditionStatus"):
                condition_index = condition.get("index")
                if not condition_index or not condition_index.isdigit():
                    continue
                state = "1" if condition.get("state") == "COMPLETED" else "0"
                count = condition.get("count")
                if count is None or not count.isdigit():
                    count = "-"
                rows.append("%s:%s:%s:%s" % (objective_index, condition_index, state, count))
        if rows:
            running[ident] = ";".join(rows)
    return completed, running


def plugin_data(character: str, server: str, date: str, level: str,
                completed: dict[str, bool], running: dict[str, str],
                completed_quests: dict[str, bool], running_quests: dict[str, str]) -> str:
    lines = [
        "return {",
        '\t["version"] = "1",',
        '\t["character"] = %s,' % lua_string(character),
        '\t["server"] = %s,' % lua_string(server),
        '\t["date"] = %s,' % lua_string(date),
        '\t["level"] = %s,' % lua_string(level),
        '\t["source"] = "LOTRO Companion",',
        '\t["completed"] = {',
    ]
    ids = sorted(completed)
    for index, ident in enumerate(ids):
        suffix = "," if index + 1 < len(ids) else ""
        lines.append("\t\t[%s] = true%s" % (lua_string(ident), suffix))
    lines.extend(["\t},", '\t["running"] = {'])
    running_ids = sorted(running)
    for index, ident in enumerate(running_ids):
        suffix = "," if index + 1 < len(running_ids) else ""
        lines.append("\t\t[%s] = %s%s" % (lua_string(ident), lua_string(running[ident]), suffix))
    lines.extend(["\t},", '\t["completedQuests"] = {'])
    quest_ids = sorted(completed_quests)
    for index, ident in enumerate(quest_ids):
        suffix = "," if index + 1 < len(quest_ids) else ""
        lines.append("\t\t[%s] = true%s" % (lua_string(ident), suffix))
    lines.extend(["\t},", '\t["runningQuests"] = {'])
    quest_running_ids = sorted(running_quests)
    for index, ident in enumerate(quest_running_ids):
        suffix = "," if index + 1 < len(quest_running_ids) else ""
        lines.append("\t\t[%s] = %s%s" % (lua_string(ident), lua_string(running_quests[ident]), suffix))
    lines.extend(["\t}", "}", ""])
    revision = hashlib.sha256("\n".join(lines).encode("utf-8")).hexdigest()
    lines.insert(2, '\t["revision"] = "%s",' % revision)
    return "\n".join(lines)


def character_folders(source: Path) -> list[Path]:
    if (source / "summary.xml").is_file():
        return [source]
    return sorted(path.parent for path in source.glob("toon-*/summary.xml"))


def date_string(value: str | None, summary_path: Path) -> str:
    if value:
        try:
            return dt.datetime.fromisoformat(value.replace("Z", "+00:00")).date().isoformat()
        except ValueError:
            pass
    return dt.datetime.fromtimestamp(summary_path.stat().st_mtime).date().isoformat()


def write_changed(path: Path, text: str) -> None:
    payload = text.encode("utf-8")
    try:
        if path.read_bytes() == payload:
            return
    except FileNotFoundError:
        pass

    with tempfile.NamedTemporaryFile(dir=path.parent, suffix=".tmp", delete=False) as staged:
        temporary = Path(staged.name)
        try:
            staged.write(payload)
            staged.close()
            os.replace(temporary, path)
        finally:
            temporary.unlink(missing_ok=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--companion", required=True, type=Path,
                        help="LOTRO Companion characters folder, or one toon-NNNNN folder")
    parser.add_argument("--plugin-data", type=Path,
                        default=Path.home() / "Documents" / "The Lord of the Rings Online" / "PluginData",
                        help="game PluginData folder (default: current Windows profile)")
    parser.add_argument("--account", help="PluginData account folder; defaults to Companion summary.xml")
    parser.add_argument("--server", help="PluginData server folder; defaults to Companion summary.xml")
    parser.add_argument("--automatic", action="store_true",
                        help="quietly sync existing game profiles and retry incomplete exports on the next run")
    args = parser.parse_args()

    if not args.companion.is_dir():
        raise SystemExit("Companion folder not found: %s" % args.companion)
    if not args.plugin_data.is_dir():
        raise SystemExit("PluginData folder not found: %s" % args.plugin_data)

    indices: dict[tuple[str, str], dict[str, bool]] = {}
    imported_count = 0
    for folder in character_folders(args.companion):
        summary_path = folder / "summary.xml"
        deeds_path = folder / "deedsStatus.xml"
        quests_path = folder / "questsStatus.xml"
        if not deeds_path.is_file():
            continue
        try:
            summary = parse_summary(summary_path)
            completed, running = parse_status(deeds_path, "deedStatus")
            if quests_path.is_file():
                completed_quests, running_quests = parse_status(quests_path, "questStatus")
            else:
                completed_quests, running_quests = {}, {}
            date = date_string(summary.get("importDate"), summary_path)
        except (OSError, ET.ParseError, ValueError):
            if args.automatic:
                continue
            raise
        name = summary.get("name", "")
        account = args.account or summary.get("account", "")
        server = args.server or summary.get("server", "")
        if not safe_name(name):
            if not args.automatic:
                print("Ignored a character with an unsupported name in %s" % folder)
            continue
        if not safe_name(account) or not safe_name(server):
            if not args.automatic:
                print("No safe account/server folder for %s; use --account and --server" % name)
            continue

        profile = args.plugin_data / account / server
        if args.automatic and not profile.is_dir():
            continue
        destination = profile / "AllCharacters"
        destination.mkdir(parents=True, exist_ok=True)
        payload = plugin_data(name, server, date,
                              summary.get("level", ""), completed, running,
                              completed_quests, running_quests)
        target = destination / (IMPORT_KEY + name + ".plugindata")
        write_changed(target, payload)
        indices.setdefault((account, server), {})[name] = True
        imported_count += 1
        if not args.automatic:
            print("%s: %d concluídas; %d em andamento" % (name, len(completed), len(running)))

    if imported_count == 0 and not args.automatic:
        raise SystemExit("No character with summary.xml and deedsStatus.xml found.")
    for (account, server), index in indices.items():
        index_path = args.plugin_data / account / server / "AllCharacters" / (INDEX_KEY + ".plugindata")
        rows = ["return {", "\t[\"version\"] = \"1\","]
        names = sorted(index)
        for position, name in enumerate(names):
            suffix = "," if position + 1 < len(names) else ""
            rows.append("\t[%s] = true%s" % (lua_string(name), suffix))
        rows.extend(["}", ""])
        write_changed(index_path, "\n".join(rows))
    if not args.automatic:
        print("PluginData written under: %s" % args.plugin_data)
    return 0


if __name__ == "__main__":
    sys.exit(main())
