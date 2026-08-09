<#
.SYNOPSIS
    Extracts the exception record from a minidump without a debugger.

.DESCRIPTION
    There is no .NET SDK and no Debugging Tools for Windows on this machine, so
    cdb/WinDbg are not available. hmw-mod writes dumps to %LOCALAPPDATA%\CrashDumps
    and those contain enough memory to recover what the process actually threw.

    For an MSVC C++ exception (0xE06D7363) the ExceptionInformation array is:

        [0]  magic, 0x19930520
        [1]  address of the thrown object
        [2]  address of the ThrowInfo describing it
        [3]  image base; on x64 every pointer inside ThrowInfo is a 32-bit RVA
             relative to this

    Walking ThrowInfo -> CatchableTypeArray -> CatchableType -> TypeDescriptor
    yields the decorated type name such as ".?AVruntime_error@std@@". That only
    works if the image's .rdata was captured, which a dump built on MemoryList
    rather than Memory64List often omits, so the object itself is dumped as a
    fallback: the vtable pointer identifies the owning module even when the type
    name is unavailable.

.PARAMETER Path
    The .dmp file. Defaults to the newest hmw-mod dump.

.PARAMETER Modules
    Also list the loaded modules around the faulting address.

.EXAMPLE
    .\tools\Read-CrashException.ps1
    .\tools\Read-CrashException.ps1 -Path C:\...\hmw-mod.exe.17100.dmp -Modules
#>
[CmdletBinding()]
param(
    [string] $Path,
    [switch] $Modules,
    [string] $DumpAt,
    [string] $FindText,
    [string] $Exe,
    [switch] $Stack
)

$ErrorActionPreference = 'Stop'

if (-not $Path) {
    $newest = Get-ChildItem "$env:LOCALAPPDATA\CrashDumps" -Filter 'hmw-mod.exe.*.dmp' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $newest) { throw 'No hmw-mod dump found and no -Path given.' }
    $Path = $newest.FullName
}

$fs = [IO.File]::OpenRead($Path)
$br = New-Object IO.BinaryReader($fs)

try {
    if ($br.ReadUInt32() -ne 0x504D444D) { throw "Not a minidump: $Path" }
    $null = $br.ReadUInt32()
    $streamCount = $br.ReadUInt32()
    $dirRva      = $br.ReadUInt32()

    $streams = @{}
    $fs.Position = $dirRva
    for ($i = 0; $i -lt $streamCount; $i++) {
        $t = $br.ReadUInt32(); $sz = $br.ReadUInt32(); $rva = $br.ReadUInt32()
        if ($sz -gt 0) { $streams[[int]$t] = @{ Size = $sz; Rva = $rva } }
    }

    # --- memory ranges -----------------------------------------------------
    $ranges = New-Object System.Collections.Generic.List[object]
    if ($streams.ContainsKey(9)) {
        $fs.Position = $streams[9].Rva
        $n = $br.ReadUInt64(); $baseRva = $br.ReadUInt64(); $off = [int64]$baseRva
        for ($i = 0; $i -lt [int64]$n; $i++) {
            $s = $br.ReadUInt64(); $z = $br.ReadUInt64()
            $ranges.Add([pscustomobject]@{ Start = $s; Size = $z; Off = $off }) | Out-Null
            $off += [int64]$z
        }
    }
    elseif ($streams.ContainsKey(5)) {
        $fs.Position = $streams[5].Rva
        $n = $br.ReadUInt32()
        for ($i = 0; $i -lt [int64]$n; $i++) {
            $s = $br.ReadUInt64(); $z = $br.ReadUInt32(); $r = $br.ReadUInt32()
            $ranges.Add([pscustomobject]@{ Start = $s; Size = [uint64]$z; Off = [int64]$r }) | Out-Null
        }
    }

    function Read-VA([uint64] $va, [int] $len) {
        foreach ($r in $ranges) {
            if ($va -ge $r.Start -and $va -lt ($r.Start + $r.Size)) {
                $d = [int64]($va - $r.Start)
                $avail = [int64]$r.Size - $d
                if ($avail -le 0) { return $null }
                if ($len -gt $avail) { $len = [int]$avail }
                $fs.Position = $r.Off + $d
                return $br.ReadBytes($len)
            }
        }
        return $null
    }
    function Read-U32([uint64] $va) { $b = Read-VA $va 4; if ($b -and $b.Length -eq 4) { [BitConverter]::ToUInt32($b,0) } else { $null } }
    function Read-U64([uint64] $va) { $b = Read-VA $va 8; if ($b -and $b.Length -eq 8) { [BitConverter]::ToUInt64($b,0) } else { $null } }
    function Read-Str([uint64] $va) {
        $b = Read-VA $va 400
        if (-not $b) { return $null }
        $z = [Array]::IndexOf($b, [byte]0)
        if ($z -lt 0) { $z = $b.Length }
        if ($z -le 0) { return '' }
        [Text.Encoding]::ASCII.GetString($b, 0, $z)
    }

    # --- modules -----------------------------------------------------------
    # MINIDUMP_MODULE is 108 bytes: base(8) size(4) checksum(4) stamp(4)
    # nameRva(4) VS_FIXEDFILEINFO(52) CvRecord(8) MiscRecord(8) reserved(16)
    $mods = New-Object System.Collections.Generic.List[object]
    if ($streams.ContainsKey(4)) {
        $fs.Position = $streams[4].Rva
        $mc = $br.ReadUInt32()
        $recStart = $fs.Position
        for ($i = 0; $i -lt [int64]$mc; $i++) {
            $fs.Position = $recStart + ($i * 108)
            $base = $br.ReadUInt64(); $size = $br.ReadUInt32()
            $null = $br.ReadUInt32(); $null = $br.ReadUInt32()
            $nameRva = $br.ReadUInt32()
            $name = '?'
            if ($nameRva -gt 0 -and $nameRva -lt $fs.Length) {
                $fs.Position = $nameRva
                $len = $br.ReadUInt32()
                if ($len -gt 0 -and $len -lt 1024) {
                    $raw = [Text.Encoding]::Unicode.GetString($br.ReadBytes([int]$len))
                    if ($raw) { $name = $raw.Substring($raw.LastIndexOf('\') + 1) }
                }
            }
            $mods.Add([pscustomobject]@{ Base = $base; Size = [uint64]$size; Name = $name }) | Out-Null
        }
    }
    function Resolve-Addr([uint64] $va) {
        foreach ($m in $mods) {
            if ($va -ge $m.Base -and $va -lt ($m.Base + $m.Size)) { return ('{0}+0x{1:X}' -f $m.Name, ($va - $m.Base)) }
        }
        return 'unmapped'
    }

    # --- exception ---------------------------------------------------------
    if (-not $streams.ContainsKey(6)) { throw 'No exception stream in this dump.' }
    $fs.Position = $streams[6].Rva
    $threadId = $br.ReadUInt32(); $null = $br.ReadUInt32()
    $code = $br.ReadUInt32(); $null = $br.ReadUInt32()
    $null = $br.ReadUInt64()
    $addr = $br.ReadUInt64()
    $nParams = $br.ReadUInt32(); $null = $br.ReadUInt32()
    $p = @(); for ($i = 0; $i -lt 15; $i++) { $p += $br.ReadUInt64() }

    # A PowerShell literal like 0xE06D7363 has the high bit set so it parses as a
    # negative Int32 and never matches the UInt32 read from the dump. Compare text.
    $codeHex = '{0:X8}' -f $code

    Write-Host ''
    Write-Host ('dump            : {0}' -f (Split-Path $Path -Leaf))
    Write-Host ('modules loaded  : {0}' -f $mods.Count)
    Write-Host ('memory ranges   : {0}' -f $ranges.Count)
    Write-Host ('exception code  : 0x{0}' -f $codeHex)
    Write-Host ('exception addr  : 0x{0:X}  ({1})' -f $addr, (Resolve-Addr $addr))
    Write-Host ('faulting thread : {0}' -f $threadId)

    if ($codeHex -eq 'E06D7363' -and $nParams -ge 3) {
        $obj = $p[1]; $ti = $p[2]; $imageBase = if ($nParams -ge 4) { $p[3] } else { [uint64]0 }
        Write-Host ''
        Write-Host '--- C++ exception ---'
        Write-Host ('thrown object   : 0x{0:X}  ({1})' -f $obj, (Resolve-Addr $obj))
        Write-Host ('ThrowInfo       : 0x{0:X}  ({1})' -f $ti, (Resolve-Addr $ti))
        Write-Host ('image base      : 0x{0:X}  ({1})' -f $imageBase, (Resolve-Addr $imageBase))

        $ctaRva = Read-U32 ($ti + 12)
        if ($ctaRva) {
            $cta = $imageBase + $ctaRva
            $count = Read-U32 $cta
            if ($count -and $count -lt 32) {
                for ($i = 0; $i -lt $count; $i++) {
                    $ctRva = Read-U32 ($cta + 4 + (4 * $i)); if (-not $ctRva) { continue }
                    $tdRva = Read-U32 ($imageBase + $ctRva + 4); if (-not $tdRva) { continue }
                    Write-Host ('   type[{0}]      : {1}' -f $i, (Read-Str ($imageBase + $tdRva + 16)))
                }
            }
        } else {
            Write-Host 'type name       : ThrowInfo memory not captured in this dump'

            # ThrowInfo and the type descriptors live in .rdata, which is static
            # data, so when the dump omits them the same bytes can be read out of
            # the image on disk at the same RVAs.
            if ($Exe) {
                Write-Host ''
                Write-Host ('reading type from image on disk: {0}' -f (Split-Path $Exe -Leaf))
                $eb = [IO.File]::ReadAllBytes($Exe)
                $pe = [BitConverter]::ToInt32($eb, 0x3C)
                $nSec = [BitConverter]::ToUInt16($eb, $pe + 6)
                $optSize = [BitConverter]::ToUInt16($eb, $pe + 20)
                $secStart = $pe + 24 + $optSize
                $secs = @()
                for ($i = 0; $i -lt $nSec; $i++) {
                    $o = $secStart + ($i * 40)
                    $secs += [pscustomobject]@{
                        VA  = [BitConverter]::ToUInt32($eb, $o + 12)
                        VSz = [BitConverter]::ToUInt32($eb, $o + 8)
                        Raw = [BitConverter]::ToUInt32($eb, $o + 20)
                        RSz = [BitConverter]::ToUInt32($eb, $o + 16)
                    }
                }
                function RvaToOff([uint32] $rva) {
                    foreach ($s in $secs) {
                        if ($rva -ge $s.VA -and $rva -lt ($s.VA + [Math]::Max($s.VSz, $s.RSz))) {
                            return [int]($s.Raw + ($rva - $s.VA))
                        }
                    }
                    return -1
                }
                function FileStr([uint32] $rva) {
                    $o = RvaToOff $rva; if ($o -lt 0) { return $null }
                    $e = $o; while ($e -lt $eb.Length -and $eb[$e] -ne 0) { $e++ }
                    [Text.Encoding]::ASCII.GetString($eb, $o, $e - $o)
                }

                $tiRva = [uint32]($ti - $imageBase)
                $tiOff = RvaToOff $tiRva
                if ($tiOff -lt 0) { Write-Host '  ThrowInfo RVA not inside any section' }
                else {
                    $ctaRvaF = [BitConverter]::ToUInt32($eb, $tiOff + 12)
                    $ctaOff = RvaToOff $ctaRvaF
                    if ($ctaOff -lt 0) { Write-Host '  CatchableTypeArray RVA not inside any section' }
                    else {
                        $cnt = [BitConverter]::ToInt32($eb, $ctaOff)
                        Write-Host ('  catchable types : {0}' -f $cnt)
                        for ($i = 0; $i -lt [Math]::Min($cnt, 16); $i++) {
                            $ctRva = [BitConverter]::ToUInt32($eb, $ctaOff + 4 + (4 * $i))
                            $ctOff = RvaToOff $ctRva; if ($ctOff -lt 0) { continue }
                            $tdRva = [BitConverter]::ToUInt32($eb, $ctOff + 4)
                            Write-Host ('   type[{0}]      : {1}' -f $i, (FileStr ([uint32]($tdRva + 16))))
                        }
                    }
                }
            }
        }

        $b = Read-VA $obj 64
        if ($b) {
            Write-Host ''
            Write-Host 'thrown object bytes:'
            for ($i = 0; $i -lt $b.Length; $i += 16) {
                $end = [Math]::Min($i + 15, $b.Length - 1)
                $hex = ($b[$i..$end] | ForEach-Object { $_.ToString('x2') }) -join ' '
                $asc = -join ($b[$i..$end] | ForEach-Object { if ($_ -ge 32 -and $_ -lt 127) { [char]$_ } else { '.' } })
                Write-Host ('  +{0:d2}  {1,-47}  {2}' -f $i, $hex, $asc)
            }
            $vf = [BitConverter]::ToUInt64($b, 0)
            Write-Host ('vftable         : 0x{0:X}  ({1})' -f $vf, (Resolve-Addr $vf))
            for ($o = 8; $o -le 40; $o += 8) {
                if (($o + 8) -gt $b.Length) { break }
                $q = [BitConverter]::ToUInt64($b, $o)
                if ($q -gt 0x10000) {
                    $s = Read-Str $q
                    if ($s -and $s -match '^[ -~]{2,}$') { Write-Host ('  +{0,-2} -> "{1}"' -f $o, $s) }
                }
            }
        }
    }
    elseif ($codeHex -eq 'C0000005' -and $nParams -ge 2) {
        $kind = switch ($p[0]) { 0 { 'read' } 1 { 'write' } 8 { 'execute' } default { "op $($p[0])" } }
        Write-Host ''
        Write-Host ('ACCESS VIOLATION: {0} at 0x{1:X}  ({2})' -f $kind, $p[1], (Resolve-Addr $p[1]))
        if ($p[0] -eq 8) { Write-Host '  executing unmapped memory: jumped to a target that was never validly allocated' }
    }

    # A real stack walk needs unwind data and symbols. Scanning the faulting
    # thread's stack for values that land inside a module's code is cruder, and
    # includes stale frames, but it is enough to identify which function threw.
    if ($Stack) {
        if (-not $streams.ContainsKey(3)) { Write-Host 'no thread list in dump' }
        else {
            $fs.Position = $streams[3].Rva
            $tc = $br.ReadUInt32()
            $tStart = $fs.Position
            $found = $null
            for ($i = 0; $i -lt [int64]$tc; $i++) {
                $fs.Position = $tStart + ($i * 48)
                $tid = $br.ReadUInt32()
                $null = $br.ReadUInt32(); $null = $br.ReadUInt32(); $null = $br.ReadUInt32()
                $null = $br.ReadUInt64()
                $stkStart = $br.ReadUInt64(); $stkSize = $br.ReadUInt32(); $stkRva = $br.ReadUInt32()
                if ($tid -eq $threadId) { $found = [pscustomobject]@{ Start = $stkStart; Size = $stkSize; Rva = $stkRva }; break }
            }
            Write-Host ''
            if (-not $found) { Write-Host ('faulting thread {0} not in thread list' -f $threadId) }
            else {
                Write-Host ('--- stack scan, thread {0}, 0x{1:X} .. 0x{2:X} ---' -f $threadId, $found.Start, ($found.Start + $found.Size))
                $fs.Position = $found.Rva
                $sb = $br.ReadBytes([int]$found.Size)
                $last = ''
                $n = 0
                for ($o = 0; $o + 8 -le $sb.Length; $o += 8) {
                    $v = [BitConverter]::ToUInt64($sb, $o)
                    if ($v -lt 0x10000) { continue }
                    $r = Resolve-Addr $v
                    if ($r -eq 'unmapped') { continue }
                    if ($r -eq $last) { continue }
                    $last = $r
                    Write-Host ('  0x{0:X16}  {1}' -f $v, $r)
                    $n++
                    if ($n -ge 60) { Write-Host '  ...'; break }
                }
            }
        }
    }

    if ($DumpAt) {
        $va = [Convert]::ToUInt64(($DumpAt -replace '^0x', ''), 16)
        $b = Read-VA $va 256
        Write-Host ''
        if (-not $b) { Write-Host ('0x{0:X} is not in any captured range' -f $va) }
        else {
            Write-Host ('memory at 0x{0:X}  ({1}):' -f $va, (Resolve-Addr $va))
            for ($i = 0; $i -lt $b.Length; $i += 16) {
                $end = [Math]::Min($i + 15, $b.Length - 1)
                $hex = ($b[$i..$end] | ForEach-Object { $_.ToString('x2') }) -join ' '
                $asc = -join ($b[$i..$end] | ForEach-Object { if ($_ -ge 32 -and $_ -lt 127) { [char]$_ } else { '.' } })
                Write-Host ('  +{0:d3}  {1,-47}  {2}' -f $i, $hex, $asc)
            }
        }
    }

    # Brute-force scan of every captured range. Slow, but the only way to find a
    # message when the dump omitted the .rdata that would name the type.
    if ($FindText) {
        Write-Host ''
        Write-Host ("searching {0:N0} ranges for '{1}'..." -f $ranges.Count, $FindText)
        $needle = [Text.Encoding]::ASCII.GetBytes($FindText)
        $hits = 0
        foreach ($r in $ranges) {
            if ($r.Size -gt 8MB) { continue }
            $fs.Position = $r.Off
            $buf = $br.ReadBytes([int]$r.Size)
            $txt = [Text.Encoding]::ASCII.GetString($buf)
            $idx = 0
            while (($idx = $txt.IndexOf($FindText, $idx, [StringComparison]::OrdinalIgnoreCase)) -ge 0) {
                $s = [Math]::Max(0, $idx - 60); $len = [Math]::Min(200, $txt.Length - $s)
                $ctx = ($txt.Substring($s, $len) -replace '[^\x20-\x7E]', '.')
                Write-Host ('  0x{0:X}  {1}' -f ($r.Start + $idx), $ctx)
                $idx += $needle.Length; $hits++
                if ($hits -ge 25) { break }
            }
            if ($hits -ge 25) { break }
        }
        if ($hits -eq 0) { Write-Host '  no match' }
    }

    if ($Modules) {
        Write-Host ''
        Write-Host 'modules:'
        $mods | Sort-Object Base | ForEach-Object { Write-Host ('  0x{0:X16}  {1,10:N0}  {2}' -f $_.Base, $_.Size, $_.Name) }
    }
    Write-Host ''
}
finally { $br.Close(); $fs.Close() }
