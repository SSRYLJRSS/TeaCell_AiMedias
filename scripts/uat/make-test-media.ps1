# Generates the standard S1..S5 UAT media pack into a gitignored directory
# (default: <repo>/.uat-media) and writes manifest.json (relative path, bytes,
# sha256, package + gaps). No network access, no system settings changed.
#
# What is generated deterministically with System.Drawing:
#   S1 30 JPG/PNG with Chinese/English/space names and cross-year timestamps
#   S2 JPG/PNG/GIF + no-EXIF screenshot; MP4/MOV/WEBP only if ffmpeg is available
#   S3 1000 small mixed files (stress pack)
#   S4 edge cases: truncated, zero-byte, fake-jpg text, read-only, emoji name,
#      255-char name (via \\?\ path), deep directory, no-extension file
#   S5 similar-image sets: resizes, compression variants, burst x5, shifted
#      frames, crop, horizontal flip, identical copies in two folders
#
# What cannot be produced by System.Drawing (recorded honestly under "gaps"):
#   HEIC/HEVC/AV1 encoded samples, GPS EXIF embedding, >20MB noise image unless
#   -IncludeHeavy, >200MB long video (provide local samples and drop them into S2).
# Windows PowerShell 5.1 / PowerShell 7+; ASCII-only script; run on Windows.
#
# Usage:
#   pwsh scripts/uat/make-test-media.ps1
#   pwsh scripts/uat/make-test-media.ps1 -Force -S3Count 1000
#   pwsh scripts/uat/make-test-media.ps1 -IncludeHeavy -FfmpegPath <ffmpeg.exe>

[CmdletBinding()]
param(
    [string]$OutputRoot = '',
    [string]$RepoRoot = '',
    [switch]$Force,
    [int]$S3Count = 1000,
    [switch]$IncludeHeavy,
    [string]$FfmpegPath = '',
    [int]$Seed = 20270102
)

. (Join-Path $PSScriptRoot 'common.ps1')
Assert-WindowsPlatform

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
if (-not $RepoRoot) { $RepoRoot = Get-RepoRoot }
if (-not $OutputRoot) { $OutputRoot = Join-Path $RepoRoot '.uat-media' }
$manifestPath = Join-Path $OutputRoot 'manifest.json'

function Save-BitmapFile {
    param(
        [Parameter(Mandatory=$true)]$Bitmap,
        [Parameter(Mandatory=$true)][string]$Path,
        [int]$Quality = 85
    )
    $ext = [System.IO.Path]::GetExtension($Path).ToLowerInvariant()
    switch ($ext) {
        '.jpg' {
            $codec = @([System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' })[0]
            $encParams = New-Object System.Drawing.Imaging.EncoderParameters(1)
            $encParams.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [int64]$Quality)
            try { $Bitmap.Save($Path, $codec, $encParams) } finally { $encParams.Dispose() }
        }
        '.jpeg' {
            $codec = @([System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' })[0]
            $encParams = New-Object System.Drawing.Imaging.EncoderParameters(1)
            $encParams.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [int64]$Quality)
            try { $Bitmap.Save($Path, $codec, $encParams) } finally { $encParams.Dispose() }
        }
        '.png' { $Bitmap.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png) }
        '.gif' { $Bitmap.Save($Path, [System.Drawing.Imaging.ImageFormat]::Gif) }
        default { throw "Unsupported generated extension: $ext" }
    }
}

function New-SeededImage {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [int]$Width = 480,
        [int]$Height = 320,
        [int]$ImageSeed = 1,
        [int]$Variant = 0,
        [int]$ShiftX = 0,
        [int]$Quality = 85
    )
    $bmp = New-Object System.Drawing.Bitmap($Width, $Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $c1 = [System.Drawing.Color]::FromArgb(255, (60 + (($ImageSeed * 37) % 160)), (80 + (($ImageSeed * 53) % 140)), (90 + (($ImageSeed * 17) % 150)))
        $c2 = [System.Drawing.Color]::FromArgb(255, (120 + (($ImageSeed * 29) % 130)), (40 + (($ImageSeed * 71) % 180)), (80 + (($ImageSeed * 43) % 160)))
        $rect = New-Object System.Drawing.Rectangle(0, 0, $Width, $Height)
        $grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect, $c1, $c2, 45)
        try { $g.FillRectangle($grad, $rect) } finally { $grad.Dispose() }
        for ($i = 0; $i -lt 14; $i++) {
            $rngSeed = [int]((([int64]$ImageSeed * 131) + ($i * 17) + ($Variant * 7)) % 2147483647)
            $r = New-Object System.Random($rngSeed)
            $w = $r.Next([Math]::Max(4, [int]($Width / 8)), [Math]::Max(8, [int]($Width / 2)))
            $h = $r.Next([Math]::Max(4, [int]($Height / 8)), [Math]::Max(8, [int]($Height / 2)))
            $x = $r.Next(0, [Math]::Max(1, $Width - $w)) + $ShiftX
            $y = $r.Next(0, [Math]::Max(1, $Height - $h))
            $col = [System.Drawing.Color]::FromArgb(140, $r.Next(0, 255), $r.Next(0, 255), $r.Next(0, 255))
            $brush = New-Object System.Drawing.SolidBrush($col)
            try { $g.FillEllipse($brush, $x, $y, $w, $h) } finally { $brush.Dispose() }
        }
        $fontSize = [float][Math]::Max(9, [int]($Width / 30))
        $font = New-Object System.Drawing.Font('Arial', $fontSize, [System.Drawing.FontStyle]::Bold)
        $textBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(230, 255, 255, 255))
        try { $g.DrawString(("UAT seed={0} v={1} {2}x{3}" -f $ImageSeed, $Variant, $Width, $Height), $font, $textBrush, 8, 8) } finally { $font.Dispose(); $textBrush.Dispose() }
    } finally {
        $g.Dispose()
    }
    try { Save-BitmapFile -Bitmap $bmp -Path $Path -Quality $Quality } finally { $bmp.Dispose() }
}

function New-NoiseJpeg {
    param([Parameter(Mandatory=$true)][string]$Path, [int]$Width = 8000, [int]$Height = 6000)
    $bmp = New-Object System.Drawing.Bitmap($Width, $Height, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    try {
        $rect = New-Object System.Drawing.Rectangle(0, 0, $Width, $Height)
        $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::WriteOnly, $bmp.PixelFormat)
        try {
            $bytes = New-Object byte[] ($data.Stride * $Height)
            $rng = New-Object System.Random(424242)
            $rng.NextBytes($bytes)
            [System.Runtime.InteropServices.Marshal]::Copy($bytes, 0, $data.Scan0, $bytes.Length)
        } finally {
            $bmp.UnlockBits($data)
        }
        Save-BitmapFile -Bitmap $bmp -Path $Path -Quality 100
    } finally {
        $bmp.Dispose()
    }
}

function Resize-ImageFile {
    param([string]$Source, [string]$Dest, [int]$Width, [int]$Height, [int]$Quality = 90)
    $src = [System.Drawing.Image]::FromFile($Source)
    $bmp = New-Object System.Drawing.Bitmap($Width, $Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.DrawImage($src, 0, 0, $Width, $Height)
    } finally {
        $g.Dispose()
    }
    try { Save-BitmapFile -Bitmap $bmp -Path $Dest -Quality $Quality } finally { $bmp.Dispose(); $src.Dispose() }
}

function Crop-ImageFile {
    param([string]$Source, [string]$Dest, [int]$X, [int]$Y, [int]$Width, [int]$Height)
    $src = [System.Drawing.Image]::FromFile($Source)
    $bmp = New-Object System.Drawing.Bitmap($Width, $Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try { $g.DrawImage($src, (New-Object System.Drawing.Rectangle(0, 0, $Width, $Height)), (New-Object System.Drawing.Rectangle($X, $Y, $Width, $Height)), [System.Drawing.GraphicsUnit]::Pixel) }
    finally { $g.Dispose() }
    try { Save-BitmapFile -Bitmap $bmp -Path $Dest -Quality 92 } finally { $bmp.Dispose(); $src.Dispose() }
}

function Flip-ImageFile {
    param([string]$Source, [string]$Dest)
    $src = [System.Drawing.Image]::FromFile($Source)
    try {
        $clone = New-Object System.Drawing.Bitmap($src)
        $clone.RotateFlip([System.Drawing.RotateFlipType]::RotateNoneFlipX)
        try { Save-BitmapFile -Bitmap $clone -Path $Dest -Quality 92 } finally { $clone.Dispose() }
    } finally {
        $src.Dispose()
    }
}

function Get-PackageEntry {
    param([string]$PackageDir, [string]$Root)
    $files = New-Object 'System.Collections.Generic.List[object]'
    $total = [int64]0
    if (Test-Path -LiteralPath $PackageDir) {
        $rootFull = (Resolve-Path -LiteralPath $Root).Path.TrimEnd('\')
        foreach ($file in @(Get-ChildItem -LiteralPath $PackageDir -Recurse -Force -File -ErrorAction SilentlyContinue | Sort-Object FullName)) {
            $total += $file.Length
            $files.Add([ordered]@{
                path   = $file.FullName.Substring($rootFull.Length).TrimStart('\').Replace('\', '/')
                bytes  = [int64]$file.Length
                sha256 = (Get-FileSha256 -Path $file.FullName)
            })
        }
    }
    return [ordered]@{ dir = (Split-Path -Leaf $PackageDir); fileCount = $files.Count; totalBytes = $total; files = $files }
}

try {
    if ($Force -and (Test-Path -LiteralPath $OutputRoot)) {
        $resolvedOutput = (Resolve-Path -LiteralPath $OutputRoot).Path.TrimEnd('\')
        $resolvedRepo = (Resolve-Path -LiteralPath $RepoRoot).Path.TrimEnd('\')
        if ($resolvedOutput -ieq $resolvedRepo) { throw "Refusing to clear RepoRoot as OutputRoot: $OutputRoot" }
        foreach ($sub in @('S1', 'S2', 'S3', 'S4', 'S5')) {
            $subPath = Join-Path $resolvedOutput $sub
            if (Test-Path -LiteralPath $subPath) {
                # Clear read-only flags from earlier S4 runs before deleting.
                Get-ChildItem -LiteralPath $subPath -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
                    try { if ($_.Attributes -band [System.IO.FileAttributes]::ReadOnly) { $_.Attributes = ($_.Attributes -bxor [System.IO.FileAttributes]::ReadOnly) } } catch { }
                }
                Remove-Item -LiteralPath $subPath -Recurse -Force
            }
        }
        if (Test-Path -LiteralPath $manifestPath) { Remove-Item -LiteralPath $manifestPath -Force }
    }
    New-Item -ItemType Directory -Path $OutputRoot -Force | Out-Null
    Write-Utf8File -Path (Join-Path $OutputRoot '.gitignore') -Text "*`n"
    if (Test-Path -LiteralPath $manifestPath) {
        $existing = ([System.IO.File]::ReadAllText($manifestPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
        $summary = @($existing.packages.PSObject.Properties | ForEach-Object { "$($_.Name)=$($_.Value.fileCount)" }) -join ' '
        Write-Output "manifest already exists (use -Force to regenerate): $manifestPath"
        Write-Output "packages: $summary"
        exit 0
    }

    $gaps = New-Object 'System.Collections.Generic.List[string]'
    $cnTea = U 0x8336 0x9986
    $cnMorningMist = U 0x6668 0x96FE
    $cnNight = U 0x591C 0x666F
    $cnPortrait = U 0x4EBA 0x50CF
    $cnSpring = U 0x6625 0x6E38
    $cnFood = U 0x7F8E 0x98DF
    $cnBuilding = U 0x5EFA 0x7B51
    $cnSeaside = U 0x6D77 0x8FB9
    $cnCity = U 0x57CE 0x5E02
    $cnFlower = U 0x82B1
    $cnMountain = U 0x5C71
    $cnSunset = U 0x65E5 0x843D
    $cnWide = U 0x5E7F 0x89D2
    $cnTest = U 0x6D4B 0x8BD5
    $cnLongExposure = U 0x957F 0x66DD 0x5149
    $emoji = [char]::ConvertFromUtf32(0x1F600)

    $s1Dir = Join-Path $OutputRoot 'S1'
    New-Item -ItemType Directory -Path $s1Dir -Force | Out-Null
    $s1Names = @(
        @{ name = "${cnTea}_${cnMorningMist}_01.jpg"; w = 640; h = 420 },
        @{ name = "${cnTea}_${cnNight}_${cnPortrait}_02.png"; w = 480; h = 640 },
        @{ name = "spring_ outing 03.jpg"; w = 800; h = 600 },
        @{ name = "spring_outing_04.png"; w = 500; h = 360 },
        @{ name = "${cnFood}_01.jpg"; w = 600; h = 400 },
        @{ name = "${cnFood}_02.png"; w = 420; h = 420 },
        @{ name = "${cnBuilding}_01.jpg"; w = 720; h = 480 },
        @{ name = "${cnBuilding}_02.jpg"; w = 540; h = 720 },
        @{ name = "${cnSeaside}_01.png"; w = 800; h = 450 },
        @{ name = "${cnSeaside}_02.jpg"; w = 640; h = 360 },
        @{ name = "${cnCity}_night_01.jpg"; w = 900; h = 500 },
        @{ name = "${cnCity}_day_02.png"; w = 700; h = 400 },
        @{ name = "${cnFlower}_macro_01.jpg"; w = 640; h = 480 },
        @{ name = "${cnFlower}_macro_02.png"; w = 400; h = 400 },
        @{ name = "${cnMountain}_01.jpg"; w = 960; h = 540 },
        @{ name = "${cnMountain}_02.jpg"; w = 640; h = 640 },
        @{ name = "${cnPortrait}_studio_01.jpg"; w = 420; h = 600 },
        @{ name = "${cnPortrait}_studio_02.png"; w = 480; h = 600 },
        @{ name = "${cnSunset}_01.jpg"; w = 880; h = 500 },
        @{ name = "${cnSunset}_02.jpg"; w = 660; h = 380 },
        @{ name = "${cnWide}_01.jpg"; w = 1024; h = 480 },
        @{ name = "${cnTest}_grid_01.png"; w = 600; h = 600 },
        @{ name = "${cnLongExposure}_01.jpg"; w = 900; h = 520 },
        @{ name = "IMG_20240115_001.jpg"; w = 560; h = 400 },
        @{ name = "IMG_20240620_002.jpg"; w = 620; h = 420 },
        @{ name = "IMG_20250101_003.jpg"; w = 700; h = 480 },
        @{ name = "DSC_0001.png"; w = 520; h = 360 },
        @{ name = "DSC_0002.jpg"; w = 580; h = 400 },
        @{ name = "scan_document_01.png"; w = 620; h = 860 },
        @{ name = "screenshot_2026_01.png"; w = 800; h = 500 }
    )
    $dates = @('2024-03-11T09:12:00', '2024-08-24T17:40:00', '2025-01-02T08:05:00', '2025-06-18T12:30:00', '2026-04-09T15:22:00', '2026-11-30T19:55:00')
    for ($i = 0; $i -lt $s1Names.Count; $i++) {
        $entry = $s1Names[$i]
        $path = Join-Path $s1Dir $entry.name
        New-SeededImage -Path $path -Width $entry.w -Height $entry.h -ImageSeed ($Seed + $i + 1)
        $when = [datetime]::ParseExact($dates[$i % $dates.Count], 'yyyy-MM-ddTHH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture)
        $item = Get-Item -LiteralPath $path
        $item.CreationTime = $when
        $item.LastWriteTime = $when
    }
    $gaps.Add('S1: shooting-date EXIF and GPS EXIF are not embedded by GDI+; only filesystem CreationTime/LastWriteTime are set. Drop real EXIF/GPS samples into S1 if a row needs them.')

    # S2 formats / sizes / anomalies.
    $s2Dir = Join-Path $OutputRoot 'S2'
    New-Item -ItemType Directory -Path $s2Dir -Force | Out-Null
    New-SeededImage -Path (Join-Path $s2Dir 'png_small.png') -Width 320 -Height 240 -ImageSeed 2001
    New-SeededImage -Path (Join-Path $s2Dir 'jpg_medium.jpg') -Width 1280 -Height 720 -ImageSeed 2002
    New-SeededImage -Path (Join-Path $s2Dir 'gif_static.gif') -Width 320 -Height 200 -ImageSeed 2003
    New-SeededImage -Path (Join-Path $s2Dir 'no_exif_screenshot.png') -Width 640 -Height 400 -ImageSeed 2004
    $ffmpeg = $null
    if ($FfmpegPath -and (Test-Path -LiteralPath $FfmpegPath -PathType Leaf)) {
        $ffmpeg = (Resolve-Path -LiteralPath $FfmpegPath).Path
    } else {
        $foundFfmpeg = Get-Command ffmpeg -ErrorAction SilentlyContinue
        if ($foundFfmpeg) { $ffmpeg = $foundFfmpeg.Source }
    }
    if ($ffmpeg) {
        # Start-Process avoids Windows PowerShell 5.1 treating ffmpeg stderr as a
        # terminating NativeCommandError when $ErrorActionPreference is Stop.
        $invokeFfmpeg = {
            param([string]$Tool, [string[]]$ArgList, [string]$OutPath)
            if (Test-Path -LiteralPath $OutPath) { Remove-Item -LiteralPath $OutPath -Force }
            $quoted = @()
            foreach ($a in $ArgList) {
                if ($a -match '[\s:\\]') { $quoted += ('"' + $a + '"') } else { $quoted += $a }
            }
            $proc = Start-Process -FilePath $Tool -ArgumentList ($quoted -join ' ') -Wait -PassThru -WindowStyle Hidden
            return $proc.ExitCode
        }
        $videoJobs = @(
            @{ name = 'mp4_h264.mp4'; args = @('-y', '-hide_banner', '-loglevel', 'error', '-f', 'lavfi', '-i', 'testsrc=duration=2:size=320x180:rate=15', '-pix_fmt', 'yuv420p') },
            @{ name = 'mov_h264.mov'; args = @('-y', '-hide_banner', '-loglevel', 'error', '-f', 'lavfi', '-i', 'testsrc=duration=2:size=320x180:rate=15', '-pix_fmt', 'yuv420p') }
        )
        foreach ($job in $videoJobs) {
            $out = Join-Path $s2Dir $job.name
            $allArgs = @() + $job.args + @($out)
            try {
                $exitCode = & $invokeFfmpeg $ffmpeg $allArgs $out
                $okFile = (Test-Path -LiteralPath $out) -and ((Get-Item -LiteralPath $out).Length -gt 1000)
                if ($exitCode -ne 0 -or -not $okFile) {
                    if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force }
                    $gaps.Add("S2: ffmpeg failed for $($job.name) (exit=$exitCode).")
                }
            } catch { $gaps.Add("S2: ffmpeg failed for $($job.name): $($_.Exception.Message)") }
        }
        try {
            $webpOut = Join-Path $s2Dir 'webp_still.webp'
            $webpArgs = @('-y', '-hide_banner', '-loglevel', 'error', '-f', 'lavfi', '-i', 'testsrc=duration=1:size=320x180:rate=1', '-frames:v', '1', '-c:v', 'libwebp', '-quality', '80', $webpOut)
            $exitCode = & $invokeFfmpeg $ffmpeg $webpArgs $webpOut
            $okFile = (Test-Path -LiteralPath $webpOut) -and ((Get-Item -LiteralPath $webpOut).Length -gt 500)
            if ($exitCode -ne 0 -or -not $okFile) {
                if (Test-Path -LiteralPath $webpOut) { Remove-Item -LiteralPath $webpOut -Force }
                $gaps.Add("S2: ffmpeg failed for webp_still.webp (exit=$exitCode).")
            }
        } catch { $gaps.Add("S2: ffmpeg failed for webp_still.webp: $($_.Exception.Message)") }
    } else {
        $gaps.Add('S2: MP4/MOV/WEBP not generated (ffmpeg not found). Pass -FfmpegPath or copy local samples into S2.')
    }
    $gaps.Add('S2: HEIC/HEVC/AV1 samples are not generated by System.Drawing; drop real local samples into S2 if a row needs them.')
    if ($IncludeHeavy) {
        $bigPath = Join-Path $s2Dir 'big_image_gt_20mb.jpg'
        try {
            New-NoiseJpeg -Path $bigPath -Width 8000 -Height 6000
            $bigSize = (Get-Item -LiteralPath $bigPath).Length
            if ($bigSize -lt 20MB) { $gaps.Add("S2: big_image_gt_20mb.jpg generated but only $bigSize bytes (<20MB).") }
        } catch {
            $gaps.Add("S2: big image generation failed: $($_.Exception.Message)")
        }
    } else {
        $gaps.Add('S2: big_image_gt_20mb.jpg skipped (use -IncludeHeavy; generation is CPU/disk heavy).')
    }
    $gaps.Add('S2: long_video_gt_200mb skipped (not generated automatically; provide a local sample if needed).')

    # S3 stress pack (copies of small S1 images).
    $s3Dir = Join-Path $OutputRoot 'S3'
    New-Item -ItemType Directory -Path $s3Dir -Force | Out-Null
    $s3Sources = @((Join-Path $s1Dir 'IMG_20240115_001.jpg'), (Join-Path $s1Dir 'DSC_0001.png'), (Join-Path $s1Dir 'spring_outing_04.png'), (Join-Path $s1Dir 'DSC_0002.jpg'))
    for ($i = 1; $i -le $S3Count; $i++) {
        $source = $s3Sources[($i - 1) % $s3Sources.Count]
        $ext = [System.IO.Path]::GetExtension($source)
        $dest = Join-Path $s3Dir ("stress_{0:D4}{1}" -f $i, $ext)
        Copy-Item -LiteralPath $source -Destination $dest -Force
    }

    # S4 anomalies.
    $s4Dir = Join-Path $OutputRoot 'S4'
    New-Item -ItemType Directory -Path $s4Dir -Force | Out-Null
    $validJpg = Join-Path $s4Dir 'valid_source.jpg'
    New-SeededImage -Path $validJpg -Width 480 -Height 320 -ImageSeed 4001
    $validBytes = [System.IO.File]::ReadAllBytes($validJpg)
    [System.IO.File]::WriteAllBytes((Join-Path $s4Dir 'truncated.jpg'), ($validBytes[0..([int]($validBytes.Length * 0.4))]))
    [System.IO.File]::WriteAllBytes((Join-Path $s4Dir 'zero-byte.jpg'), (New-Object byte[] 0))
    [System.IO.File]::WriteAllBytes((Join-Path $s4Dir 'fake.txt.jpg'), [System.Text.Encoding]::UTF8.GetBytes("this is plain text renamed to .jpg`n"))
    $readonlyPath = Join-Path $s4Dir 'readonly.jpg'
    Copy-Item -LiteralPath $validJpg -Destination $readonlyPath -Force
    (Get-Item -LiteralPath $readonlyPath).IsReadOnly = $true
    New-SeededImage -Path (Join-Path $s4Dir "emoji_${emoji}_${cnTea}.jpg") -Width 320 -Height 240 -ImageSeed 4002
    $noExtTemp = Join-Path $s4Dir 'no_extension_tmp.png'
    New-SeededImage -Path $noExtTemp -Width 320 -Height 240 -ImageSeed 4003
    Move-Item -LiteralPath $noExtTemp -Destination (Join-Path $s4Dir "no_extension_${cnTea}") -Force
    $deepDir = $s4Dir
    for ($d = 1; $d -le 12; $d++) {
        $deepDir = Join-Path $deepDir ("level{0:D2}" -f $d)
    }
    New-Item -ItemType Directory -Path $deepDir -Force | Out-Null
    New-SeededImage -Path (Join-Path $deepDir 'deep-leaf.jpg') -Width 320 -Height 240 -ImageSeed 4004
    $longName = ('a' * 251) + '.jpg'
    $longPath = Join-Path $s4Dir $longName
    $prefixed = '\\?\' + $longPath
    try {
        $bytes = [System.IO.File]::ReadAllBytes($validJpg)
        [System.IO.File]::WriteAllBytes($prefixed, $bytes)
        $gaps.Add('S4: 255-char filename written via \\?\ prefix; apps without long-path support may not be able to open it (that is the edge case).')
    } catch {
        $fallback = Join-Path $s4Dir (('a' * 180) + '.jpg')
        Copy-Item -LiteralPath $validJpg -Destination $fallback -Force
        $gaps.Add("S4: 255-char filename could not be written ($($_.Exception.Message)); wrote 184-char fallback instead.")
    }

    # S5 similar-image sets.
    $s5Dir = Join-Path $OutputRoot 'S5'
    New-Item -ItemType Directory -Path $s5Dir -Force | Out-Null
    $basePath = Join-Path $s5Dir 'base_scene.jpg'
    New-SeededImage -Path $basePath -Width 640 -Height 400 -ImageSeed 5001 -Quality 95
    Resize-ImageFile -Source $basePath -Dest (Join-Path $s5Dir 'resize_1600.jpg') -Width 1600 -Height 1000
    Resize-ImageFile -Source $basePath -Dest (Join-Path $s5Dir 'resize_800.jpg') -Width 800 -Height 500
    Resize-ImageFile -Source $basePath -Dest (Join-Path $s5Dir 'resize_400.jpg') -Width 400 -Height 250
    New-SeededImage -Path (Join-Path $s5Dir 'compress_q95.jpg') -Width 640 -Height 400 -ImageSeed 5001 -Quality 95
    New-SeededImage -Path (Join-Path $s5Dir 'compress_q40.jpg') -Width 640 -Height 400 -ImageSeed 5001 -Quality 40
    for ($b = 1; $b -le 5; $b++) {
        New-SeededImage -Path (Join-Path $s5Dir ("burst_{0:D2}.jpg" -f $b)) -Width 640 -Height 400 -ImageSeed 5001 -Variant $b -Quality 90
    }
    New-SeededImage -Path (Join-Path $s5Dir 'moment_shift_1.jpg') -Width 640 -Height 400 -ImageSeed 5001 -Variant 0 -ShiftX 6 -Quality 90
    New-SeededImage -Path (Join-Path $s5Dir 'moment_shift_2.jpg') -Width 640 -Height 400 -ImageSeed 5001 -Variant 0 -ShiftX 12 -Quality 90
    Crop-ImageFile -Source $basePath -Dest (Join-Path $s5Dir 'crop_center.jpg') -X 160 -Y 100 -Width 320 -Height 200
    Flip-ImageFile -Source $basePath -Dest (Join-Path $s5Dir 'flip_horizontal.jpg')
    New-Item -ItemType Directory -Path (Join-Path $s5Dir 'copyA') -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $s5Dir 'copyB') -Force | Out-Null
    Copy-Item -LiteralPath $basePath -Destination (Join-Path $s5Dir 'copyA\identical_copy.jpg') -Force
    Copy-Item -LiteralPath $basePath -Destination (Join-Path $s5Dir 'copyB\identical_copy.jpg') -Force

    $packages = [ordered]@{
        S1 = Get-PackageEntry -PackageDir $s1Dir -Root $OutputRoot
        S2 = Get-PackageEntry -PackageDir $s2Dir -Root $OutputRoot
        S3 = Get-PackageEntry -PackageDir $s3Dir -Root $OutputRoot
        S4 = Get-PackageEntry -PackageDir $s4Dir -Root $OutputRoot
        S5 = Get-PackageEntry -PackageDir $s5Dir -Root $OutputRoot
    }
    $manifest = [ordered]@{
        schemaVersion = 1
        generatedAt   = Get-UatIsoNow
        outputRoot    = (Resolve-Path -LiteralPath $OutputRoot).Path
        repoRoot      = $RepoRoot
        script        = 'scripts/uat/make-test-media.ps1'
        options       = [ordered]@{ s3Count = $S3Count; includeHeavy = [bool]$IncludeHeavy; ffmpeg = $ffmpeg; seed = $Seed }
        packages      = $packages
        gaps          = $gaps
    }
    Write-JsonFile -Path $manifestPath -Object $manifest
    $line = @($packages.Keys | ForEach-Object { "$_=$($packages[$_].fileCount)" }) -join ' '
    Write-Output ("generated: $OutputRoot")
    Write-Output ("packages: $line")
    Write-Output ("gaps=$($gaps.Count) manifest=$manifestPath")
    exit 0
} catch {
    [Console]::Error.WriteLine("ERROR: $($_.Exception.Message)")
    Write-Output ("outputRoot=$OutputRoot")
    exit 1
}
