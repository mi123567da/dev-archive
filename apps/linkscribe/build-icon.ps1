$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$assets = Join-Path $PSScriptRoot 'src\linkscribe\assets'
New-Item -ItemType Directory -Path $assets -Force | Out-Null
$bitmap = New-Object Drawing.Bitmap 256,256
$graphics = [Drawing.Graphics]::FromImage($bitmap)
$graphics.SmoothingMode = 'AntiAlias'
$orange = New-Object Drawing.SolidBrush ([Drawing.ColorTranslator]::FromHtml('#C94625'))
$white = New-Object Drawing.SolidBrush ([Drawing.ColorTranslator]::FromHtml('#FFFFFF'))
$ink = New-Object Drawing.SolidBrush ([Drawing.ColorTranslator]::FromHtml('#20211F'))
$shape = New-Object Drawing.Drawing2D.GraphicsPath
$shape.AddArc(8,8,64,64,180,90)
$shape.AddArc(184,8,64,64,270,90)
$shape.AddArc(184,184,64,64,0,90)
$shape.AddArc(8,184,64,64,90,90)
$shape.CloseFigure()
$graphics.FillPath($orange,$shape)
$paper = [Drawing.Point[]] @([Drawing.Point]::new(60,43),[Drawing.Point]::new(157,43),[Drawing.Point]::new(198,84),[Drawing.Point]::new(198,215),[Drawing.Point]::new(60,215))
$graphics.FillPolygon($white,$paper)
$fold = [Drawing.Point[]] @([Drawing.Point]::new(157,43),[Drawing.Point]::new(157,84),[Drawing.Point]::new(198,84))
$graphics.FillPolygon($ink,$fold)
$play = [Drawing.Point[]] @([Drawing.Point]::new(88,79),[Drawing.Point]::new(88,130),[Drawing.Point]::new(131,105))
$graphics.FillPolygon($orange,$play)
$graphics.FillRectangle($ink,86,151,85,9)
$graphics.FillRectangle($ink,86,175,58,9)
$bitmap.Save((Join-Path $assets 'linkscribe.png'),[Drawing.Imaging.ImageFormat]::Png)
$sizes = @(16,24,32,48,64,128,256)
$images = @()
foreach ($size in $sizes) {
    $small = New-Object Drawing.Bitmap $size,$size
    $g = [Drawing.Graphics]::FromImage($small)
    $g.InterpolationMode = 'HighQualityBicubic'
    $g.DrawImage($bitmap,0,0,$size,$size)
    $memory = New-Object IO.MemoryStream
    $small.Save($memory,[Drawing.Imaging.ImageFormat]::Png)
    $images += ,$memory.ToArray()
    $memory.Dispose(); $g.Dispose(); $small.Dispose()
}
$stream = [IO.File]::Create((Join-Path $assets 'linkscribe.ico'))
$writer = New-Object IO.BinaryWriter $stream
$writer.Write([uint16]0); $writer.Write([uint16]1); $writer.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i=0; $i -lt $sizes.Count; $i++) {
    $dimension = if ($sizes[$i] -eq 256) { 0 } else { $sizes[$i] }
    $writer.Write([byte]$dimension); $writer.Write([byte]$dimension)
    $writer.Write([byte]0); $writer.Write([byte]0)
    $writer.Write([uint16]1); $writer.Write([uint16]32)
    $writer.Write([uint32]$images[$i].Length); $writer.Write([uint32]$offset)
    $offset += $images[$i].Length
}
foreach ($bytes in $images) { $writer.Write([byte[]]$bytes) }
$writer.Dispose(); $graphics.Dispose(); $bitmap.Dispose()
$shape.Dispose(); $orange.Dispose(); $white.Dispose(); $ink.Dispose()
Write-Output 'Application icon built: 16-256px'
