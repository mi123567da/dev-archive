# 桌面图标 → Start11 Tools 分组
param([switch]$Silent)
$ErrorActionPreference = 'Stop'
try {
    $desktop = [Environment]::GetFolderPath('Desktop')
    $regPath = 'HKCU:\Software\Stardock\Start8\Start8.ini\GroupContents11\GRP2001'

    # 1. 收集桌面图标（桌面根目录 + 桌面\桌面图标 文件夹）
    $icons = @()
    $icons += Get-ChildItem -Path $desktop -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Extension -in '.lnk','.url' -and $_.Name -notlike '*整理桌面*' }
    $subFolder = Join-Path $desktop '桌面图标'
    if (Test-Path $subFolder) {
        $icons += Get-ChildItem -Path $subFolder -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Extension -in '.lnk','.url' }
    }
    $icons = $icons | Sort-Object Name -Unique

    # 2. 读取 Tools 分组现有条目
    $maxSeq = 0
    $knownPaths = @{}
    if (Test-Path $regPath) {
        $key = Get-Item -Path $regPath
        $existing = @($key.GetValueNames() | Where-Object { $_ -match '^\d+$' })
        foreach ($vn in $existing) {
            $v = (Get-ItemProperty -Path $regPath -Name $vn).$vn
            $parts = $v -split '\|'
            if ($parts.Count -ge 8) {
                $seq = 0
                if ([int]::TryParse($parts[7], [ref]$seq)) { if ($seq -gt $maxSeq) { $maxSeq = $seq } }
                $knownPaths[$parts[0]] = $true
            }
        }
    }

    # 3. 过滤出不在分组里的新图标
    $newItems = @()
    foreach ($ic in $icons) {
        $full = $ic.FullName
        if (-not $knownPaths.ContainsKey($full)) { $newItems += $full }
    }

    # 4. 追加写入（6 列网格自动排位）
    if ($newItems.Count -gt 0) {
        if (-not (Test-Path $regPath)) { New-Item -Path $regPath | Out-Null }
        $seq = $maxSeq + 1
        foreach ($p in $newItems) {
            $col = ($seq - 1) % 6
            $row = [math]::Floor(($seq - 1) / 6)
            $val = "$p|-1|0|$col|$row|-1||$seq|0|0|-1"
            New-ItemProperty -Path $regPath -Name (($seq - 1).ToString()) -Value $val -PropertyType String -Force | Out-Null
            $seq++
        }
    }

    # 5. 提示
    $msg = "已添加 $($newItems.Count) 个桌面图标到 Start11「Tools」分组（现有 $($maxSeq) 个，总计 $($maxSeq + $newItems.Count) 个）。`n`n按 Win 键打开开始菜单即可看到。"
    if ($Silent) {
        Write-Output "OK added=$($newItems.Count) total=$($maxSeq + $newItems.Count)"
    } else {
        Add-Type -AssemblyName System.Windows.Forms
        [System.Windows.Forms.MessageBox]::Show($msg, '完成', 'OK', 'Information')
    }
} catch {
    if ($Silent) { Write-Output "ERROR: $($_.Exception.Message)"; exit 1 }
    Add-Type -AssemblyName System.Windows.Forms
    [System.Windows.Forms.MessageBox]::Show("出错了：$($_.Exception.Message)", '失败', 'OK', 'Error')
}
