Add-Type -AssemblyName System.Drawing

$width = 1024
$height = 500
$outputDir = Join-Path $PSScriptRoot 'google-play'
$outputPath = Join-Path $outputDir 'freedom-feature-graphic-1024x500.png'
$iconPath = Join-Path $PSScriptRoot '..\assets\app_icon_concepts\freedom_play_store_512.png'

New-Item -ItemType Directory -Force -Path $outputDir | Out-Null

$bitmap = New-Object System.Drawing.Bitmap($width, $height)
$graphics = [System.Drawing.Graphics]::FromImage($bitmap)
$graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
$graphics.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit

try {
    $graphics.Clear([System.Drawing.ColorTranslator]::FromHtml('#0D1B38'))

    # Branded blue field with restrained chat-inspired geometry.
    $blueBrush = New-Object System.Drawing.SolidBrush([System.Drawing.ColorTranslator]::FromHtml('#2FA8EA'))
    $graphics.FillRectangle($blueBrush, 0, 0, 394, $height)

    $accentBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(28, 255, 255, 255))
    $graphics.FillEllipse($accentBrush, -105, -85, 360, 360)
    $graphics.FillEllipse($accentBrush, 225, 315, 250, 250)

    $bubblePen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(36, 255, 255, 255), 3)
    $graphics.DrawEllipse($bubblePen, 765, -120, 330, 330)
    $graphics.DrawEllipse($bubblePen, 845, 335, 190, 190)

    $shadowBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(42, 0, 0, 0))
    $graphics.FillEllipse($shadowBrush, 73, 126, 250, 250)

    $icon = [System.Drawing.Image]::FromFile($iconPath)
    try {
        $graphics.DrawImage($icon, 62, 114, 250, 250)
    }
    finally {
        $icon.Dispose()
    }

    $titleFont = New-Object System.Drawing.Font('Segoe UI', 59, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
    $taglineFont = New-Object System.Drawing.Font('Segoe UI', 26, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
    $whiteBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
    $mutedBrush = New-Object System.Drawing.SolidBrush([System.Drawing.ColorTranslator]::FromHtml('#D7E6FA'))

    $graphics.DrawString('Freedom', $titleFont, $whiteBrush, 446, 176)
    $graphics.DrawString('Your world of free communication', $taglineFont, $mutedBrush, 449, 257)

    $linePen = New-Object System.Drawing.Pen([System.Drawing.ColorTranslator]::FromHtml('#2FA8EA'), 5)
    $linePen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
    $linePen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
    $graphics.DrawLine($linePen, 450, 311, 595, 311)

    $bitmap.Save($outputPath, [System.Drawing.Imaging.ImageFormat]::Png)
}
finally {
    foreach ($resource in @($linePen, $mutedBrush, $whiteBrush, $taglineFont, $titleFont, $shadowBrush, $bubblePen, $accentBrush, $blueBrush, $graphics, $bitmap)) {
        if ($null -ne $resource) { $resource.Dispose() }
    }
}

Write-Output $outputPath
