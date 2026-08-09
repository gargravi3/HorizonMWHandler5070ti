<#
.SYNOPSIS
    Reports which XInput user slots are occupied, through both stock XInput and
    Nucleus' bundled OpenXInput, side by side.

.DESCRIPTION
    Stock XInput exposes exactly four user slots, so a fifth pad is invisible to it
    no matter what the handler or Nucleus does. OpenXInput is a reimplementation
    that talks to the driver directly and lifts that limit, and it is the only route
    to a fifth pad that keeps the triggers on separate axes -- DirectInput
    redirection works but collapses LT and RT onto one axis.

    openxinput1_3.dll is x86, because its only consumer is x86: Nucleus.Gaming.dll
    P/Invokes it in-process. It is never injected into the game. So this probe MUST
    run under 32-bit PowerShell to load it, and re-executes itself there if needed.

    Read-only. Loads two DLLs and polls them.

.EXAMPLE
    powershell -File tools\Probe-OpenXInput.ps1
#>
[CmdletBinding()]
param(
    [string]$NucleusRoot = 'C:\NucleusCoop',
    [int]$MaxIndex = 15
)

$ErrorActionPreference = 'Stop'

# Re-exec under SysWOW64 if we are 64-bit, otherwise the x86 DLL cannot load.
if ([IntPtr]::Size -eq 8) {
    $ps32 = Join-Path $env:WINDIR 'SysWOW64\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $ps32)) { Write-Error '32-bit PowerShell not found'; exit 1 }
    & $ps32 -NoProfile -ExecutionPolicy Bypass -File $MyInvocation.MyCommand.Path `
        -NucleusRoot $NucleusRoot -MaxIndex $MaxIndex
    exit $LASTEXITCODE
}

$openDll = Join-Path $NucleusRoot 'openxinput1_3.dll'
if (-not (Test-Path -LiteralPath $openDll)) { Write-Error "no openxinput1_3.dll at $openDll"; exit 1 }

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

[StructLayout(LayoutKind.Sequential)]
public struct XINPUT_GAMEPAD {
    public ushort wButtons;
    public byte   bLeftTrigger;
    public byte   bRightTrigger;
    public short  sThumbLX;
    public short  sThumbLY;
    public short  sThumbRX;
    public short  sThumbRY;
}

[StructLayout(LayoutKind.Sequential)]
public struct XINPUT_STATE {
    public uint           dwPacketNumber;
    public XINPUT_GAMEPAD Gamepad;
}

[StructLayout(LayoutKind.Sequential)]
public struct XINPUT_CAPABILITIES {
    public byte           Type;
    public byte           SubType;
    public ushort         Flags;
    public XINPUT_GAMEPAD Gamepad;
    public ushort         wLeftMotorSpeed;
    public ushort         wRightMotorSpeed;
}

public static class Probe {
    [DllImport(@"__OPEN__", EntryPoint="XInputGetState")]
    public static extern uint OpenGetState(uint i, ref XINPUT_STATE s);

    [DllImport(@"__OPEN__", EntryPoint="XInputGetCapabilities")]
    public static extern uint OpenGetCaps(uint i, uint flags, ref XINPUT_CAPABILITIES c);

    [DllImport("xinput1_4.dll", EntryPoint="XInputGetState")]
    public static extern uint StockGetState(uint i, ref XINPUT_STATE s);
}
"@.Replace('__OPEN__', $openDll)

$SUCCESS       = 0
$NOT_CONNECTED = 1167

"OpenXInput DLL : $openDll"
"process        : $([IntPtr]::Size * 8)-bit"
""
"{0,-6} {1,-22} {2,-22} {3}" -f 'slot', 'stock xinput1_4', 'openxinput1_3', 'subtype'
"{0,-6} {1,-22} {2,-22} {3}" -f '----', '---------------', '-------------', '-------'

$stockCount = 0
$openCount  = 0

for ($i = 0; $i -le $MaxIndex; $i++) {
    $st = New-Object XINPUT_STATE
    $stock = '-'
    if ($i -lt 4) {
        try {
            $r = [Probe]::StockGetState([uint32]$i, [ref]$st)
            if ($r -eq $SUCCESS) { $stock = 'CONNECTED'; $stockCount++ }
            elseif ($r -eq $NOT_CONNECTED) { $stock = 'not connected' }
            else { $stock = "err $r" }
        } catch { $stock = 'EXCEPTION' }
    } else {
        $stock = 'n/a (max 4)'
    }

    $so = New-Object XINPUT_STATE
    $open = '-'
    $sub  = ''
    try {
        $r = [Probe]::OpenGetState([uint32]$i, [ref]$so)
        if ($r -eq $SUCCESS) {
            $open = 'CONNECTED'
            $openCount++
            $caps = New-Object XINPUT_CAPABILITIES
            try {
                if ([Probe]::OpenGetCaps([uint32]$i, 0, [ref]$caps) -eq $SUCCESS) {
                    $sub = "type $($caps.Type) subtype $($caps.SubType)"
                }
            } catch { }
        }
        elseif ($r -eq $NOT_CONNECTED) { $open = 'not connected' }
        else { $open = "err $r" }
    } catch { $open = 'EXCEPTION: ' + $_.Exception.Message }

    "{0,-6} {1,-22} {2,-22} {3}" -f $i, $stock, $open, $sub
}

""
"stock xinput1_4 sees : $stockCount pad(s)"
"openxinput1_3   sees : $openCount pad(s)"
""
if ($openCount -gt $stockCount) {
    "RESULT: OpenXInput sees more pads than stock XInput. The fifth-pad route is viable."
} elseif ($openCount -eq $stockCount -and $openCount -ge 5) {
    "RESULT: both see $openCount pads."
} elseif ($openCount -le 4) {
    "RESULT: only $openCount pad(s) present. Connect a fifth pad and re-run to prove the lift."
}
exit 0
