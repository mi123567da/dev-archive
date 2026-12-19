$ErrorActionPreference = 'Stop'

$modulePath = Join-Path (Split-Path -Parent $PSScriptRoot) 'DesktopToStart11.psm1'
Import-Module $modulePath -Force

$script:Passed = 0
$script:Failed = 0

function Assert-Equal {
    param($Expected, $Actual, [string]$Message)
    if ($Expected -ne $Actual) {
        throw "$Message`nExpected: <$Expected>`nActual:   <$Actual>"
    }
}

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

function Test-Case {
    param([string]$Name, [scriptblock]$Body)
    try {
        & $Body
        $script:Passed++
        Write-Host "PASS $Name" -ForegroundColor Green
    }
    catch {
        $script:Failed++
        Write-Host "FAIL $Name" -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor Red
    }
}

$testRoot = Join-Path ([IO.Path]::GetTempPath()) ("DesktopToStart11.Tests.{0}" -f [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testRoot | Out-Null

try {
    Test-Case 'desktop scan excludes metadata and the organizer shortcut' {
        $desktop = Join-Path $testRoot 'Desktop'
        New-Item -ItemType Directory -Path $desktop | Out-Null
        New-Item -ItemType File -Path (Join-Path $desktop 'document.txt') | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $desktop 'folder') | Out-Null
        New-Item -ItemType File -Path (Join-Path $desktop 'link.lnk') | Out-Null
        New-Item -ItemType File -Path (Join-Path $desktop 'desktop.ini') | Out-Null
        New-Item -ItemType File -Path (Join-Path $desktop '整理桌面到Start11.lnk') | Out-Null

        $names = @(Get-DesktopCandidate -DesktopPath $desktop -OrganizerShortcutName '整理桌面到Start11.lnk' | Select-Object -ExpandProperty Name)
        Assert-Equal 3 $names.Count 'Only user content should be selected.'
        Assert-True ($names -contains 'document.txt') 'File was not selected.'
        Assert-True ($names -contains 'folder') 'Folder was not selected.'
        Assert-True ($names -contains 'link.lnk') 'Shortcut was not selected.'
    }

    Test-Case 'destination collision gets a numbered name without overwrite' {
        $destination = Join-Path $testRoot 'Destination'
        New-Item -ItemType Directory -Path $destination | Out-Null
        New-Item -ItemType File -Path (Join-Path $destination 'report.txt') | Out-Null
        New-Item -ItemType File -Path (Join-Path $destination 'report (2).txt') | Out-Null

        $actual = Get-AvailableDestinationPath -DestinationDirectory $destination -Name 'report.txt'
        Assert-Equal (Join-Path $destination 'report (3).txt') $actual 'Collision suffix is incorrect.'
    }

    Test-Case 'pin value uses Start11 layout fields' {
        $actual = New-Start11PinValue -Path '.\Data\item.txt' -Column 2 -Row 4 -Order 9
        Assert-Equal '.\Data\item.txt|-1|0|2|4|-1||9|0|0|-1' $actual 'Pin serialization is incorrect.'
    }

    Test-Case 'pin path replacement preserves layout metadata' {
        $value = '源目录\旧 分组\设计稿\中文 示例.lnk|-1|0|2|4|-1||9|0|0|-1'
        $actual = Update-Start11PinPath -Value $value -OldRoot '源目录\旧 分组' -NewRoot '目标目录\新 分组'
        Assert-Equal '目标目录\新 分组\设计稿\中文 示例.lnk|-1|0|2|4|-1||9|0|0|-1' $actual 'Nested pin path was not rewritten.'
    }

    Test-Case 'path comparison expands environment variables and ignores case' {
        $previous = $env:DESKTOP_TO_START11_TEST
        $env:DESKTOP_TO_START11_TEST = '.\Data'
        try {
            Assert-True (Test-EquivalentPinPath -Left '%DESKTOP_TO_START11_TEST%\Item.txt' -Right '.\data\ITEM.txt') 'Equivalent paths were not detected.'
        }
        finally {
            $env:DESKTOP_TO_START11_TEST = $previous
        }
    }

    Test-Case 'next slot fills the first free cell and increments order' {
        $values = @(
            '.\A|-1|0|0|0|-1||1|0|0|-1',
            '.\B|-1|0|2|0|-1||3|0|0|-1'
        )
        $slot = Get-NextStart11Slot -Values $values -ColumnCount 6
        Assert-Equal 1 $slot.Column 'Wrong free column.'
        Assert-Equal 0 $slot.Row 'Wrong free row.'
        Assert-Equal 4 $slot.Order 'Wrong next order.'
    }

    Test-Case 'Tools group lookup tolerates Start11 padding and case' {
        $groupValues = @(
            'GRP2001| TOOLS|0|0|0|0|0|1|0|0||0||9999|0|0||-1|',
            'GRP2004|RVC|3|0|0|0|0|0|0|0||0||9999|0|0||-1|'
        )
        $actual = Find-Start11GroupId -GroupValues $groupValues -GroupName 'Tools'
        Assert-Equal 'GRP2001' $actual 'Tools group ID was not found.'
    }

    Test-Case 'pin value exposes only the leading path' {
        $actual = Get-Start11PinPath -Value '.\Data\Item.txt|-1|0|2|4|-1||9|0|0|-1'
        Assert-Equal '.\Data\Item.txt' $actual 'Pin path extraction is incorrect.'
    }

    Test-Case 'integration moves desktop content, rewrites nested pins, and is idempotent' {
        $caseRoot = Join-Path $testRoot 'Integration'
        $desktop = Join-Path $caseRoot 'Desktop'
        $destination = Join-Path $caseRoot 'Destination'
        New-Item -ItemType Directory -Path $desktop | Out-Null
        New-Item -ItemType File -Path (Join-Path $desktop 'note.txt') | Out-Null
        New-Item -ItemType File -Path (Join-Path $desktop 'launch.lnk') | Out-Null
        $folder = New-Item -ItemType Directory -Path (Join-Path $desktop 'Package')
        New-Item -ItemType File -Path (Join-Path $folder.FullName 'inside.lnk') | Out-Null
        New-Item -ItemType File -Path (Join-Path $desktop 'desktop.ini') | Out-Null
        New-Item -ItemType File -Path (Join-Path $desktop '整理桌面到Start11.lnk') | Out-Null

        $registryRelative = 'Software\DesktopToStart11.Tests.' + [guid]::NewGuid().ToString('N') + '\Start8.ini'
        $registryRoot = 'HKCU:\' + $registryRelative
        try {
            New-Item -Path (Join-Path $registryRoot 'Groups11') -Force | Out-Null
            New-ItemProperty -Path (Join-Path $registryRoot 'Groups11') -Name '0' -Value 'GRP2001| TOOLS|0|0|0|0|0|1|0|0||0||9999|0|0||-1|' -PropertyType String | Out-Null
            $groupKey = Join-Path $registryRoot 'GroupContents11\GRP2001'
            New-Item -Path $groupKey -Force | Out-Null
            $nestedPin = (Join-Path $folder.FullName 'inside.lnk') + '|-1|0|0|0|-1||1|0|0|-1'
            New-ItemProperty -Path $groupKey -Name '0' -Value $nestedPin -PropertyType String | Out-Null

            $runner = Join-Path (Split-Path -Parent $PSScriptRoot) 'Organize-DesktopToStart11.ps1'
            & $runner -DesktopPath $desktop -DestinationDirectory $destination -RegistryRoot $registryRoot -NoPrompt -SkipBackup

            Assert-True (Test-Path -LiteralPath (Join-Path $destination 'note.txt')) 'File was not moved.'
            Assert-True (Test-Path -LiteralPath (Join-Path $destination 'launch.lnk')) 'Shortcut was not moved.'
            Assert-True (Test-Path -LiteralPath (Join-Path $destination 'Package')) 'Folder was not moved.'
            Assert-True (Test-Path -LiteralPath (Join-Path $desktop '整理桌面到Start11.lnk')) 'Organizer shortcut should remain.'

            $firstProperties = Get-ItemProperty -LiteralPath $groupKey
            $firstValues = @($firstProperties.PSObject.Properties | Where-Object Name -Match '^\d+$' | ForEach-Object { [string]$_.Value })
            Assert-Equal 4 $firstValues.Count 'Unexpected pin count after first run.'
            Assert-True (($firstValues | Where-Object { $_ -like "$(Join-Path $destination 'Package\inside.lnk')|*" }).Count -eq 1) 'Nested existing pin was not rewritten.'

            & $runner -DesktopPath $desktop -DestinationDirectory $destination -RegistryRoot $registryRoot -NoPrompt -SkipBackup
            $secondProperties = Get-ItemProperty -LiteralPath $groupKey
            $secondValues = @($secondProperties.PSObject.Properties | Where-Object Name -Match '^\d+$' | ForEach-Object { [string]$_.Value })
            Assert-Equal 4 $secondValues.Count 'Second run created duplicate pins.'
        }
        finally {
            Remove-Item -LiteralPath ('HKCU:\' + ($registryRelative -replace '\\Start8\.ini$', '')) -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
finally {
    Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "`n$($script:Passed) passed, $($script:Failed) failed"
if ($script:Failed -gt 0) { exit 1 }
