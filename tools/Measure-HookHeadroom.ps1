<#
.SYNOPSIS
    Measures how much free address space is left within rel32 reach of hmw-mod's
    image, which is the resource its hook allocator runs out of.

.DESCRIPTION
    The startup crash is std::runtime_error("Failed to allocate") thrown by
    hmw-mod's MinHook/asmjit trampoline allocator (see the README). An x64 hook
    patches a rel32 jump, so a trampoline must land within +/-2 GB of the code
    being hooked. The allocator scans that window for a free 64 KB block and
    throws when there is none.

    This walks a live hmw-mod process with VirtualQueryEx and reports what is
    left in that window, so "does a fifth instance make the crash more likely"
    becomes a measurement instead of an argument. Run it with four instances up,
    then with five, and compare.

.PARAMETER ProcessName
    Defaults to hmw-mod. All matching processes are measured.

.PARAMETER Top
    How many of the largest consumers inside the window to list.

.EXAMPLE
    .\tools\Measure-HookHeadroom.ps1
    .\tools\Measure-HookHeadroom.ps1 -Top 15
#>
[CmdletBinding()]
param(
    [string] $ProcessName = 'hmw-mod',
    [int]    $Top = 8
)

$ErrorActionPreference = 'Stop'

if (-not [Environment]::Is64BitProcess) {
    throw 'Run this from 64-bit PowerShell; a 32-bit host cannot see the full address space of an x64 process.'
}

if (-not ('Native.Mem' -as [type])) {
    Add-Type -Namespace Native -Name Mem -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)]
public struct MEMORY_BASIC_INFORMATION {
    public IntPtr BaseAddress;
    public IntPtr AllocationBase;
    public uint   AllocationProtect;
    public uint   __alignment1;
    public IntPtr RegionSize;
    public uint   State;
    public uint   Protect;
    public uint   Type;
    public uint   __alignment2;
}
[DllImport("kernel32.dll", SetLastError=true)]
public static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
[DllImport("kernel32.dll", SetLastError=true)]
public static extern bool CloseHandle(IntPtr h);
[DllImport("kernel32.dll", SetLastError=true)]
public static extern IntPtr VirtualQueryEx(IntPtr h, IntPtr addr, out MEMORY_BASIC_INFORMATION mbi, IntPtr len);
'@
}

$PROCESS_QUERY_INFORMATION = 0x0400
$MEM_FREE   = 0x10000
$MEM_IMAGE  = 0x1000000
$MEM_MAPPED = 0x40000
# Written in decimal on purpose: a PowerShell literal like 0x80000000 has the high
# bit set, so it parses as a negative Int32 and the cast to UInt64 throws.
$TWO_GB     = [uint64]2147483648

$procs = @(Get-Process -Name $ProcessName -ErrorAction SilentlyContinue)
if ($procs.Count -eq 0) { Write-Host "no '$ProcessName' process running"; return }

Write-Host ''
Write-Host ("{0} instance(s) of {1}" -f $procs.Count, $ProcessName)

$summary = @()

foreach ($p in $procs) {
    $h = [Native.Mem]::OpenProcess($PROCESS_QUERY_INFORMATION, $false, $p.Id)
    if ($h -eq [IntPtr]::Zero) { Write-Host ("  pid {0}: cannot open (try an elevated shell)" -f $p.Id); continue }

    try {
        $imageBase = [uint64]$p.MainModule.BaseAddress.ToInt64()
        $imageSize = [uint64]$p.MainModule.ModuleMemorySize

        # rel32 reach measured from the code being hooked, which lives in the image.
        $lo = if ($imageBase -gt $TWO_GB) { $imageBase - $TWO_GB } else { [uint64]0x10000 }
        $hi = $imageBase + $imageSize + $TWO_GB

        $mbi = New-Object Native.Mem+MEMORY_BASIC_INFORMATION
        $sz  = [IntPtr][Runtime.InteropServices.Marshal]::SizeOf($mbi)

        $freeTotal = [uint64]0; $largestFree = [uint64]0; $usable = 0
        $used = @{ Image = [uint64]0; Mapped = [uint64]0; Private = [uint64]0 }
        $regions = New-Object System.Collections.Generic.List[object]

        $addr = $lo
        while ($addr -lt $hi) {
            $r = [Native.Mem]::VirtualQueryEx($h, [IntPtr][int64]$addr, [ref]$mbi, $sz)
            if ($r -eq [IntPtr]::Zero) { break }
            $base = [uint64]$mbi.BaseAddress.ToInt64()
            $size = [uint64]$mbi.RegionSize.ToInt64()
            if ($size -eq 0) { break }

            # Clip the region to the window before counting it.
            $s = [Math]::Max($base, $lo)
            $e = [Math]::Min($base + $size, $hi)
            if ($e -gt $s) {
                $len = [uint64]($e - $s)
                if ($mbi.State -eq $MEM_FREE) {
                    $freeTotal += $len
                    if ($len -gt $largestFree) { $largestFree = $len }
                    if ($len -ge 65536) { $usable++ }
                } else {
                    switch ($mbi.Type) {
                        $MEM_IMAGE  { $used.Image   += $len }
                        $MEM_MAPPED { $used.Mapped  += $len }
                        default     { $used.Private += $len }
                    }
                    $regions.Add([pscustomobject]@{ Base = $base; Size = $len; Type = $mbi.Type }) | Out-Null
                }
            }
            $addr = $base + $size
        }

        $windowSize = $hi - $lo
        Write-Host ''
        Write-Host ('--- pid {0} ---' -f $p.Id)
        Write-Host ('  image            : 0x{0:X} .. 0x{1:X}' -f $imageBase, ($imageBase + $imageSize))
        Write-Host ('  rel32 window     : 0x{0:X} .. 0x{1:X}  ({2:N2} GB)' -f $lo, $hi, ($windowSize / 1GB))
        Write-Host ('  committed image  : {0,10:N1} MB' -f ($used.Image   / 1MB))
        Write-Host ('  committed mapped : {0,10:N1} MB' -f ($used.Mapped  / 1MB))
        Write-Host ('  committed private: {0,10:N1} MB' -f ($used.Private / 1MB))
        Write-Host ('  FREE in window   : {0,10:N1} MB  ({1:P1} of window)' -f ($freeTotal / 1MB), ($freeTotal / $windowSize))
        Write-Host ('  largest free gap : {0,10:N1} MB' -f ($largestFree / 1MB))
        Write-Host ('  free gaps >=64 KB: {0,10:N0}   <- the allocator needs one of these' -f $usable)

        if ($Top -gt 0 -and $regions.Count -gt 0) {
            Write-Host ('  largest consumers in window:')
            $regions | Sort-Object Size -Descending | Select-Object -First $Top | ForEach-Object {
                $t = switch ($_.Type) { $MEM_IMAGE { 'image' } $MEM_MAPPED { 'mapped' } default { 'private' } }
                Write-Host ('    0x{0:X12}  {1,9:N1} MB  {2}' -f $_.Base, ($_.Size / 1MB), $t)
            }
        }

        $summary += [pscustomobject]@{
            Pid          = $p.Id
            FreeMB       = [math]::Round($freeTotal / 1MB, 1)
            LargestMB    = [math]::Round($largestFree / 1MB, 1)
            UsableGaps   = $usable
        }
    }
    finally { [void][Native.Mem]::CloseHandle($h) }
}

if ($summary.Count -gt 1) {
    Write-Host ''
    Write-Host 'summary:'
    $summary | Format-Table -AutoSize | Out-String | Write-Host
    Write-Host ('  worst instance has {0:N0} usable 64 KB gaps' -f ($summary | Measure-Object UsableGaps -Minimum).Minimum)
}
Write-Host ''
