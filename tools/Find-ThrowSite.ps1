<#
.SYNOPSIS
    Locates the code that throws a given ThrowInfo and recovers the nearby string
    constants, which is where the error message text lives.

.DESCRIPTION
    Read-CrashException.ps1 identifies which ThrowInfo a crash used, but the
    message itself lives on the heap and hmw-mod's dumps do not capture it. The
    message text is still recoverable statically: _CxxThrowException is called as

        lea  rdx, [rip + ThrowInfo]
        lea  rcx, [rsp + object]
        call _CxxThrowException

    so scanning .text for a RIP-relative LEA whose target is the ThrowInfo RVA
    finds every throw site that uses it. The format string handed to
    std::runtime_error is loaded by another RIP-relative LEA a short distance
    earlier, so dumping the string constants referenced just before the throw
    recovers the message.

.PARAMETER Exe
    The image to scan.

.PARAMETER ThrowInfoRva
    RVA of the ThrowInfo, as reported by Read-CrashException.ps1.

.PARAMETER Back
    How many bytes before the throw to search for string references.

.EXAMPLE
    .\tools\Find-ThrowSite.ps1 -Exe C:\...\hmw-mod.exe -ThrowInfoRva 0x8CF3D0
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Exe,
    [Parameter(Mandatory)] [string] $ThrowInfoRva,
    [int] $Back = 400
)

$ErrorActionPreference = 'Stop'
$target = [Convert]::ToUInt32(($ThrowInfoRva -replace '^0x', ''), 16)

$b  = [IO.File]::ReadAllBytes($Exe)
$pe = [BitConverter]::ToInt32($b, 0x3C)
$nSec    = [BitConverter]::ToUInt16($b, $pe + 6)
$optSize = [BitConverter]::ToUInt16($b, $pe + 20)
$secStart = $pe + 24 + $optSize

$secs = @()
for ($i = 0; $i -lt $nSec; $i++) {
    $o = $secStart + ($i * 40)
    $nameBytes = $b[$o..($o + 7)]
    $z = [Array]::IndexOf($nameBytes, [byte]0); if ($z -lt 0) { $z = 8 }
    $secs += [pscustomobject]@{
        Name = [Text.Encoding]::ASCII.GetString($nameBytes, 0, $z)
        VA   = [BitConverter]::ToUInt32($b, $o + 12)
        VSz  = [BitConverter]::ToUInt32($b, $o + 8)
        Raw  = [BitConverter]::ToUInt32($b, $o + 20)
        RSz  = [BitConverter]::ToUInt32($b, $o + 16)
    }
}
$secs | ForEach-Object { Write-Verbose ('section {0,-8} VA 0x{1:X8} size 0x{2:X}' -f $_.Name, $_.VA, $_.VSz) }

function RvaToOff([uint32] $rva) {
    foreach ($s in $secs) {
        if ($rva -ge $s.VA -and $rva -lt ($s.VA + [Math]::Max($s.VSz, $s.RSz))) { return [int]($s.Raw + ($rva - $s.VA)) }
    }
    return -1
}
function StrAt([uint32] $rva) {
    $o = RvaToOff $rva; if ($o -lt 0 -or $o -ge $b.Length) { return $null }
    $e = $o; $max = [Math]::Min($b.Length, $o + 300)
    while ($e -lt $max -and $b[$e] -ne 0) { $e++ }
    $len = $e - $o
    if ($len -lt 4) { return $null }
    $s = [Text.Encoding]::ASCII.GetString($b, $o, $len)
    if ($s -match '^[\x20-\x7E]+$') { return $s }
    return $null
}

$text = $secs | Where-Object Name -eq '.text' | Select-Object -First 1
if (-not $text) { throw 'no .text section' }

Write-Host ''
Write-Host ('scanning .text (0x{0:X} bytes) for RIP-relative LEAs targeting RVA 0x{1:X}...' -f $text.VSz, $target)

# Collect every RIP-relative LEA once: 48/4C 8D modrm(mod=00, rm=101) disp32.
$leas = New-Object System.Collections.Generic.List[object]
$start = [int]$text.Raw
$end   = [int]($text.Raw + $text.RSz) - 7
for ($i = $start; $i -lt $end; $i++) {
    $b0 = $b[$i]
    if ($b0 -ne 0x48 -and $b0 -ne 0x4C) { continue }
    if ($b[$i + 1] -ne 0x8D) { continue }
    if (($b[$i + 2] -band 0xC7) -ne 0x05) { continue }
    $disp = [BitConverter]::ToInt32($b, $i + 3)
    $rva  = [uint32]($text.VA + ($i - $text.Raw))
    $tgt  = [int64]$rva + 7 + $disp
    if ($tgt -lt 0) { continue }
    $leas.Add([pscustomobject]@{ Rva = $rva; Target = [uint32]$tgt }) | Out-Null
}
Write-Host ('  {0:N0} RIP-relative LEAs found' -f $leas.Count)

$sites = $leas | Where-Object Target -eq $target
Write-Host ('  {0} reference(s) to the ThrowInfo' -f @($sites).Count)

foreach ($s in $sites) {
    Write-Host ''
    Write-Host ('=== throw site at hmw-mod.exe+0x{0:X} ===' -f $s.Rva)
    $lo = $s.Rva - $Back
    $near = $leas | Where-Object { $_.Rva -ge $lo -and $_.Rva -le $s.Rva } | Sort-Object Rva
    $seen = @{}
    foreach ($n in $near) {
        $str = StrAt $n.Target
        if ($str -and -not $seen.ContainsKey($str)) {
            $seen[$str] = $true
            Write-Host ('  +0x{0:X}  (-{1,3} bytes)  "{2}"' -f $n.Rva, ($s.Rva - $n.Rva), $str)
        }
    }
    if ($seen.Count -eq 0) { Write-Host ('  no printable string constants within {0} bytes' -f $Back) }
}
Write-Host ''
