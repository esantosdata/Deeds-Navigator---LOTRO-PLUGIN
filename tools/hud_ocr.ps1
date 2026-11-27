# Windows OCR shared by the minimap reader and the separate tracker reader.

Add-Type -AssemblyName System.Drawing, System.Runtime.WindowsRuntime
$ocrEngineType = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType=WindowsRuntime]
$ocrResultType = [Windows.Media.Ocr.OcrResult, Windows.Foundation, ContentType=WindowsRuntime]
$decoderType = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Foundation, ContentType=WindowsRuntime]
$bitmapType = [Windows.Graphics.Imaging.SoftwareBitmap, Windows.Foundation, ContentType=WindowsRuntime]
$pixelFormat = [Windows.Graphics.Imaging.BitmapPixelFormat, Windows.Foundation, ContentType=WindowsRuntime]
$alphaMode = [Windows.Graphics.Imaging.BitmapAlphaMode, Windows.Foundation, ContentType=WindowsRuntime]
$ocr = $ocrEngineType::TryCreateFromUserProfileLanguages()
if ($null -eq $ocr) { throw 'O reconhecimento de texto do Windows precisa de um idioma de OCR instalado.' }

$asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() |
    Where-Object {
        $_.Name -eq 'AsTask' -and $_.IsGenericMethod -and
        $_.GetParameters().Count -eq 1 -and
        $_.GetParameters()[0].ParameterType.Name.StartsWith('IAsyncOperation') -and
        $_.GetGenericArguments().Count -eq 1
    } | Select-Object -First 1
if ($null -eq $asTask) { throw 'O Windows não forneceu a conversão das operações de OCR.' }
$decodeTask = $asTask.MakeGenericMethod($decoderType)
$bitmapTask = $asTask.MakeGenericMethod($bitmapType)
$recognizeTask = $asTask.MakeGenericMethod($ocrResultType)
$invariant = [Globalization.CultureInfo]::InvariantCulture

$countPattern = [regex]::new('\(\s*(\d(?:[ _]?\d){0,4})\s*/\s*(\d(?:[ _]?\d){0,4})\s*\)')
if (!('DeedsNavigatorTrackerText' -as [type])) {
    Add-Type -Path (Join-Path $PSScriptRoot 'tracker_text.cs') -ReferencedAssemblies System.Drawing
}

function Read-GameText([Drawing.Bitmap] $Image, [double] $Zoom = 3.0) {
    # Enlarge small in-game text before relying on the Windows OCR engine.
    $scale = [Math]::Min($Zoom, $ocrEngineType::MaxImageDimension / [Math]::Max($Image.Width, $Image.Height))
    $width = [int] [Math]::Max(1, [Math]::Round($Image.Width * $scale))
    $height = [int] [Math]::Max(1, [Math]::Round($Image.Height * $scale))
    $enlarged = [Drawing.Bitmap]::new($width, $height)
    $stream = [IO.MemoryStream]::new()
    $randomAccess = $null
    $softwareBitmap = $null
    try {
        $drawing = [Drawing.Graphics]::FromImage($enlarged)
        try {
            $drawing.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $drawing.DrawImage($Image, 0, 0, $enlarged.Width, $enlarged.Height)
        } finally { $drawing.Dispose() }
        $enlarged.Save($stream, [Drawing.Imaging.ImageFormat]::Bmp)
        $stream.Position = 0
        $randomAccess = [IO.WindowsRuntimeStreamExtensions]::AsRandomAccessStream($stream)
        $decoder = $decodeTask.Invoke($null, @($decoderType::CreateAsync($randomAccess))).GetAwaiter().GetResult()
        $reading = $decoder.GetSoftwareBitmapAsync($pixelFormat::Bgra8, $alphaMode::Ignore)
        $softwareBitmap = $bitmapTask.Invoke($null, @($reading)).GetAwaiter().GetResult()
        $result = $recognizeTask.Invoke($null, @($ocr.RecognizeAsync($softwareBitmap))).GetAwaiter().GetResult()
        $scaleX = $enlarged.Width / $Image.Width
        $scaleY = $enlarged.Height / $Image.Height
        foreach ($line in $result.Lines) {
            $left = [double]::PositiveInfinity
            $top = [double]::PositiveInfinity
            $right = 0.0
            foreach ($word in $line.Words) {
                $left = [Math]::Min($left, $word.BoundingRect.X)
                $top = [Math]::Min($top, $word.BoundingRect.Y)
                $right = [Math]::Max($right, $word.BoundingRect.X + $word.BoundingRect.Width)
            }
            if (![double]::IsInfinity($left)) {
                [pscustomobject]@{
                    Text = $line.Text; Left = $left / $scaleX; Top = $top / $scaleY
                    Center = ($left + $right) / (2 * $scaleX)
                }
            }
        }
    } finally {
        if ($softwareBitmap -is [IDisposable]) { $softwareBitmap.Dispose() }
        if ($randomAccess -is [IDisposable]) { $randomAccess.Dispose() }
        $stream.Dispose()
        $enlarged.Dispose()
    }
}

function Normalize-DeedName([string] $Name) {
    $folded = [regex]::Replace($Name.Normalize([Text.NormalizationForm]::FormD), '\p{Mn}', '')
    return [regex]::Replace($folded.ToLowerInvariant(), '[^a-z0-9]', '')
}

function Test-DeedTitle([string] $Actual, [string] $Expected) {
    if ($Actual -eq $Expected) { return $true }
    if ($Expected.Length -lt 15 -or [Math]::Abs($Actual.Length - $Expected.Length) -gt 1) { return $false }

    $shortText = $Actual
    $longText = $Expected
    if ($Actual.Length -gt $Expected.Length) {
        $shortText = $Expected
        $longText = $Actual
    }
    $offset = 0
    while ($offset -lt $shortText.Length -and $shortText[$offset] -eq $longText[$offset]) {
        $offset++
    }
    if ($longText.Length -eq $shortText.Length) {
        return $longText.Substring($offset + 1) -eq $shortText.Substring($offset + 1)
    }
    return $longText.Substring($offset + 1) -eq $shortText.Substring($offset)
}

function Find-CounterRows([object[]] $Lines, [int] $MaximumGap) {
    foreach ($countLine in $Lines) {
        foreach ($match in $countPattern.Matches($countLine.Text)) {
            $done = [int] ($match.Groups[1].Value -replace '[ _]', '')
            $needed = [int] ($match.Groups[2].Value -replace '[ _]', '')
            if ($needed -eq 0 -or $done -gt $needed) { continue }

            # OCR can interleave text from nearby windows. Match rows by position.
            $above = @($Lines | Where-Object {
                $height = $countLine.Top - $_.Top
                $height -gt 3 -and $height -lt $MaximumGap -and [Math]::Abs($countLine.Left - $_.Left) -lt 28
            } | Sort-Object Top)
            $names = @(
                for ($i = $above.Count - 1; $i -ge 0; $i--) {
                    $name = Normalize-DeedName $above[$i].Text
                    if ($name.Length -gt 4 -and $name.Length -le 120) { $name }
                    if ($i -gt 0 -and $above[$i].Top - $above[$i-1].Top -lt 19) {
                        $wrapped = (Normalize-DeedName $above[$i-1].Text) + $name
                        if ($wrapped.Length -gt 4 -and $wrapped.Length -le 120) { $wrapped }
                    }
                }
            )
            if ($names.Count -gt 0) {
                [pscustomobject]@{ Count = $done; Goal = $needed; Names = @($names | Select-Object -Unique) }
            }
        }
    }
}

function Find-DeedCount([object[]] $Rows, [string[]] $Names, [int] $Required) {
    $titles = @($Names | ForEach-Object { Normalize-DeedName $_ } | Where-Object Length -gt 4)
    $counts = @(foreach ($row in $Rows) {
        if ($row.Goal -ne $Required) { continue }
        foreach ($name in $row.Names) {
            foreach ($expected in $titles) {
                if (Test-DeedTitle $name $expected) { $row.Count }
            }
        }
    })
    $counts = @($counts | Sort-Object -Unique)
    if ($counts.Count -eq 1) { return [int] $counts[0] }
}

function Read-DeedCount([Drawing.Bitmap] $Image, [string[]] $Names, [int] $Required) {
    Find-DeedCount @(Find-CounterRows @(Read-GameText $Image) 110) $Names $Required
}

function Read-TrackerRows([Drawing.Bitmap] $Image) {
    $mask = [DeedsNavigatorTrackerText]::MakeMask($Image)
    try {
        Find-CounterRows @(Read-GameText $mask 4.0) 52
    } finally {
        $mask.Dispose()
    }
}

function Read-TrackerCount([Drawing.Bitmap] $Image, [string[]] $Names, [int] $Required, [object[]] $Rows) {
    $count = Find-DeedCount $Rows $Names $Required
    if ($null -ne $count) { return $count }
    # Preserve the raw OCR path for non-default text colours.
    Find-DeedCount @(Find-CounterRows @(Read-GameText $Image) 52) $Names $Required
}

function Format-TrackerRows([object[]] $Rows) {
    $index = 0
    $entries = @(foreach ($row in ($Rows | Select-Object -First 20)) {
        $index++
        '["{0}"] = {{ ["count"] = "{1}", ["goal"] = "{2}", ["names"] = "{3}" }}' -f
            $index, $row.Count, $row.Goal, (($row.Names | Select-Object -First 8) -join '|')
    })
    return $entries -join ', '
}

function Read-TrackerFrame([Drawing.Bitmap] $Image, [Drawing.Bitmap] $Tooltip, $Target) {
    $rows = $null
    $kills = $null
    $source = 'tracker'
    if ($Image) {
        $rows = @(Read-TrackerRows $Image)
        if ($Target.Deed) {
            $kills = Read-TrackerCount $Image $Target.Names $Target.Goal $rows
        }
    }
    if ($null -eq $kills -and $Tooltip -and $Target.Deed) {
        $kills = Read-DeedCount $Tooltip $Target.Names $Target.Goal
        $source = 'tooltip'
    }
    [pscustomobject]@{
        Rows = $rows
        RowsLua = $(if ($null -ne $rows) { Format-TrackerRows $rows })
        Kills = $kills
        Source = $source
    }
}
