param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('auto', 'bump', 'same', 'set', 'stamp')]
    [string]$Mode,

    [string]$Version,

    [string]$Root
)

$ErrorActionPreference = 'Stop'

# $PSScriptRoot is not populated while parameters bind, so resolve it here.
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }

# ---- per-project settings -------------------------------------------
$VersionFile = 'CMakeLists.txt'
$Pattern     = '(?m)^project\(JustViewMD VERSION (\d+\.\d+(?:\.\d+)?)'
$SourcePaths = @('src', 'assets', 'CMakeLists.txt')
$StampFile   = '.version-stamp'
# ---------------------------------------------------------------------

$file  = Join-Path $Root $VersionFile
$stamp = Join-Path $Root $StampFile

$text = [System.IO.File]::ReadAllText($file)
$match = [regex]::Match($text, $Pattern)
if (-not $match.Success) {
    throw "version not found in $file (pattern: $Pattern)"
}
$current = $match.Groups[1].Value

# A fingerprint of the sources that go into the artifact.  Content, not
# timestamps: a checkout, a clone or a restored backup resets timestamps and
# would otherwise look like a change.  The version line is masked out, so
# setting the version by hand does not itself count as a change.
function Get-SourceHash {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $lines = New-Object System.Collections.ArrayList

    foreach ($relative in $SourcePaths) {
        $full = Join-Path $Root $relative
        if (-not (Test-Path $full)) { continue }
        $item = Get-Item $full
        $files = if ($item.PSIsContainer) { @(Get-ChildItem $full -Recurse -File -Force) } else { @($item) }

        foreach ($f in $files) {
            if ($f.Name -eq $StampFile) { continue }
            $relPath = $f.FullName.Substring($Root.Length).TrimStart('\', '/')
            try {
                if ($f.FullName -eq $file) {
                    $masked = [regex]::Replace([System.IO.File]::ReadAllText($f.FullName), $Pattern, 'VERSION')
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes($masked)
                    $hash = [BitConverter]::ToString($sha.ComputeHash($bytes)) -replace '-', ''
                } else {
                    $hash = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
                }
            } catch { continue }   # unreadable right now; the build will say so
            [void]$lines.Add($relPath + ':' + $hash)
        }
    }

    $sorted = ($lines | Sort-Object) -join "`n"
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($sorted)
    return ([BitConverter]::ToString($sha.ComputeHash($bytes)) -replace '-', '')
}

function Set-Version([string]$value) {
    $m = [regex]::Match($text, $Pattern)
    $updated = $text.Substring(0, $m.Groups[1].Index) + $value +
               $text.Substring($m.Groups[1].Index + $m.Groups[1].Length)
    [System.IO.File]::WriteAllText($file, $updated, (New-Object System.Text.UTF8Encoding($false)))
    $script:text = $updated
    $script:current = $value
}

function Step-Last([string]$value) {
    $parts = $value.Split('.')
    $parts[$parts.Length - 1] = [string]([int]$parts[$parts.Length - 1] + 1)
    return ($parts -join '.')
}

switch ($Mode) {
    'stamp' {
        [System.IO.File]::WriteAllText($stamp, (Get-SourceHash))
        break
    }
    'same' { break }
    'set' {
        if ($Version -notmatch '^\d+\.\d+(\.\d+)?$') {
            throw "-Version must look like 1.14 or 1.2.3"
        }
        if ($Version -ne $current) { Set-Version $Version }
        break
    }
    'bump' { Set-Version (Step-Last $current); break }
    'auto' {
        $recorded = if (Test-Path $stamp) { (Get-Content -LiteralPath $stamp -Raw).Trim() } else { '' }
        if ($recorded -ne (Get-SourceHash)) { Set-Version (Step-Last $current) }
        break
    }
}

Write-Output $current
