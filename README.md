# Deeds Navigator for LOTRO

[Leia em português](README.pt-BR.md) · [Player guide (PDF)](docs/player-guide-en.pdf)

Good morning! My name is Hyper, and I’m a developer in the MMORPG space. I recently gave LOTRO a try and wondered why I hadn’t played it sooner. I’m really enjoying the game. When I looked for add-ons and interface guides, I mostly found XML edits and a handful of useful add-ons. At first, I felt a bit lost. The game can be counterintuitive for new players, and I also see a certain beauty in that. With that in mind, I created a tool that might help. Please feel free to share your thoughts, as I’m still learning the ropes myself.

A quick note for your first session. After installing, open the **Deeds Navigator** shortcut and look for its icon in the Windows system tray near the clock. Its right-click menu has **Importar histórico** (Import history). In game, use `/deeds en` or choose **English** in the guide’s **Options**. The language takes effect the next time the plugin loads.

I’d been playing for about six days when I started testing it. This is still a test release. The plugin uses LOTRO’s Lua interface, the Windows helper reads visible minimap and tracker text, and LOTRO Companion handles the initial character history import.

![Deeds Navigator journal with the Sickle-fly Slayer deed and its kill count](docs/screenshots/journal.png)

## Download

[**Download DeedsNavigator.zip for Windows**](https://github.com/esantosdata/Deeds-Navigator---LOTRO-PLUGIN/releases/download/v0.3.7/DeedsNavigator.zip)

The archive contains the **0.3.7** installer and both player guides. Use the 64-bit LOTRO client. The installer includes the plugin, its Windows helper and LOTRO Companion.

Mirror links shared by Hyper are available on [UploadNow](https://uploadnow.io/s/e4915091-ddab-423f-bb48-e4da38c19458) and [Google Drive](https://drive.google.com/file/d/1gaiz3WMj56c_LP7bTo44IL-zUTqa16yB/view?usp=drive_link). Compare the downloaded ZIP against these checksums. [VirusTotal report for this SHA-256](https://www.virustotal.com/gui/file/c8ddefc9665e44ef263153619dbd1e5795c88b937b9115951163a67afe7ce843)

| Checksum for `DeedsNavigator.zip` | Value |
| --- | --- |
| SHA-256 | `c8ddefc9665e44ef263153619dbd1e5795c88b937b9115951163a67afe7ce843` |
| MD5 | `8708218d414a34456bedbd41ab81ddfd` |

## Install and import your history

1. Extract the ZIP and run `DeedsNavigator-Setup-0.3.7.exe`. Select the LOTRO installation folder containing `x64`. The LOTRO data folder defaults to `Documents\The Lord of the Rings Online`. Select **Procurar** (Browse) if your client uses another location.
2. Select **Instalar** (Install) and open the desktop shortcut. Leave the helper running in the system tray.
3. Enter the world with the character you want to import. Open **Importar histórico** (Import history) from the tray menu. In Companion, choose **Misc**, then **Import from LOTRO**. Select **Deeds Status** and **Quests Status**, click **Refresh**, choose your character and click **Start**. The helper syncs the export to the plugin. [LOTRO Companion character import guide](https://github.com/LotroCompanion/lotro-companion-doc/blob/master/UserManual/Overview/main.md#character-import)
4. On a new account, exit LOTRO once with the helper running so it can set up automatic loading. Enter the world again and type `/deeds`. To load the plugin manually for the current session, use `/plugins load DeedsNavigator`.

## Playing with Deeds Navigator

- **Journal.** Search deed names in English or Brazilian Portuguese. Filter by region, area, type and status. Choose **With route** to show deeds with mapped points. The details show available progress, objectives and rewards.
- **Area map and route map.** The area map shows exploration compass pins and red hunting pins in the selected area. For a specific deed, choose **Open route on map** and click a waypoint to set the guide’s destination. Hover over a pin for its location and deed.
- **Route Guide.** Click the blue icon next to the minimap. Keep the helper open and LOTRO in the foreground. Leave north at the top of the minimap and keep the coordinates and character marker visible for automatic position readings.
- **Slayer progress.** Add the deed to the tracker in LOTRO’s Deed Log and leave the count visible. Use **Count** to enter a manual total. A pin shared by normal and advanced deeds stays available until the linked deeds are complete.
- **Options.** Set the destination radius and position age. Toggle automatic readings, the diagnostic display, hunting areas, visited points or the windows you want to keep open. The data-feed option requires a compatible local source.

[Filters](docs/screenshots/filters.png) · [Route map](docs/screenshots/route-map.png) · [Route Guide](docs/screenshots/route-guide.png) · [Minimap shortcut](docs/screenshots/minimap-shortcut.png) · [Options](docs/screenshots/options.png) · [Installer](docs/screenshots/installer.png)

## Commands

| Command | What it does |
| --- | --- |
| `/deeds` or `/deeds diario` | Open the journal |
| `/deeds rotas` | Show deeds with routes |
| `/deeds guia` or `/deeds seta` | Open the Route Guide |
| `/deeds resumo` | Open the map summary |
| `/deeds mapa` | Open the area map |
| `/deeds mapa rota` | Open the selected deed’s route |
| `/deeds opcoes` | Open options |
| `/deeds fechar` | Close plugin windows |
| `/deeds en` or `/deeds pt` | Set the language for the next load |
| `/deeds help` | Show the quick command list |

You can also use `/dn`, `/deednav`, `/deedsnavigator` or `/pf` in place of `/deeds`.

## Project and feedback

- [English player guide (PDF)](docs/player-guide-en.pdf) and [Guia do jogador PT-BR (PDF)](docs/guia-do-jogador-pt-br.pdf) have a visual walkthrough. The screenshots show the PT-BR interface in both guides.
- [Build the Windows installer](docs/build-windows.md) from the source in this repository.
- [Share feedback or report an issue](https://github.com/esantosdata/Deeds-Navigator---LOTRO-PLUGIN/issues). Include the version and the steps to reproduce the issue.

Project by **Hyperz**. Route code is based on **Pathfinder** by mennigju under the [MIT license](LICENSE). [LOTRO Companion](https://github.com/LotroCompanion/lotro-companion) is a separate project, and the installer carries its upstream notices. LOTRO artwork and game data belong to their respective rights holders.
