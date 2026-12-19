Set-StrictMode -Version 2.0

function Get-DesktopCandidate {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $DesktopPath,
        [Parameter(Mandatory)] [string] $OrganizerShortcutName
    )

    Get-ChildItem -Force -LiteralPath $DesktopPath -ErrorAction Stop |
        Where-Object {
            $_.Name -ne 'desktop.ini' -and
            $_.Name -ne $OrganizerShortcutName
        }
}

function Get-AvailableDestinationPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $DestinationDirectory,
        [Parameter(Mandatory)] [string] $Name,
        [switch] $Directory
    )

    $candidate = Join-Path $DestinationDirectory $Name
    if (-not (Test-Path -LiteralPath $candidate)) { return $candidate }

    if ($Directory) {
        $baseName = $Name
        $extension = ''
    }
    else {
        $baseName = [IO.Path]::GetFileNameWithoutExtension($Name)
        $extension = [IO.Path]::GetExtension($Name)
    }

    for ($number = 2; ; $number++) {
        $candidate = Join-Path $DestinationDirectory ("{0} ({1}){2}" -f $baseName, $number, $extension)
        if (-not (Test-Path -LiteralPath $candidate)) { return $candidate }
    }
}

function New-Start11PinValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [int] $Column,
        [Parameter(Mandatory)] [int] $Row,
        [Parameter(Mandatory)] [int] $Order
    )

    '{0}|-1|0|{1}|{2}|-1||{3}|0|0|-1' -f $Path, $Column, $Row, $Order
}

function Get-NormalizedPinPath {
    param([Parameter(Mandatory)] [string] $Path)

    $expanded = [Environment]::ExpandEnvironmentVariables($Path)
    try { $expanded = [IO.Path]::GetFullPath($expanded) } catch { }
    $expanded.TrimEnd([char[]]'\/').ToUpperInvariant()
}

function Test-EquivalentPinPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Left,
        [Parameter(Mandatory)] [string] $Right
    )

    (Get-NormalizedPinPath $Left) -eq (Get-NormalizedPinPath $Right)
}

function Update-Start11PinPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Value,
        [Parameter(Mandatory)] [string] $OldRoot,
        [Parameter(Mandatory)] [string] $NewRoot
    )

    $separator = $Value.IndexOf('|')
    if ($separator -lt 0) { return $Value }

    $pinPath = $Value.Substring(0, $separator)
    $metadata = $Value.Substring($separator)
    $expandedPin = [Environment]::ExpandEnvironmentVariables($pinPath).TrimEnd([char[]]'\/')
    $expandedOld = [Environment]::ExpandEnvironmentVariables($OldRoot).TrimEnd([char[]]'\/')

    if ($expandedPin.Equals($expandedOld, [StringComparison]::OrdinalIgnoreCase)) {
        return $NewRoot + $metadata
    }

    $prefix = $expandedOld + [IO.Path]::DirectorySeparatorChar
    if ($expandedPin.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
        $relative = $expandedPin.Substring($prefix.Length)
        return (Join-Path $NewRoot $relative) + $metadata
    }

    $Value
}

function Get-NextStart11Slot {
    [CmdletBinding()]
    param(
        [string[]] $Values = @(),
        [ValidateRange(1, 100)] [int] $ColumnCount = 6
    )

    $occupied = @{}
    $maximumOrder = 0
    foreach ($value in $Values) {
        $parts = $value -split '\|', -1
        if ($parts.Count -lt 8) { continue }

        $column = 0
        $row = 0
        $order = 0
        if ([int]::TryParse($parts[3], [ref]$column) -and [int]::TryParse($parts[4], [ref]$row)) {
            $occupied["$column,$row"] = $true
        }
        if ([int]::TryParse($parts[7], [ref]$order) -and $order -gt $maximumOrder) {
            $maximumOrder = $order
        }
    }

    for ($row = 0; ; $row++) {
        for ($column = 0; $column -lt $ColumnCount; $column++) {
            if (-not $occupied.ContainsKey("$column,$row")) {
                return [pscustomobject]@{
                    Column = $column
                    Row = $row
                    Order = $maximumOrder + 1
                }
            }
        }
    }
}

function Find-Start11GroupId {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string[]] $GroupValues,
        [Parameter(Mandatory)] [string] $GroupName
    )

    foreach ($value in $GroupValues) {
        $parts = $value -split '\|', -1
        if ($parts.Count -ge 2 -and $parts[1].Trim().Equals($GroupName, [StringComparison]::OrdinalIgnoreCase)) {
            return $parts[0].Trim()
        }
    }

    $null
}

function Get-Start11PinPath {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Value)

    $separator = $Value.IndexOf('|')
    if ($separator -lt 0) { return $Value }
    $Value.Substring(0, $separator)
}

Export-ModuleMember -Function @(
    'Get-DesktopCandidate',
    'Get-AvailableDestinationPath',
    'New-Start11PinValue',
    'Test-EquivalentPinPath',
    'Update-Start11PinPath',
    'Get-NextStart11Slot',
    'Find-Start11GroupId',
    'Get-Start11PinPath'
)
