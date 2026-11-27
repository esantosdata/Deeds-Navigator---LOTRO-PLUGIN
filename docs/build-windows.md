# Build the Windows installer

The installer build uses Python 3.14, Windows PowerShell 5.1 and the .NET Framework 64-bit C# compiler. The generated Lua data and assets are already in `plugin/DeedsNavigator/`, so building the installer does not require a game installation.

## Inputs

Download the two upstream ZIP files and leave them compressed at the paths below. The builder checks their SHA-256 values before compiling.

| Upstream archive | Place it here |
| --- | --- |
| [LOTRO Companion 24.12.0.50.2](https://sourceforge.net/projects/lotrocompanion/files/lotro-companion-24.12.0.50.2.zip/download) | `cache/companion/lotro-companion-24.12.0.50.2.zip` |
| [Python 3.14.10 Windows embeddable package (64-bit)](https://www.python.org/ftp/python/3.14.10/python-3.14.10-embed-amd64.zip) | `cache/installer/python-3.14.10-embed-amd64.zip` |

From the repository root, run this in PowerShell.

```powershell
py -3.14 -X utf8 -B tools/installer/build.py
```

The command writes `DeedsNavigator-Setup-0.3.7.exe` to the repository root. The helper uses the configured LOTRO data directory to deliver local position readings and import history exported by Companion.

The checksum on the download page identifies the published `DeedsNavigator.zip` archive. A local build produces a new executable.
