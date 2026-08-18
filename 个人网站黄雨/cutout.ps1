# Dog Cutout Tool - Standalone PowerShell GDI+ version
# Searches current directory for the dog original image,
# then cuts out 4 dogs and removes ONLY EDGE-CONNECTED white background,
# preserving white pixels on the dogs' bodies.
$ErrorActionPreference = "Stop"

# Auto detect script directory
$scriptPath = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Definition }
Write-Host ("Script folder: " + $scriptPath) -ForegroundColor Cyan
Set-Location $scriptPath

Add-Type -AssemblyName System.Drawing

# ---- Find original image ----
$origPath = $null
$cand = @(
    (Join-Path $scriptPath "dogs_original.png"),
    (Join-Path $scriptPath "dogs_original.jpg"),
    (Join-Path $scriptPath "original.png"),
    (Join-Path $scriptPath "original.jpg"),
    (Join-Path $scriptPath "1.png")
)
foreach ($c in $cand) {
    if (Test-Path $c -PathType Leaf) { $origPath = $c; break }
}

if (-not $origPath) {
    $allImgs = Get-ChildItem -Path $scriptPath -File |
        Where-Object { $_.Extension -match "\.(png|jpg|jpeg)$" } |
        Where-Object { $_.Name -notlike "dog1_*" -and $_.Name -notlike "dog2_*" -and $_.Name -notlike "dog3_*" -and $_.Name -notlike "dog4_*" } |
        Sort-Object Length -Descending
    if ($allImgs -and $allImgs.Count -gt 0) {
        $origPath = $allImgs[0].FullName
        Write-Host ("Auto picked largest image: " + $allImgs[0].Name + " (" + [int]($allImgs[0].Length/1KB) + " KB)") -ForegroundColor Yellow
    }
}

if (-not $origPath) {
    Write-Host "ERROR: No original image found." -ForegroundColor Red
    Write-Host "Please put the 4-dog image as dogs_original.jpg (or .png) in:" -ForegroundColor Red
    Write-Host ("  " + $scriptPath) -ForegroundColor Red
    exit 1
}

Write-Host ("Using original: " + $origPath) -ForegroundColor Green

# ---- Core: remove EDGE-CONNECTED white background via flood fill + autocrop ----
function RemoveWhiteAndCrop {
    param(
        [System.Drawing.Bitmap]$src,
        [int]$x1, [int]$y1, [int]$x2, [int]$y2
    )
    $w = $x2 - $x1
    $h = $y2 - $y1
    if ($w -le 0 -or $h -le 0) { throw "Invalid region" }

    $crop = New-Object System.Drawing.Bitmap $w, $h
    try {
        $g = [System.Drawing.Graphics]::FromImage($crop)
        try {
            $g.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
            $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $g.DrawImage($src,
                (New-Object System.Drawing.Rectangle 0,0,$w,$h),
                (New-Object System.Drawing.Rectangle $x1,$y1,$w,$h),
                [System.Drawing.GraphicsUnit]::Pixel)
        } finally { $g.Dispose() }

        # Flood Fill: only mark white pixels connected to the 4 edges as transparent.
        # White pixels inside the foreground (white dog body) stay opaque.
        $rect = New-Object System.Drawing.Rectangle 0,0,$w,$h
        $bmpData = $crop.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadWrite, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        try {
            $stride = $bmpData.Stride
            $ptr = $bmpData.Scan0
            $bytes = [Math]::Abs($stride) * $h
            $buf = New-Object byte[] $bytes
            [System.Runtime.InteropServices.Marshal]::Copy($ptr, $buf, 0, $bytes)

            $visited = New-Object bool[] ($w * $h)
            $qx = New-Object 'System.Collections.Generic.List[int]'
            $qy = New-Object 'System.Collections.Generic.List[int]'

            # Seed 4 edges
            for ($x = 0; $x -lt $w; $x++) {
                $p = $x * 4
                if ($buf[$p+2] -gt 240 -and $buf[$p+1] -gt 240 -and $buf[$p] -gt 240 -and -not $visited[$x]) {
                    $visited[$x] = $true; $qx.Add($x); $qy.Add(0)
                }
                $yy = $h - 1
                $idx = $yy * $w + $x
                $p2 = $yy * $stride + $x * 4
                if ($buf[$p2+2] -gt 240 -and $buf[$p2+1] -gt 240 -and $buf[$p2] -gt 240 -and -not $visited[$idx]) {
                    $visited[$idx] = $true; $qx.Add($x); $qy.Add($yy)
                }
            }
            for ($y = 0; $y -lt $h; $y++) {
                $idx = $y * $w
                $p = $y * $stride
                if ($buf[$p+2] -gt 240 -and $buf[$p+1] -gt 240 -and $buf[$p] -gt 240 -and -not $visited[$idx]) {
                    $visited[$idx] = $true; $qx.Add(0); $qy.Add($y)
                }
                $xx = $w - 1
                $idx2 = $y * $w + $xx
                $p2 = $y * $stride + $xx * 4
                if ($buf[$p2+2] -gt 240 -and $buf[$p2+1] -gt 240 -and $buf[$p2] -gt 240 -and -not $visited[$idx2]) {
                    $visited[$idx2] = $true; $qx.Add($xx); $qy.Add($y)
                }
            }

            # BFS
            $head = 0
            while ($head -lt $qx.Count) {
                $cx = $qx[$head]; $cy = $qy[$head]; $head++
                $ci = $cy * $stride + $cx * 4
                $buf[$ci + 3] = 0   # alpha = 0 transparent

                # left
                if ($cx -gt 0) {
                    $nx = $cx - 1; $ny = $cy; $ni = $ny * $w + $nx
                    if (-not $visited[$ni]) {
                        $pp = $ny * $stride + $nx * 4
                        if ($buf[$pp+2] -gt 240 -and $buf[$pp+1] -gt 240 -and $buf[$pp] -gt 240) {
                            $visited[$ni] = $true; $qx.Add($nx); $qy.Add($ny)
                        }
                    }
                }
                # right
                if ($cx -lt $w - 1) {
                    $nx = $cx + 1; $ny = $cy; $ni = $ny * $w + $nx
                    if (-not $visited[$ni]) {
                        $pp = $ny * $stride + $nx * 4
                        if ($buf[$pp+2] -gt 240 -and $buf[$pp+1] -gt 240 -and $buf[$pp] -gt 240) {
                            $visited[$ni] = $true; $qx.Add($nx); $qy.Add($ny)
                        }
                    }
                }
                # up
                if ($cy -gt 0) {
                    $nx = $cx; $ny = $cy - 1; $ni = $ny * $w + $nx
                    if (-not $visited[$ni]) {
                        $pp = $ny * $stride + $nx * 4
                        if ($buf[$pp+2] -gt 240 -and $buf[$pp+1] -gt 240 -and $buf[$pp] -gt 240) {
                            $visited[$ni] = $true; $qx.Add($nx); $qy.Add($ny)
                        }
                    }
                }
                # down
                if ($cy -lt $h - 1) {
                    $nx = $cx; $ny = $cy + 1; $ni = $ny * $w + $nx
                    if (-not $visited[$ni]) {
                        $pp = $ny * $stride + $nx * 4
                        if ($buf[$pp+2] -gt 240 -and $buf[$pp+1] -gt 240 -and $buf[$pp] -gt 240) {
                            $visited[$ni] = $true; $qx.Add($nx); $qy.Add($ny)
                        }
                    }
                }
            }
            [System.Runtime.InteropServices.Marshal]::Copy($buf, 0, $ptr, $bytes)
        } finally {
            $crop.UnlockBits($bmpData)
        }

        # Autocrop to alpha bounding box
        $data2 = $crop.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        try {
            $stride2 = $data2.Stride
            $ptr2 = $data2.Scan0
            $bytes2 = [Math]::Abs($stride2) * $h
            $buf2 = New-Object byte[] $bytes2
            [System.Runtime.InteropServices.Marshal]::Copy($ptr2, $buf2, 0, $bytes2)

            $minX = $w; $minY = $h; $maxX = -1; $maxY = -1
            for ($y = 0; $y -lt $h; $y++) {
                $row = $y * $stride2
                for ($x = 0; $x -lt $w; $x++) {
                    $aa = $buf2[$row + $x*4 + 3]
                    if ($aa -gt 0) {
                        if ($x -lt $minX) { $minX = $x }
                        if ($y -lt $minY) { $minY = $y }
                        if ($x -gt $maxX) { $maxX = $x }
                        if ($y -gt $maxY) { $maxY = $y }
                    }
                }
            }
        } finally { $crop.UnlockBits($data2) }

        if ($maxX -lt 0) { return $crop.Clone() }
        $ow = $maxX - $minX + 1
        $oh = $maxY - $minY + 1
        $final = New-Object System.Drawing.Bitmap $ow, $oh
        try {
            $g2 = [System.Drawing.Graphics]::FromImage($final)
            try {
                $g2.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
                $g2.Clear([System.Drawing.Color]::Transparent)
                $g2.DrawImage($crop,
                    (New-Object System.Drawing.Rectangle 0,0,$ow,$oh),
                    (New-Object System.Drawing.Rectangle $minX,$minY,$ow,$oh),
                    [System.Drawing.GraphicsUnit]::Pixel)
            } finally { $g2.Dispose() }
            return $final.Clone()
        } finally { $final.Dispose() }
    } finally { $crop.Dispose() }
}

# ---- Main ----
$bmp = [System.Drawing.Bitmap]::FromFile($origPath)
try {
    $W = $bmp.Width
    $H = $bmp.Height
    Write-Host ("Source size: " + $W + " x " + $H) -ForegroundColor Cyan

    $halfW = [int]([double]$W / 2)
    $halfH = [int]([double]$H / 2)
    $m = [int]([Math]::Min([double]$W, [double]$H) * 0.01)
    if ($m -lt 5) { $m = 5 }
    Write-Host ("halfW=" + $halfW + "  halfH=" + $halfH + "  margin=" + $m)

    $box1 = [int[]]@([int]$m, [int]$m, [int]($halfW - $m), [int]($halfH - $m))
    $box2 = [int[]]@([int]($halfW + $m), [int]$m, [int]($W - $m), [int]($halfH - $m))
    $box3 = [int[]]@([int]$m, [int]($halfH + $m), [int]($halfW - $m), [int]($H - $m))
    $box4 = [int[]]@([int]($halfW + $m), [int]($halfH + $m), [int]($W - $m), [int]($H - $m))
    $regions = @(
        @{ Name = "dog1_white_lying";   Box = $box1 },
        @{ Name = "dog2_brown_lying";   Box = $box2 },
        @{ Name = "dog3_white_dancing"; Box = $box3 },
        @{ Name = "dog4_brown_dancing"; Box = $box4 }
    )

    Write-Host ""
    Write-Host "Cutting out 4 dogs (edge-connected white bg -> transparent via flood fill + autocrop)..." -ForegroundColor Green
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $saved = @()

    foreach ($r in $regions) {
        $x1,$y1,$x2,$y2 = $r.Box
        Write-Host ("  Processing " + $r.Name + "  region [" + $x1 + "," + $y1 + " -> " + $x2 + "," + $y2 + "] ...") -NoNewline
        $out = RemoveWhiteAndCrop $bmp $x1 $y1 $x2 $y2
        try {
            $outPath = Join-Path $scriptPath ($r.Name + ".png")
            $out.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Png)
            $szKB = [int]((Get-Item $outPath).Length / 1KB)
            Write-Host ("  OK  " + $out.Width + "x" + $out.Height + "  ->  " + $r.Name + ".png  " + $szKB + " KB") -ForegroundColor Green
            $saved += $outPath
        } finally { $out.Dispose() }
    }

    $sw.Stop()
    Write-Host ""
    Write-Host ("ALL DONE in " + [Math]::Round($sw.Elapsed.TotalSeconds,2) + " seconds") -ForegroundColor Green
    Write-Host ("Output folder: " + $scriptPath) -ForegroundColor Cyan
    Write-Host ""
    foreach ($s in $saved) { Write-Host ("  - " + $s) }
    exit 0
} catch {
    Write-Host ""
    Write-Host ("FAILED: " + $_.Exception.Message) -ForegroundColor Red
    Write-Host ($_.ScriptStackTrace) -ForegroundColor DarkRed
    exit 2
} finally {
    if ($bmp) { $bmp.Dispose() }
}
