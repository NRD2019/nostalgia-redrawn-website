# Nostalgia ReDrawn - Generate smaller display images without changing original artwork.
# Windows PowerShell 5.1+ (System.Drawing). Run from the repository root:
# powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\make-image-previews.ps1
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$htmlPath = Join-Path $repo 'index.html'
if (-not (Test-Path -LiteralPath $htmlPath)) { throw 'index.html not found.' }

$html = Get-Content -LiteralPath $htmlPath -Raw
$matchesFound = [regex]::Matches($html, 'src="(?<path>assets/[^"]+\.(?:jpg|jpeg|png))"', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
$paths = @($matchesFound | ForEach-Object { [Uri]::UnescapeDataString($_.Groups['path'].Value) } | Sort-Object -Unique)
$maxSide = 1100
$jpgQuality = 78L
$jpegCodec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' } | Select-Object -First 1
if (-not $jpegCodec) { throw 'JPEG encoder not available.' }
$count = 0
$originalBytes = [long]0
$previewBytes = [long]0

foreach ($path in $paths) {
  $source = Join-Path $repo ($path.Replace('/', [IO.Path]::DirectorySeparatorChar))
  if (-not (Test-Path -LiteralPath $source)) {
    Write-Warning "Source image not found: $path"
    continue
  }
  $previewRel = 'assets/previews/' + $path.Substring('assets/'.Length)
  $target = Join-Path $repo ($previewRel.Replace('/', [IO.Path]::DirectorySeparatorChar))
  $parent = Split-Path -Parent $target
  if (-not (Test-Path -LiteralPath $parent)) {
    New-Item -Path $parent -ItemType Directory -Force | Out-Null
  }

  $sourceSize = (Get-Item -LiteralPath $source).Length
  if ((Test-Path -LiteralPath $target) -and ((Get-Item -LiteralPath $target).LastWriteTimeUtc -ge (Get-Item -LiteralPath $source).LastWriteTimeUtc)) {
    Write-Host "Already created: $previewRel"
    continue
  }

  $image = $null
  $bitmap = $null
  $graphics = $null
  $params = $null
  try {
    $image = [System.Drawing.Image]::FromFile($source)
    $scale = [Math]::Min(1.0, [double]$maxSide / [Math]::Max($image.Width, $image.Height))
    $width = [Math]::Max(1, [int][Math]::Round($image.Width * $scale))
    $height = [Math]::Max(1, [int][Math]::Round($image.Height * $scale))
    $isPng = [IO.Path]::GetExtension($source).ToLowerInvariant() -eq '.png'
    $format = if ($isPng) { [System.Drawing.Imaging.PixelFormat]::Format32bppArgb } else { [System.Drawing.Imaging.PixelFormat]::Format24bppRgb }
    $bitmap = New-Object System.Drawing.Bitmap($width, $height, $format)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $graphics.Clear($(if ($isPng) { [System.Drawing.Color]::Transparent } else { [System.Drawing.Color]::White }))
    $graphics.DrawImage($image, 0, 0, $width, $height)
    $graphics.Dispose()
    $graphics = $null

    if ($isPng) {
      $bitmap.Save($target, [System.Drawing.Imaging.ImageFormat]::Png)
    } else {
      $params = New-Object System.Drawing.Imaging.EncoderParameters(1)
      $params.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, $jpgQuality)
      $bitmap.Save($target, $jpegCodec, $params)
    }
    $count++
    $originalBytes += $sourceSize
    $previewBytes += (Get-Item -LiteralPath $target).Length
    Write-Host "Created: $previewRel ($width x $height)"
  } finally {
    if ($graphics) { $graphics.Dispose() }
    if ($bitmap) { $bitmap.Dispose() }
    if ($image) { $image.Dispose() }
    if ($params) { $params.Dispose() }
  }
}
Write-Host ''
Write-Host "Created $count new previews. The original images were not modified."
Write-Host ("Original sizes: {0:N1} MB; previews: {1:N1} MB" -f ($originalBytes / 1MB), ($previewBytes / 1MB))
Write-Host 'Next: Commit and push assets/previews in GitHub Desktop. Do not remove assets originals.'
