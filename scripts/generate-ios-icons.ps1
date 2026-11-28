$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$repo = Split-Path $PSScriptRoot -Parent
$source = [Drawing.Image]::FromFile((Join-Path $repo 'assets/images/demirturk-emblem-dark.png'))
$catalog = Join-Path $repo 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
try {
  $manifest = Get-Content (Join-Path $catalog 'Contents.json') -Raw | ConvertFrom-Json
  foreach ($entry in $manifest.images | Sort-Object filename -Unique) {
    $pixels = [int]([double]($entry.size.Split('x')[0]) * [double]($entry.scale.TrimEnd('x')))
    $bitmap = [Drawing.Bitmap]::new($pixels,$pixels,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $graphics = [Drawing.Graphics]::FromImage($bitmap)
    try {
      $graphics.Clear([Drawing.Color]::White)
      $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
      $graphics.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
      $width = $pixels * .72
      $height = $width * $source.Height / $source.Width
      $graphics.DrawImage($source,[single](($pixels-$width)/2),[single](($pixels-$height)/2),[single]$width,[single]$height)
      $bitmap.Save((Join-Path $catalog $entry.filename),[Drawing.Imaging.ImageFormat]::Png)
    } finally { $graphics.Dispose(); $bitmap.Dispose() }
  }
} finally { $source.Dispose() }
