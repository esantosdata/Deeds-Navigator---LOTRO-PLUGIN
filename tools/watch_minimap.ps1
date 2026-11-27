#Requires -Version 5.1
[CmdletBinding()]
param(
    [string] $GameRoot = 'C:\LOTRO',
    [string] $PluginData = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'The Lord of the Rings Online\PluginData'),
    [string] $Account,
    [string] $Photo,
    [string] $DeedName,
    [switch] $Tracker,
    [ValidateRange(0, 99999)]
    [int] $Goal = 0,
    [double[]] $Crop = @(0.80, 0.18, 0.20, 0.14),
    [ValidateRange(0, 1200)]
    [int] $SampleLimit = 0,
    [switch] $Background,
    [string] $EmbeddedOcr,
    [string] $HistoryBridge
)

$ErrorActionPreference = 'Stop'
if ($Background -and !$EmbeddedOcr) { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) }
if ($Crop.Count -ne 4 -or $Crop[0] -lt 0 -or $Crop[1] -lt 0 -or
    $Crop[2] -le 0 -or $Crop[3] -le 0 -or $Crop[0] + $Crop[2] -gt 1.00001 -or
    $Crop[1] + $Crop[3] -gt 1.00001) {
    throw 'Crop precisa conter esquerda, topo, largura e altura como frações da janela.'
}

$ocrLibrary = if ($EmbeddedOcr) { $EmbeddedOcr } else { Join-Path $PSScriptRoot 'hud_ocr.ps1' }
if ($EmbeddedOcr) { . ([scriptblock]::Create($ocrLibrary)) } else { . $ocrLibrary }

$coordinatePattern = [regex]::new(
    '(?<![\d.,])(?<lat>\d{1,3}[.,][\dO]{1,2})\s*(?<ns>[NS])\s*[,;]?\s*(?<lon>\d{1,3}[.,][\dO]{1,2})\s*(?<ew>[EWLO])(?![A-Z])',
    [Text.RegularExpressions.RegexOptions]::IgnoreCase
)

function Get-MiniMapRect([int] $Width, [int] $Height) {
    $left = [int][Math]::Floor($Width * $Crop[0])
    $top = [int][Math]::Floor($Height * $Crop[1])
    $right = [Math]::Min($Width, [int][Math]::Ceiling($Width * ($Crop[0] + $Crop[2])))
    $bottom = [Math]::Min($Height, [int][Math]::Ceiling($Height * ($Crop[1] + $Crop[3])))
    return [Drawing.Rectangle]::new($left, $top, $right - $left, $bottom - $top)
}

function Get-CoordinateRect([Drawing.Rectangle] $Bounds, [double] $AnchorX, [double] $AnchorY) {
    $left = [int][Math]::Floor($AnchorX - 116)
    $top = [int][Math]::Floor($AnchorY - 35)
    return [Drawing.Rectangle]::Intersect($Bounds, [Drawing.Rectangle]::new($left, $top, 232, 62))
}

function Get-TrackerRect([int] $Width, [int] $Height) {
    # The game's tracker sits below the minimap on the right side of the HUD.
    $left = [int][Math]::Floor($Width * 0.72)
    $top = [int][Math]::Floor($Height * 0.24)
    $bottom = [int][Math]::Ceiling($Height * 0.92)
    return [Drawing.Rectangle]::new($left, $top, $Width - $left, [Math]::Min($Height, $bottom) - $top)
}

function Find-MiniMapCoordinates([Drawing.Bitmap] $Image, [object[]] $Lines) {
    $placePattern = "^[\p{L}][\p{L}\p{M}\p{N} .,'\u2019()\-]{1,90}$"
    $candidates = @(
        foreach ($line in $lines) {
            foreach ($found in $coordinatePattern.Matches($line.Text)) {
                $lat = [double]::Parse(($found.Groups['lat'].Value -replace 'o', '0').Replace(',', '.'), $invariant)
                $lon = [double]::Parse(($found.Groups['lon'].Value -replace 'o', '0').Replace(',', '.'), $invariant)
                if ($lat -gt 250 -or $lon -gt 250) { continue }
                if ($found.Groups['ns'].Value -eq 'S') { $lat = -$lat }
                if ($found.Groups['ew'].Value -in @('W', 'O')) { $lon = -$lon }
                $place = $lines | Where-Object {
                    $gap = $line.Top - $_.Top
                    $gap -ge 6 -and $gap -le 42 -and
                    [Math]::Abs($line.Center - $_.Center) -le 38 -and
                    $_.Text -match $placePattern
                } | Sort-Object -Property Top -Descending | Select-Object -First 1
                $placeName = $place.Text
                if (!$placeName) {
                    $prefix = $line.Text.Substring(0, $found.Index).Trim()
                    if ($prefix -match $placePattern) { $placeName = $prefix }
                }
                if (!$placeName -and $line.Top -ge 10) {
                    $left = [int][Math]::Floor([Math]::Max(0, $line.Center - 105))
                    $right = [int][Math]::Min($Image.Width, $left + 210)
                    $top = [int][Math]::Floor([Math]::Max(0, $line.Top - 36))
                    $bottom = [int][Math]::Floor($line.Top - 5)
                    $labelRect = [Drawing.Rectangle]::new($left, $top, $right - $left, $bottom - $top)
                    $label = $Image.Clone($labelRect, [Drawing.Imaging.PixelFormat]::Format32bppRgb)
                    try { $read = @(Read-GameText $label 7.0 | Where-Object Text -match $placePattern) }
                    finally { $label.Dispose() }
                    if ($read.Count -eq 1) { $placeName = $read[0].Text }
                }
                [pscustomobject]@{
                    Longitude = $lon; Latitude = $lat; Place = $placeName
                    AnchorX = $line.Center; AnchorY = $line.Top
                }
            }
        }
    )
    if ($candidates.Count -eq 1) { return $candidates[0] }
}

function Read-MiniMap([Drawing.Bitmap] $Image) {
    $coordinates = Find-MiniMapCoordinates $Image @(Read-GameText $Image)
    if ($null -ne $coordinates) { return $coordinates }
    $mask = [DeedsNavigatorTrackerText]::MakeMask($Image)
    try { Find-MiniMapCoordinates $mask @(Read-GameText $mask 4.0) }
    finally { $mask.Dispose() }
}

function Get-RadarRect([Drawing.Rectangle] $Bounds, [double] $AnchorX, [double] $AnchorY) {
    $left = [int][Math]::Floor($AnchorX - 210)
    $top = [int][Math]::Floor($AnchorY - 325)
    return [Drawing.Rectangle]::Intersect($Bounds, [Drawing.Rectangle]::new($left, $top, 420, 325))
}

function Read-Heading([Drawing.Bitmap] $Frame, [double] $AnchorX, [double] $AnchorY) {
    if (!('DeedsNavigatorMinimapHeading' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot 'minimap_heading.cs') -ReferencedAssemblies System.Drawing
    }
    return [DeedsNavigatorMinimapHeading]::Read($Frame, $AnchorX, $AnchorY)
}

if ($Photo) {
    $picture = [Drawing.Bitmap]::new((Get-Item -LiteralPath $Photo).FullName)
    try {
        if ($Tracker) {
            $region = Get-TrackerRect $picture.Width $picture.Height
            $part = $picture.Clone($region, [Drawing.Imaging.PixelFormat]::Format32bppRgb)
            try {
                $rows = @(Read-TrackerRows $part)
                if (!$DeedName -or $Goal -eq 0) {
                    ConvertTo-Json -InputObject $rows -Compress
                    return
                }
                $countFromPhoto = Read-TrackerCount $part @($DeedName) $Goal $rows
            } finally {
                $part.Dispose()
            }
        } elseif ($DeedName -and $Goal -gt 0) {
            $countFromPhoto = Read-DeedCount $picture @($DeedName) $Goal
        }
        if ($DeedName -and $Goal -gt 0) {
            if ($null -eq $countFromPhoto) { throw 'Não encontrei o contador da deed no print.' }
            [pscustomobject]@{ Count = $countFromPhoto; Goal = $Goal } | ConvertTo-Json -Compress
            return
        }
        $rectangle = Get-MiniMapRect $picture.Width $picture.Height
        $preview = $picture.Clone($rectangle, [Drawing.Imaging.PixelFormat]::Format32bppRgb)
        try { $coordinates = Read-MiniMap $preview } finally { $preview.Dispose() }
        if ($null -eq $coordinates) { throw 'Não encontrei um par de coordenadas no recorte do minimapa.' }
        $anchorX = $rectangle.X + $coordinates.AnchorX
        $anchorY = $rectangle.Y + $coordinates.AnchorY
        $heading = Read-Heading $picture $anchorX $anchorY
    } finally { $picture.Dispose() }
    [pscustomobject]@{
        Longitude = $coordinates.Longitude; Latitude = $coordinates.Latitude
        Place = $coordinates.Place; Heading = $heading
    } | ConvertTo-Json -Compress
    return
}

if (!('DeedsNavigatorForeground' -as [type])) {
    Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Runtime.InteropServices;

public static class DeedsNavigatorForeground
{
    [StructLayout(LayoutKind.Sequential)]
    private struct NativeRect
    {
        public int Left, Top, Right, Bottom;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct NativePoint
    {
        public int X, Y;
    }

    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    private static extern bool GetClientRect(IntPtr window, out NativeRect bounds);

    [DllImport("user32.dll")]
    private static extern bool ClientToScreen(IntPtr window, ref NativePoint point);

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr window, out int processId);

    [DllImport("user32.dll")]
    private static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);

    [DllImport("user32.dll")]
    private static extern bool GetCursorPos(out NativePoint point);

    public static Point CursorPosition()
    {
        NativePoint point;
        if (!GetCursorPos(out point)) return new Point(Int32.MinValue, Int32.MinValue);
        return new Point(point.X, point.Y);
    }

    public static int ClientBounds(out Rectangle bounds)
    {
        bounds = Rectangle.Empty;
        SetThreadDpiAwarenessContext(new IntPtr(-4));
        IntPtr window = GetForegroundWindow();
        NativeRect size;
        var origin = new NativePoint();
        if (window == IntPtr.Zero || !GetClientRect(window, out size) ||
            !ClientToScreen(window, ref origin) || size.Right <= 0 || size.Bottom <= 0)
        {
            return 0;
        }
        int processId;
        GetWindowThreadProcessId(window, out processId);
        bounds = new Rectangle(origin.X, origin.Y, size.Right, size.Bottom);
        return processId;
    }
}
'@
}

function Get-DeedTarget([string] $Path) {
    if (![IO.File]::Exists($Path)) { return }
    try {
        $content = [IO.File]::ReadAllText($Path, [Text.UTF8Encoding]::new($false, $true))
    } catch [Text.DecoderFallbackException] {
        $content = [IO.File]::ReadAllText($Path, [Text.Encoding]::GetEncoding(1252))
    } catch [IO.IOException] {
        return
    }
    $target = @{}
    $fields = '(?m)(?:^|[{,])\s*\["(?<key>deed|goal|token|namePt|nameEn|trackerSession|trackerFrames|counterRequest)"\]\s*=\s*"(?<value>(?:\\.|[^"\\])*)"'
    foreach ($field in [regex]::Matches($content, $fields)) {
        $target[$field.Groups['key'].Value] = $field.Groups['value'].Value.Replace('\"', '"').Replace('\\', '\')
    }
    $validSession = $target.trackerSession -cmatch '^tracker:[0-9]{1,20}$'
    $validDeed = $target.deed -cmatch '^[0-9A-F]{8}$' -and $target.goal -match '^[1-9]\d{0,4}$' -and
        $target.token -match '^[a-zA-Z0-9:._-]{1,80}$'
    if ($validSession -or $validDeed) {
        return [pscustomobject]@{
            Session = $(if ($validSession) { $target.trackerSession })
            Deed = $(if ($validDeed) { $target.deed })
            Goal = $(if ($validDeed) { [int] $target.goal })
            Token = $(if ($validDeed) { $target.token })
            Names = @($target.namePt, $target.nameEn) | Where-Object { $_ }
            UsesFrameIds = $target.trackerFrames -eq '1'
            CounterRequest = $(if ($target.counterRequest -match '^\d{1,20}$') { $target.counterRequest })
        }
    }
}

function Get-TooltipRect([Drawing.Rectangle] $GameBounds, [Drawing.Point] $Cursor) {
    # The popup can extend below the cursor, including the final count line.
    $nearCursor = [Drawing.Rectangle]::new($Cursor.X - 400, $Cursor.Y - 240, 800, 510)
    return [Drawing.Rectangle]::Intersect($GameBounds, $nearCursor)
}

function Get-GameFrame([Drawing.Rectangle] $Rectangle, [Drawing.Rectangle] $GameBounds, [int] $GameProcessId) {
    $confirmed = [Drawing.Rectangle]::Empty
    if ([DeedsNavigatorForeground]::ClientBounds([ref]$confirmed) -ne $GameProcessId -or
        !$confirmed.Equals($GameBounds) -or $Rectangle.IsEmpty) { return }

    $frame = [Drawing.Bitmap]::new($Rectangle.Width, $Rectangle.Height)
    try {
        $drawing = [Drawing.Graphics]::FromImage($frame)
        try { $drawing.CopyFromScreen($Rectangle.X, $Rectangle.Y, 0, 0, $Rectangle.Size) }
        finally { $drawing.Dispose() }
        if ([DeedsNavigatorForeground]::ClientBounds([ref]$confirmed) -eq $GameProcessId -and $confirmed.Equals($GameBounds)) {
            return $frame
        }
    } catch [ComponentModel.Win32Exception] {
        # The foreground window can change between samples.
    }
    $frame.Dispose()
}

function Read-MiniMapCapture([Drawing.Rectangle] $Rectangle, [Drawing.Rectangle] $Bounds, [int] $GameProcessId) {
    $frame = Get-GameFrame $Rectangle $Bounds $GameProcessId
    if (!$frame) { return }
    try {
        [pscustomobject]@{ Rectangle = $Rectangle; Coordinates = $(Read-MiniMap $frame) }
    } finally {
        $frame.Dispose()
    }
}

function Start-CounterRead($Runspace, $Target, [Drawing.Bitmap] $Image, [Drawing.Bitmap] $Tooltip, [long] $Frame,
    [string] $Library, [bool] $LibraryIsText) {
    $reader = [PowerShell]::Create()
    try {
        $reader.Runspace = $Runspace
        [void]$reader.AddScript(@'
param([string] $Library, $Target, $Image, $Tooltip, [bool] $LibraryIsText)
$ErrorActionPreference = 'Stop'
if (!(Get-Command Read-TrackerFrame -ErrorAction SilentlyContinue)) {
    if ($LibraryIsText) { . ([scriptblock]::Create($Library)) } else { . $Library }
}
Read-TrackerFrame $Image $Tooltip $Target
'@, $false).AddArgument($Library).AddArgument($Target).AddArgument($Image).AddArgument($Tooltip).AddArgument($LibraryIsText)
        $invocation = $reader.BeginInvoke()
        return @{
            Worker = $reader; Invocation = $invocation; Target = $Target
            Image = $Image; Tooltip = $Tooltip; Frame = $Frame
        }
    } catch {
        $reader.Dispose()
        if ($Image) { $Image.Dispose() }
        if ($Tooltip) { $Tooltip.Dispose() }
        throw
    }
}

function Close-CounterRead($Job) {
    try { $Job.Worker.Dispose() }
    finally {
        if ($Job.Image) { $Job.Image.Dispose() }
        if ($Job.Tooltip) { $Job.Tooltip.Dispose() }
    }
}

function Start-HistorySync([string] $GamePluginData, [bool] $GameRunning) {
    if ($HistoryBridge) {
        return [DeedsNavigatorInstalled]::StartHistory($HistoryBridge, $GameRunning)
    }
    $source = Join-Path (Split-Path -Parent $PSScriptRoot) 'companion-data\characters'
    if (!(Test-Path -LiteralPath $source -PathType Container)) {
        $source = Join-Path ([Environment]::GetFolderPath('UserProfile')) '.lotrocompanion\data\characters'
    }
    $launcher = Get-Command py.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$launcher -or !(Test-Path -LiteralPath $source -PathType Container)) { return }
    $importer = Join-Path $PSScriptRoot 'import_companion.py'
    $arguments = '-3 -X utf8 "{0}" --automatic --companion "{1}" --plugin-data "{2}"' -f
        $importer, $source, $GamePluginData
    try {
        Start-Process -FilePath $launcher.Source -ArgumentList $arguments -WindowStyle Hidden -PassThru
    } catch [ComponentModel.Win32Exception] {
        # A later sync can pick up an installation that was unavailable at logon.
    }
}

function Get-PositionAccount([string] $Root, [string] $RequestedAccount, $Game) {
    $profiles = @(
        Get-ChildItem -LiteralPath $Root -Directory -ErrorAction SilentlyContinue | Where-Object {
            (!$RequestedAccount -or $_.Name -eq $RequestedAccount) -and
            (Test-Path -LiteralPath (Join-Path $_.FullName 'AllServers') -PathType Container)
        }
    )
    if ($profiles.Count -eq 1) { return $profiles[0].FullName }
    if (!$Game -or $profiles.Count -eq 0) { return }
    $started = $Game.StartTime.ToUniversalTime().AddSeconds(-2)
    $latestTarget = $profiles | ForEach-Object {
        Get-Item -LiteralPath (Join-Path $_.FullName 'AllServers\DeedsNavigatorTarget.plugindata') -ErrorAction SilentlyContinue
    } | Where-Object LastWriteTimeUtc -ge $started | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
    if ($latestTarget) { return $latestTarget.Directory.Parent.FullName }
}

$gameExe = (Get-Item -LiteralPath (Join-Path $GameRoot 'x64\lotroclient64.exe')).FullName
$mutex = [Threading.Mutex]::new($false, 'Local\DeedsNavigatorPosition')
$locked = $false
$stop = $null
$snapshotFile = $null
$positionAccount = $null
$targetPath = $null
$historyWorker = $null
$counterRunspace = $null
$counterJob = $null

try {
    try { $locked = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $locked = $true }
    if (!$locked) { throw 'O auxiliar de posição já está em execução.' }
    if (!('DeedsNavigatorSnapshotFile' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot 'snapshot_file.cs')
    }
    if ($Background) {
        $stop = [Threading.EventWaitHandle]::OpenExisting('Local\DeedsNavigatorPositionStop')
    } else {
        Write-Host 'DeedsNavigator | Leitura do minimapa e do rastreador. Use Ctrl+C para encerrar.'
    }

    $lastMessage = ''
    $sample = 0
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $nextTracker = 0
    $lastCounterRequest = $null
    $lastCounterStart = -1000
    $lastCounterTarget = $null
    $lastCounter = $null
    $lastCounterSent = 0
    $radarAnchor = $null
    $nextWideScan = 0
    $gameWasRunning = $null
    $historyDue = $false
    $nextHistory = 0
    $nextHistoryCheck = 0
    while ($SampleLimit -eq 0 -or $sample -lt $SampleLimit) {
        $sample++
        $start = $clock.ElapsedMilliseconds
        $period = 800
        if ($start -ge $nextHistoryCheck) {
            $nextHistoryCheck = $start + 1000
            $gameClients = @(Get-Process -Name lotroclient64 -ErrorAction SilentlyContinue | Where-Object Path -eq $gameExe)
            $gameRunning = $gameClients.Count -gt 0
            $selectedAccount = if ($gameClients.Count -eq 1) { Get-PositionAccount $PluginData $Account $gameClients[0] }
            if ($selectedAccount -ne $positionAccount) {
                if ($snapshotFile) { $snapshotFile.Dispose() }
                if ($counterJob) { Close-CounterRead $counterJob }
                $snapshotFile = $null
                $counterJob = $null
                $lastCounter = $null
                $lastCounterTarget = $null
                $radarAnchor = $null
                $positionAccount = $selectedAccount
                if ($positionAccount) {
                    $targetPath = Join-Path $positionAccount 'AllServers\DeedsNavigatorTarget.plugindata'
                    $destination = Join-Path $positionAccount 'AllServers\DeedsNavigatorPosition.plugindata'
                    $snapshotFile = [DeedsNavigatorSnapshotFile]::new($destination)
                }
            }
            if ($null -eq $gameWasRunning -or $gameRunning -ne $gameWasRunning -or
                ($gameRunning -and $start -ge $nextHistory)) {
                $historyDue = $true
            }
            $gameWasRunning = $gameRunning
            if ($historyDue -and (!$historyWorker -or $historyWorker.HasExited)) {
                if ($historyWorker) { $historyWorker.Dispose() }
                $historyWorker = Start-HistorySync $PluginData $gameRunning
                $historyDue = $false
                $nextHistory = $start + 60000
            }
        }
        $bounds = [Drawing.Rectangle]::Empty
        $gameProcessId = [DeedsNavigatorForeground]::ClientBounds([ref]$bounds)
        $game = if ($gameProcessId -gt 0) { Get-Process -Id $gameProcessId -ErrorAction SilentlyContinue }
        $message = 'Aguardando o LOTRO em primeiro plano.'
        if ($game -and $game.Path -eq $gameExe -and !$snapshotFile) {
            $message = 'Aguardando um perfil do LOTRO com Deeds Navigator ativo.'
        }
        if ($snapshotFile -and $game -and $game.Path -eq $gameExe) {
            $period = 200
            if ($radarAnchor -and ($radarAnchor.ProcessId -ne $gameProcessId -or
                $radarAnchor.Width -ne $bounds.Width -or $radarAnchor.Height -ne $bounds.Height)) {
                $radarAnchor = $null
            }
            $capture = $null
            if ($radarAnchor) {
                $focused = Get-CoordinateRect $bounds ($bounds.X + $radarAnchor.X) ($bounds.Y + $radarAnchor.Y)
                $capture = Read-MiniMapCapture $focused $bounds $gameProcessId
            }
            if (!$capture.Coordinates -and (!$radarAnchor -or $start -ge $nextWideScan)) {
                $nextWideScan = $start + 1400
                $region = Get-MiniMapRect $bounds.Width $bounds.Height
                $rectangle = [Drawing.Rectangle]::new($bounds.X + $region.X, $bounds.Y + $region.Y, $region.Width, $region.Height)
                $capture = Read-MiniMapCapture $rectangle $bounds $gameProcessId
            }
            $coordinates = $capture.Coordinates
            $message = 'Aguardando coordenadas legíveis sob o minimapa.'
            $heading = $null
            if ($coordinates) {
                $radarAnchor = @{
                    ProcessId = $gameProcessId; Width = $bounds.Width; Height = $bounds.Height
                    X = $capture.Rectangle.X - $bounds.X + $coordinates.AnchorX
                    Y = $capture.Rectangle.Y - $bounds.Y + $coordinates.AnchorY
                }
            }
            # Keep reading a visible compass during a brief text recognition miss.
            # A heading-only sample does not replace the last coordinates.
            if ($capture -and $radarAnchor) {
                $anchorX = $bounds.X + $radarAnchor.X
                $anchorY = $bounds.Y + $radarAnchor.Y
                $radar = Get-RadarRect $bounds $anchorX $anchorY
                $compassFrame = Get-GameFrame $radar $bounds $gameProcessId
                if ($compassFrame) {
                    try { $heading = Read-Heading $compassFrame ($anchorX - $radar.X) ($anchorY - $radar.Y) }
                    finally { $compassFrame.Dispose() }
                }
            }
            $target = Get-DeedTarget $targetPath
            if ($target -and !$target.UsesFrameIds) { $period = 350 }
            if ($counterJob -and $counterJob.Invocation.IsCompleted) {
                try {
                    $reads = $counterJob.Worker.EndInvoke($counterJob.Invocation)
                    $lastCounter = if ($reads.Count -eq 1) {
                        @{ Reading = $reads[0]; Target = $counterJob.Target; Frame = $counterJob.Frame }
                    }
                } catch {
                    $lastCounter = $null
                } finally {
                    Close-CounterRead $counterJob
                    $counterJob = $null
                }
            }
            $promptRead = $target.CounterRequest -ne $lastCounterRequest -and $start -ge ($lastCounterStart + 350)
            if ($target -and !$counterJob -and ($target.Session -ne $lastCounterTarget.Session -or
                $target.Token -ne $lastCounterTarget.Token -or $promptRead -or $start -ge $nextTracker)) {
                $lastCounterTarget = $target
                $lastCounterRequest = $target.CounterRequest
                $lastCounterStart = $start
                $nextTracker = $start + 850
                $region = Get-TrackerRect $bounds.Width $bounds.Height
                $right = [Drawing.Rectangle]::new($bounds.X + $region.X, $bounds.Y + $region.Y, $region.Width, $region.Height)
                $trackerFrame = Get-GameFrame $right $bounds $gameProcessId
                $tooltip = $null
                if ($target.Deed) {
                    $cursor = [DeedsNavigatorForeground]::CursorPosition()
                    if ($bounds.Contains($cursor)) {
                        $tooltipRect = Get-TooltipRect $bounds $cursor
                        $tooltip = Get-GameFrame $tooltipRect $bounds $gameProcessId
                    }
                }
                if ($trackerFrame -or $tooltip) {
                    if (!$counterRunspace) {
                        $counterRunspace = [runspacefactory]::CreateRunspace()
                        $counterRunspace.ThreadOptions = 'ReuseThread'
                        $counterRunspace.Open()
                    }
                    $frameNumber = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
                    $counterJob = Start-CounterRead $counterRunspace $target $trackerFrame $tooltip $frameNumber $ocrLibrary ([bool]$EmbeddedOcr)
                }
            }
            if ($capture) {
                $lon = if ($coordinates) { $coordinates.Longitude.ToString($invariant) } else { '' }
                $lat = if ($coordinates) { $coordinates.Latitude.ToString($invariant) } else { '' }
                $sequence = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
                $content = 'return {{ ["version"] = "1", ["sequence"] = "{0}", ["lon"] = "{1}", ["lat"] = "{2}"' -f $sequence, $lon, $lat
                if ($coordinates -and $coordinates.Place) {
                    $content += ', ["place"] = "{0}"' -f $coordinates.Place
                }
                if ($null -ne $heading) {
                    $content += ', ["heading"] = "{0}"' -f $heading.ToString('F1', $invariant)
                }
                if ($target.Deed) {
                    $content += ', ["deed"] = "{0}", ["goal"] = "{1}", ["token"] = "{2}"' -f $target.Deed, $target.Goal, $target.Token
                }
                $canSend = $lastCounter -and ($target.UsesFrameIds -or $lastCounter.Frame -ne $lastCounterSent)
                $hasRows = $canSend -and $target.Session -and $target.Session -eq $lastCounter.Target.Session -and
                    $null -ne $lastCounter.Reading.Rows
                $hasKills = $canSend -and $target.Token -and $target.Token -eq $lastCounter.Target.Token -and
                    $null -ne $lastCounter.Reading.Kills
                if ($hasRows -or $hasKills) {
                    # Keep the most recent OCR result available between navigation frames.
                    # Its separate frame number lets Lua count the scan only once.
                    $content += ', ["trackerFrame"] = "{0}"' -f $lastCounter.Frame
                }
                if ($hasRows) {
                    $content += ', ["trackerSession"] = "{0}", ["tracker"] = {{ {1} }}' -f
                        $target.Session, $lastCounter.Reading.RowsLua
                }
                if ($hasKills) {
                    $content += ', ["kills"] = "{0}", ["source"] = "{1}"' -f
                        $lastCounter.Reading.Kills, $lastCounter.Reading.Source
                }
                if ($snapshotFile.TryPublish($content + ' }')) {
                    if ($coordinates) { $message = "Minimapa $lat, $lon" }
                    if ($hasRows -or $hasKills) { $lastCounterSent = $lastCounter.Frame }
                    if ($null -ne $heading) { $message += " | orientação $([Math]::Round($heading))°" }
                    if ($hasKills) { $message = "Deed $($lastCounter.Reading.Kills)/$($target.Goal) | $message" }
                    elseif ($hasRows -and $lastCounter.Reading.Rows.Count -gt 0) {
                        $message = "Rastreador: $($lastCounter.Reading.Rows.Count) contagem(ns) | $message"
                    }
                } else {
                    $message = 'O jogo está lendo os dados. Nova tentativa na próxima amostra.'
                }
            }
        }
        if (!$Background -and $message -ne $lastMessage) {
            Write-Host $message
            $lastMessage = $message
        }
        $pause = [int][Math]::Max(65, $period - ($clock.ElapsedMilliseconds - $start))
        if ($stop) {
            if ($stop.WaitOne($pause)) { break }
        } else {
            Start-Sleep -Milliseconds $pause
        }
    }
} finally {
    if ($snapshotFile) { $snapshotFile.Dispose() }
    if ($counterJob) { Close-CounterRead $counterJob }
    if ($counterRunspace) { $counterRunspace.Dispose() }
    if ($historyWorker) { $historyWorker.Dispose() }
    if ($stop) { $stop.Dispose() }
    if ($locked) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
