# HorizonMW Nucleus Co-op handler

Split-screen handler that runs N instances of **HorizonMW** (HMW), a mod of *Call of Duty:
Modern Warfare Remastered*, under [Nucleus Co-op](https://github.com/SplitScreen-Me/splitscreenme-nucleus).
Every instance gets its own save data and its own online identity, and guests join the host
with one keypress.

Derived from birden's `Call of Duty Modern Warfare Remastered.js` handler
(hub handler id `hpthpqPEFTZfwAFhT`).

## Layout

| Path | Purpose |
|---|---|
| `HorizonMW.js` | the handler; `install.ps1` generates both Nucleus entries from it |
| `HorizonMW/HMWConnectHotkey.bat` | starts the F2 watcher hidden and detached |
| `HorizonMW/HMWConnectHotkey.ps1` | the F2 watcher itself |

## Install

Run `install.ps1`, which copies every file to the right place and verifies each one by
hash:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1        # -NucleusRoot to override
```

The layout it produces, which matters more than it looks:

```
C:\NucleusCoop\handlers\HorizonMW.js            <- the handler. Nucleus loads ONLY this
C:\NucleusCoop\handlers\HorizonMW\              <- Context.ScriptFolder at runtime
C:\NucleusCoop\handlers\HorizonMW\Graphics\     <- preset files
C:\NucleusCoop\handlers\HorizonMW\HMWConnectHotkey.bat
C:\NucleusCoop\handlers\HorizonMW\HMWConnectHotkey.ps1
C:\NucleusCoop\handlers\HorizonMW4.js           <- second entry, same file, 4-pad variant
C:\NucleusCoop\handlers\HorizonMW4\             <- its own copy of the same assets
```

### Two entries in the Nucleus list

Nucleus gets two games from this one handler file:

| entry in Nucleus | backend | players | GUID | use it for |
|---|---|---|---|---|
| **HorizonMW** | OpenXInput | up to 8 | `HorizonMW` | 5 or 6 pads |
| **HorizonMW (4 players, stock XInput)** | stock XInput | 4 | `HorizonMW4` | the four-pad configuration |

Pick one in the Nucleus game list; they are completely independent sessions.

**Both entries verified working, 9 Aug 2026.** Installed together, Nucleus restarted, both
appear and both launch. The 5P entry is unchanged from the single-handler build it
replaced, which is expected rather than lucky: for `HMW_VARIANT = "5P"` every generated
value resolves to the literal it replaced, checked by evaluating both generated files
under the same Jint engine Nucleus uses.

`install.ps1` generates both by rewriting three values in the `VARIANT BLOCK` at the top
of `HorizonMW.js`. They are generated rather than kept as two checked-in files because
the behavioural difference is exactly those three values and everything else is shared
reasoning that would otherwise have to be corrected twice and would drift. Install one
on its own with `-Variant 5P` or `-Variant 4P`.

Three naming rules govern this, all read out of `Nucleus.Gaming.dll` rather than assumed:

- **`Context.ScriptFolder` follows the `.js` filename, not the GUID.** It is
  `GetJsScriptsPath() + "\" + GetFileNameWithoutExtension(JsFilename)`, so the asset
  folder must be renamed alongside the script or the graphics presets silently vanish.
- **`Game.GUID` must be unique.** Nucleus drops duplicates from the game list without
  an error; its own diagnostics text says *"Another handler has this GUID (must be
  unique!)"*.
- **`content\<GUID>\` and `game profiles\<GUID>\` are keyed off the GUID**
  (`GetContentDir` is `GetAppContentPath() + GUID`). The 5P variant therefore keeps the
  original `HorizonMW` GUID so existing saved profiles and per-instance data keep
  working; only the new 4P entry starts with a fresh profile set.

One thing genuinely is shared: `Settings.ini [CustomLayout] MaxPlayers` is global to
Nucleus, not per handler. It currently reads `4` and six players still work, so it is
not the binding cap, but the two entries cannot disagree about it.

Having both installed also makes one open question answerable. The measured crash rates,
11% on the old four-player handler against 20% on this one, were never comparable,
because instance count and the controller backend changed together. The two entries now
differ in the backend alone, so running the 4P one for a few sessions would isolate it.
Note the expected answer is "no difference": the crash is hmw-mod exhausting its own hook
allocator and has nothing to do with controllers. That prediction is worth testing rather
than assuming, given how many others in this file did not survive measurement.

**Nucleus does not scan subfolders for handlers.** Putting `HorizonMW.js` in the asset
folder next to the presets looks right, verifies clean against its own target and does
nothing at all: the frame cap dropdown was installed that way once and never appeared,
because the older copy at the handlers root kept being loaded. The two files were one
commit apart, so nothing about the running handler looked stale. That is the reason
`install.ps1` verifies destinations by hash instead of trusting the copy.

Handlers are parsed when Nucleus starts, so **restart Nucleus** after installing or the
previous version keeps serving.

Restart Nucleus, add the game, and point it at `hmw-mod.exe` in the HorizonMW install
(`...\steamapps\common\Call of Duty Modern Warfare Remastered\hmw-mod.exe`).

## Recreating the working setup

The handler is not the whole configuration. This is the known-good state, as read off the
machine it runs on, including the parts **no amount of handler code can set**.

### The combination that is stable

**Five instances, `Graphics = Low`, `FrameCap = 60`, five controllers, across two 1920x1080
displays.** See [Five controllers](#five-controllers-8-aug-2026---working) for the verified runs.

The earlier single-display configuration, **four instances, `Graphics = Medium`,
`FrameCap = 144`**, also remains good.

Both dropdown values live in the Nucleus profile, not in the handler, so a fresh profile starts
at `Default` and no cap.

### Windows, and the one setting that is mandatory

| Setting | Value here | Why |
|---|---|---|
| Pagefile | **fixed 65536 MB on C:**, "automatically manage" **off** | four instances commit ~55 GB |
| Commit limit | 95.2 GB (31.2 GB RAM + 64 GB pagefile) | |
| Physical RAM | 31.2 GB | 30.6 GB used with four instances, 98% |

**This one is not optional.** With Windows' default 16 GB pagefile the commit limit was 47.2 GB, three
instances needed 52.2 GB, and the third died ~30 s in with `0xe06d7363` from a refused allocation. Peak
pagefile usage since has been only 609 MB, so the 64 GB is reservation headroom rather than disk
traffic, and shrinking it to what "looks used" would bring the crash back.

Also on this machine, recorded because they were checked while hunting the startup crash and are **not**
requirements: HVCI / memory integrity **on**, user shadow stacks not enforced.

Bottom-up ASLR is now **disabled for `hmw-mod.exe` only**, as an experiment against the startup crash:

```powershell
Set-ProcessMitigation -Name hmw-mod.exe -Disable BottomUp     # applied
Set-ProcessMitigation -Name hmw-mod.exe -Remove               # to undo
```

Windows randomises DLL image bases once per boot but randomises heap and stack placement *per
process*, so five instances in one boot each roll the dice separately for whether hmw-mod's hook
library finds a free 64 KB block within `rel32` reach. Disabling bottom-up randomisation for this
one image removes that per-process variance, so on a good boot every instance should behave like
the ones that succeed. It weakens a security mitigation for that executable and nothing else, and
`-Remove` reverses it. System defaults are untouched and remain `NOTSET`.

### Nucleus

| | |
|---|---|
| NucleusCoop.exe | 2.3.0.0, at `C:\NucleusCoop` |
| `Settings.ini` | `Network=Automatic`, `LosslessHook=True`, `SplitDiv=False`, `DebugLog=False` |
| Profile | `Player(s) = 5`, `Controller(s) = 5`, `K&M = 0` |
| Layout | four `960x540` quadrants at `(0,0)`, `(960,0)`, `(0,540)`, `(960,540)` on `ScreenIndex 0`, plus one full `1920x1080` at `(1920,0)` on `ScreenIndex 1` |

`DebugLog=True` is what produces `C:\NucleusCoop\debug-log.txt`. **Turn it on before reporting an
injection problem, and leave it on.** Nucleus *deletes* that file when the setting is off, so
switching it off mid-diagnosis destroys the record of the run you were trying to explain.

`MergerResolution` in the profile still reads `2560X1440` from the old monitor. It is inert for this
layout and was left alone rather than edited blind.

### Hardware this was measured on

RTX 5070 Ti, 16,303 MiB, driver 610.88. Two 1920x1080 displays (a 240 Hz projector as primary;
the second was added for the fifth player). HorizonMW
`hmw-mod.exe` 1.6.7.53, with `h1_mp64_ship.exe` loaded from `%LOCALAPPDATA%\hmw-mod\bin`.

### Game settings the handler does NOT manage

The handler writes only the dvars listed under [Graphics presets](#graphics-presets), the window and
frame-cap dvars, `name`, and the F3 bind. **Everything else comes from the base install**, because
`players2\` is seeded from
`...\Call of Duty Modern Warfare Remastered\players2\` and files are copied **only if absent**.

So field of view, mouse sensitivity, controller layout and deadzones, audio levels, HUD options and
every keybind other than F3 are whatever the base install had **at the moment each instance was first
seeded**.

Two consequences worth knowing before you spend an evening confused:

- **Configure the base install first.** Launch HorizonMW normally, set FOV, sensitivity, audio and
  binds, quit, and only then create instances. Anything set afterwards will not reach instances that
  already exist.
- **To push a change to existing instances**, either edit each
  `C:\NucleusCoop\content\HorizonMW\Instance<N>\players2\config_mp.cfg`, or delete the instance folders
  and let them re-seed. Deleting loses that instance's unlocks and stats, which live in `players2\`.

Two more things are outside the handler by design: **the identity files** in
`%LOCALAPPDATA%\hmw-mod` (`hwgd.pf`, `hmw-key`, `hmw-key.pub`), backed up to `.nucleus-original` on
first launch and restored on stop, and **the graphics presets themselves**, which are editable text
files under `handlers\HorizonMW\Graphics\`.

#### Not every setting is in config_mp.cfg, which makes divergence invisible

Instance 1 rendered the map Rust noticeably warmer and darker than instances 2-4 for a whole session.
The cause was the **colour blind filter, switched on in that one instance's own accessibility
settings**, and it was fixed in the game's menu.

Worth recording because of where that setting lives. All four `config_mp.cfg` held **309 identical
dvars**, differing only in `name` and `vid_xpos`, and HorizonMW stores no gamma, brightness or film
dvar there at all. The setting is in **`players2\user\hmwcdta`**, an opaque binary with no readable
strings: the host's copy went from 243 to 238 bytes the moment the filter was switched off.

So a config diff cannot see it, and neither can a whole-tree file comparison in any useful way, because
`hmwcdta` and `hmwdta` differ between all four instances all of the time as ordinary per-player state.
That is exactly how this was missed: the difference was noticed early, dismissed on the reasoning that a
file differing across all four could not explain a fault in only one, and the search moved on to
vision sets and film tweaks. The file that differed was the file that mattered.

The practical lesson for anything visual that affects one instance only: **check that instance's own
in-game settings first**, including the accessibility page, before looking for a cause in the handler,
the configs or the driver. Per-instance in-game settings are independent by design, and the ones stored
in `hmwcdta` leave no trace a text diff can find.

### Settings deliberately not used

| | Why |
|---|---|
| `r_mode` | never written; the game only accepts enumerated modes and a rejected value once put a window half off-screen |
| `r_renderResolution` per slice | measured as worth nothing: 3,737 MiB per instance before, 3,791 after. See Session 4 |
| `+set logfile 2` | HMW ignores it; produced no `console_mp.log` anywhere |
| ProtoInput stealth method | killed the *first* instance; `EasyHookMethod` is the working one |
| `UseDinputRedirection` | surfaces extra pads but puts LT and RT on one shared axis, so aiming and firing fight each other |
| `Game.XInputPlusDll` | stacking its proxy on ProtoInput's own XInput hook breaks wireless pads |

`UseOpenXinput` used to be listed here as unusable. That was wrong; see
[Controllers](#controllers). It is now **on**, and it is what makes a fifth pad reachable.

## How to play

1. Launch all instances and wait until they have finished resizing and repositioning.
2. On instance 1, host a private/custom match.
3. Press **F2** once. Every guest is focused in turn and sent `connect 127.0.0.1:27016`
   through its console.
4. Keyboard/mouse players: press **END** once to lock input so each instance gets its own
   cursor and keyboard. F2 only works while input is *unlocked*.

## What the handler does

**Launch model.** `hmw-mod.exe` is both launcher and game process, so `Game.ExecutableName`
is `hmw-mod.exe` and `Game.LauncherExe` is deliberately left unset. If both named the same
binary, Nucleus would start a process and then search by name for a process to attach to,
which is ambiguous once a second instance exists. `Game.SymlinkExe = false` plus an explicit
`File.Copy` gives each instance a real copy of the exe, because HMW writes next to it and
self-updates.

**Ports.** Each instance gets `+set net_port 27016 + PlayerID * 2`. The engine uses
`port` and `port + 1`, hence the step of 2. Guests always connect to the host's 27016.

**Save isolation.** A populated `players2\` is created inside each instance folder:
`config_mp.cfg`, `keys_mp.cfg`, `settings_c.zip.h1`, `settings_m.zip.h1` are seeded from the
real install, and `favourites.json`, `history.json`, `user\hmwcdta`, `user\hmwdta` are seeded
or created empty (HMW can stall on first launch without them). Seeding only happens when the
instance has no file yet, so player edits survive relaunch.

**Identity isolation.** HMW identifies a player by `%LOCALAPPDATA%\hmw-mod\hwgd.pf`. If all
instances report the same GUID the HMW server treats them as one player connecting repeatedly
and they kick each other off. Each instance is given
`{00000000-0000-4000-8000-00000000000<N>}`. Only instance 1 keeps the real account keypair
(`hmw-key`, `hmw-key.pub`); guests run anonymously, otherwise the server sees one account
logging in several times.

**Identity backup.** Before the first modification, `hwgd.pf`, `hmw-key` and `hmw-key.pub` are
copied to `*.nucleus-original` (only if the backup does not already exist). They are restored
and the backups deleted when the session ends. Restore runs from two places, see below.

## Deliberate deviations from the build spec

1. **`hwgd.pf` terminator is `0x00`, not `\n`.** The spec asked for a trailing newline to reach
   39 bytes. The pristine file HMW writes itself is 38 ASCII characters followed by a single
   NUL byte, so this handler writes a NUL. Byte count is identical (39) and the terminator now
   matches HMW's own output exactly, which matters because HMW reads the file into a
   fixed-size buffer. Verified by reading the bytes of a pristine
   `%LOCALAPPDATA%\hmw-mod\hwgd.pf` (last three bytes `0x33 0x7D 0x00`). The handler logs a
   warning if the file it wrote is not 39 bytes.

2. **`Game.UseForceBindIP = false`** (the base MWR handler sets it to `true`). ForceBindIP pins
   each instance to a specific local IP; the guests' `connect 127.0.0.1:27016` would then not
   reach the host. Instance separation here comes from unique UDP ports instead.

3. **Identity restore is implemented twice.** `Game.OnStop` exists on Nucleus'
   `GenericGameInfo` as a `System.Action` field but is not documented in Nucleus' `readme.txt`,
   so the same idempotent restore also runs in the `finally` block of the F2 watcher, which
   lives for the whole session and exits ~30 s after the last `hmw-mod.exe` disappears. Both
   copy the backup back and then delete it, so a double run is harmless.

4. **Player name is written by a scan-and-append routine**, not
   `Context.ReplaceLinesInTextFile`, which silently drops writes for lines that do not already
   exist. Names are `Player1 .. PlayerN` from `Context.PlayerID`, not Nucleus profile
   nicknames, so they are guaranteed distinct.

5. **`Game.GUID = "HorizonMW"`**, so instances live in `content\HorizonMW\InstanceN` rather
   than sharing the stock MWR handler's content folder.

6. **`Game.KillProcessesOnClose` is empty.** The watcher runs inside `powershell.exe` and
   killing every `powershell.exe` would take the user's own shells with it. It shuts down via a
   stop sentinel written by `Game.OnStop`, or by its own idle timeout.

7. **No graphics, FOV, FPS or resolution options.** Out of scope for the first working version,
   so the handler writes exactly one dvar (`seta name`). The source `config_mp.cfg` has
   `r_fullscreen "1"` with `r_fullscreenWindow "1"`, i.e. borderless windowed, which Nucleus
   can still resize and reposition. If positioning misbehaves, `r_fullscreen`,
   `r_fullscreenWindow`, `r_mode`/width/height are the first dvars to add.

## Controllers

ProtoInput provides the per-instance gamepad; the base MWR handler's ProtoInput block and its
`OnInputLocked` / `OnInputUnlocked` callbacks are carried over unchanged, with the XInput hook
enabled.

### The four-pad ceiling, and why `UseOpenXinput` is now on

Stock XInput exposes exactly four user slots. A fifth pad is not "hard to reach" through it,
it is not addressable at all, so no handler setting can produce one. `tools\Probe-OpenXInput.ps1`
measures both backends side by side; with five pads attached to this machine:

| slot | `xinput1_4` | `openxinput1_3` |
|---|---|---|
| 0-3 | connected | connected |
| 4 | not addressable | **connected**, type 1 subtype 1 |
| 5-15 | not addressable | not connected |

OpenXInput is therefore the only backend that reaches a fifth pad *and* keeps LT and RT on
separate axes. DirectInput redirection also surfaces extra pads, but collapses the triggers
onto one shared axis, so aiming down sights and firing fight each other. That is disqualifying,
and `UseDinputRedirection` is pinned `false` explicitly rather than left to a default.

**The previous claim in this section was wrong.** It said `UseOpenXinput` could never work
because Nucleus ships a 32-bit `openxinput1_3.dll` (PE machine `0x14C`) against a 64-bit
`hmw-mod.exe` (`0x8664`). Both PE values are correct and the conclusion drawn from them is not.
The DLL is x86 because *its only consumer is x86*, and it is never injected into the game:

- Scanning every binary under `C:\NucleusCoop` for the string `openxinput1_3.dll` matches
  `Nucleus.Gaming.dll` and nothing else. In particular **not** `ProtoInputHooks64.dll`.
- The `DllImport` on `Nucleus.Gaming.Coop.OpenXinputController+NativeOpenXinput` names
  `openxinput1_3.dll`, while its sibling `NativeXinput` names stock `xinput1_3.dll`. A `bool`
  selects between them. `NucleusCoop.exe`, `Nucleus.Gaming.dll` and `ProtoInputHost.exe` are
  all x86, so the bitness matches its host process.
- The game side is independent. `ProtoInputHooks64.dll` is x64, carries its own
  `Proto::XinputHook`, hooks `xinput1_1` through `1_4` plus `9_1_0`, and resolves
  `XInputGetState` / `XInputGetStateEx` itself. It never loads `openxinput1_3.dll`, so the
  game's bitness cannot be what breaks it.

The crash roughly a second after injection that was observed under this setting is real, but it
was never caused by this setting. It is the pre-existing startup crash documented under
[Five controllers](#five-controllers-8-aug-2026---working), and it reproduces with
`USE_OPENXINPUT` off. `openxinput1_3.dll` appears in **no** crash report ever recorded on this
machine. `USE_OPENXINPUT` is still a single flag so that reverting to a four-pad configuration
is one edit.

### What the flag actually controls

`Game.ProtoInput.UseOpenXinput` is read in two independent places, which is why it alone
governs whether a fifth pad appears.

Nucleus' own setup screen, `Nucleus.Gaming.Controls.SetupScreen.DevicesFunctions`
`.CheckConnectedGamepads`, decompiles to a loop over `profile.DevicesList.Count` (dynamic, not
a constant) whose body is effectively:

```csharp
new OpenXinputController(userGameInfo.Game.ProtoInput.UseOpenXinput, player.GamepadId)
```

So the handler's flag decides whether the *UI* polls a pad through OpenXInput or stock XInput.
With it `false`, pad five reads as absent and no icon appears no matter how many are plugged in.
Game-side, the same flag is handed to ProtoInput's XInput hook, and re-asserted at runtime in
`OnInputLocked` because the declared value is only read by ProtoInputLoader at injection time.

### One thing that stays capped at four

`Nucleus.Gaming.Coop.InputManagement.Gamepads.GamepadState.Controllers` is a
`SharpDX.XInput.Controller[]` of fixed length **4**, and SharpDX is stock XInput. Its only
consumers are `GamepadNavigation.GamepadNavigationUpdate` and
`GamepadShortcuts.GamepadShortcutsUpdate`.

Neither is on the game input path, so this does not affect a fifth player's ability to play,
and it cannot throw for them because nothing indexes it with a `GamepadId`. The practical
consequence is narrow: **player 5 cannot drive Nucleus' own gamepad shortcuts** (the
`[XShortcuts]` bindings such as close, stop and lock inputs). Gamepad UI navigation is
unaffected here only because `[XUINav] Enabled=False` in `Settings.ini`.

Do not run XInputPlus (`Game.XInputPlusDll`) alongside ProtoInput; doubling up the restriction
breaks wireless controllers, and every pad on this machine is a wireless Xbox controller.

## Five controllers (8 Aug 2026) - working

Five Xbox pads driving five instances, verified twice back to back:

| run | preset | instances | outcome |
|---|---|---|---|
| 23:19 - 23:30 | Minimum | 5 | all five up, `All done!` 23:27:23 |
| 23:32 - 23:48 | **Low, 60 fps** | 5 | all five up, `All done!` 23:40:52, played ~7.5 min |

Pad assignment came out sequential, one per instance, with the fifth pad reaching a slot stock
XInput cannot address at all:

```
instance 0 -> Context.GamepadId 1 (openxinput true, dinput redirect false)
instance 1 -> Context.GamepadId 2
instance 2 -> Context.GamepadId 3
instance 3 -> Context.GamepadId 4
instance 4 -> Context.GamepadId 5      <- unreachable through stock XInput
```

Screen layout was four 960x540 quadrants on the primary display plus instance 4 full-screen on
the second display (`Nucleus slice 1920x1080 at 1920,0`). Ports stepped 27016 / 27018 / 27020 /
27022 / 27024 as designed. Startup takes about **95 s per instance**, so roughly eight minutes
for five.

Both triggers work independently, which was the hard requirement. See
[why `UseOpenXinput` is now on](#the-four-pad-ceiling-and-why-useopenxinput-is-now-on).

### No DLL was modified, replaced, added or patched

Worth stating plainly, because the change is easy to misread as a DLL swap. **Nothing was done
to any binary.** No DLL was edited, substituted, copied over, renamed, version-bumped or
injected. Every file under `C:\NucleusCoop` that is not this handler is byte-for-byte as it
shipped.

What changed is a single boolean that selects **which already-shipped DLL Nucleus calls into**,
and it is a DLL that runs inside *Nucleus itself*, never inside the game:

| | `UseOpenXinput = false` (before) | `UseOpenXinput = true` (now) |
|---|---|---|
| DLL Nucleus P/Invokes | `xinput1_3.dll` (stock, Windows) | `openxinput1_3.dll` (ships with Nucleus) |
| which process loads it | `NucleusCoop.exe`, x86 | `NucleusCoop.exe`, x86 |
| pads visible in setup UI | 4 | **5** |
| DLLs loaded into `hmw-mod.exe` | unchanged | **unchanged** |

That last row is the important one. `openxinput1_3.dll` is **never** mapped into the game.
Confirmed two ways: scanning every binary under `C:\NucleusCoop` for the string
`openxinput1_3.dll` matches `Nucleus.Gaming.dll` and nothing else, and the DLL is absent from
the loaded-module list of all 53 archived `hmw-mod.exe` crash reports on this machine.

### How the game side reaches pad 5 with no OpenXInput DLL present

This looked like a contradiction and is worth writing down, because the obvious reading of the
evidence is wrong. Stock XInput has a hard limit of four user slots, `hmw-mod.exe` loads only
stock `xinput1_1`, `1_2`, `1_4` and `9_1_0`, and no x64 OpenXInput build exists on this machine.
By that reasoning the fifth pad should be dead in game. **It is not**; it was confirmed working
in the 23:32 run.

The resolution is that `ProtoInputHooks64.dll` does not go through XInput for this at all. It has
**OpenXInput statically linked into it**, so no separate DLL is needed:

- it imports `SetupDiGetClassDevsW`, `SetupDiEnumDeviceInterfaces`,
  `SetupDiGetDeviceInterfaceDetailW` and `DeviceIoControl`
- it carries the XUSB device interface GUID `{EC87F1E3-C13B-4100-B5F7-8B84D54260CB}` as raw
  bytes in its data section
- it references the string `OpenXinput` but **no** OpenXInput DLL filename anywhere

That is precisely how OpenXInput works: enumerate the XUSB device interfaces through SetupAPI,
open them, and talk to the driver with `DeviceIoControl`, bypassing the four-slot limit that
lives in the `xinput*.dll` wrappers rather than in the driver. `Game.ProtoInput.UseOpenXinput`
switches the hook between calling the stock `XInputGetState` pointers and using this built-in
path.

So the flag genuinely changes behaviour in **two** processes, by two different means:

| | Nucleus (`NucleusCoop.exe`, x86) | game (`hmw-mod.exe`, x64) |
|---|---|---|
| how | P/Invokes the shipped `openxinput1_3.dll` | code compiled into `ProtoInputHooks64.dll` |
| effect | setup UI enumerates 5 pads | hook can read XUSB slot 4 |
| new DLL loaded | no, already shipped | **no** |

This is also why the old "32-bit DLL cannot work with a 64-bit game" reasoning was a false lead.
The 32-bit DLL and the 64-bit game never meet, and they never needed to.

### Every change on this branch

Handler (`HorizonMW.js`):

| change | from | to | why |
|---|---|---|---|
| `USE_OPENXINPUT` | `false` | `true` | the only backend that addresses a 5th pad |
| `USE_DINPUT_REDIR` | default | pinned `false` | DInput collapses LT/RT onto one axis |
| `OnInputLocked` | - | re-asserts `SetUseOpenXinput` | declared value is only read at injection time |
| `Play()` | - | logs `GamepadId` per instance | makes pad mapping verifiable from the log |
| `PauseBetweenProcessGrab` | `15` | `45` | inject after hmw-mod installs its own hooks |

Reverted: commit `6b9bebe` (`PromptBeforeProcessGrab`), because the validated four-instance
configuration never had it. The 45 s grab pause closes the same loader-window race without a
per-instance click, since the window title only becomes `HorizonMW v1.6.7` at about 15 s.

New tooling:

- `tools\Probe-OpenXInput.ps1` - re-execs under 32-bit PowerShell and polls all 16 slots through
  both backends side by side. This is what proved the fifth pad was reachable, before any
  handler edit.
- `tools\Restore-Baseline.ps1` - restores the pre-change state, `-WhatIf` supported.

Not in this repo, set in the Nucleus UI and required for five players:

- profile `Player(s)` and `Controller(s)` = 5, `Graphics` = Low, `FrameCap` = 60
- a two-display layout, four quadrants on the primary plus one full window on the second
- `Settings.ini` `DebugLog=True` while diagnosing; Nucleus **deletes** `debug-log.txt` when it
  is off

### The startup crash, root cause proven (9 Aug 2026)

Both crash families are **one bug in hmw-mod's own hook engine**, and it is now confirmed from
the crash dumps rather than inferred. Nothing in Nucleus, this handler, ProtoInput, OpenXInput or
the injection timing contributes to it.

hmw-mod writes full dumps to `%LOCALAPPDATA%\CrashDumps`. There is no debugger on this machine,
so `tools\Read-CrashException.ps1` parses the minidump directly and `tools\Find-ThrowSite.ps1`
resolves the throw statically out of the image. What they show:

| | `0xE06D7363` | `0xC0000005` |
|---|---|---|
| what happened | `std::runtime_error` thrown | execute access violation |
| detail | message **"Failed to allocate"** | **executing unmapped memory at `0x3BF36AE2`** |
| thrown/faulted by | `hmw-mod.exe+0x43922B` | a hook trampoline that was never allocated |
| ThrowInfo | `hmw-mod.exe+0x8CF3D0`, identical in every dump | n/a |

The stack of the faulting thread returns through `hmw-mod.exe+0x43923C`, the instruction after
the throw at `+0x43922B`, and below it sits `+0x438697`. Scanning the image for string constants
near those addresses gives the whole neighbourhood:

```
+0x4382D6   "Failed to initialize MinHook"
+0x43836C   "Unable to enable hook at location: %p."
+0x43839A   "Unable to create hook at location: %p"
+0x438630   "Too far away to create 32bit relative branch"
+0x438D38   "No branch instruction found"
+0x43922B   "Failed to allocate"                          <- the one thrown
```

That is a MinHook-derived engine with an asmjit trampoline allocator. An x64 hook patches a
`rel32` jump, so the trampoline must land within +/-2 GB of the hooked code. The allocator scans
for a free 64 KB block in that window, and when the window is full it throws `"Failed to
allocate"`. Its sibling message, `"Too far away to create 32bit relative branch"`, is the same
constraint stated differently.

The two families are the same failure with and without detection:

- **`0xE06D7363`** the allocator noticed it had run out and threw. Dies around 27-31 s.
- **`0xC0000005`** it did not notice, the hook was written pointing at a block that was never
  validly mapped, and the first call through it jumped to `0x3BF36AE2`, which is in no module.
  Dies around 6 s, during D3D11 device creation, which is simply the first hooked call the game
  makes. The address reproduces to the byte across every occurrence.

**No handler setting can fix this.** It is not affected by `PauseBetweenProcessGrab`, by
`UseOpenXinput`, or by how many instances are running; it has occurred on instance 0 with nothing
else launched. The only lever is address-space pressure inside the game process, and the largest
consumer there is hmw-mod itself. It is worth reporting upstream, since the engine could retry
with a wider search or fall back to a 64-bit absolute jump instead of `rel32`.

Practically: **relaunch.** A failed instance is a lost dice roll, not a misconfiguration.

### Why the layout is not fixed per boot either

An earlier revision of this file claimed the crash was fixed for a whole boot session. That was
too strong and the evidence refutes it. Windows randomises DLL image bases once per boot, and
both executables have `DYNAMICBASE` off so they are pinned at `0x140000000` and `0x160000000`,
which is why a reboot changed the failure rate sharply. But heap and stack placement is
randomised **per process**, so instances within one boot still roll separately. The 8 Aug boot at
23:18 produced two clean five-instance runs *and* a later instance-3 failure.

Disabling bottom-up ASLR for the image was tried against exactly this, and it did **not** make the
outcome deterministic. See the measurements below before repeating the experiment.

### What the address space actually looks like

`tools\Measure-HookHeadroom.ps1` walks a live instance with `VirtualQueryEx` and clips every
region to the +/-2 GB window around the image, so this stopped being an argument and became a
number. Measured across 15 instances in three sessions, every one of them looks like this:

```
image            0x160000000 .. 0x161A6E000
rel32 window     0x0E0000000 .. 0x1E1A6E000     4.03 GB

  2,048.0 MB  private   at 0x161A70000     <- one block, half the window
    283.1 MB  image     at 0x140000000        h1_mp64_ship.exe
  ~1,430 MB   private                         32 MB pool segments, scattered
     48-68 MB free                            1.1% - 1.6% of the window
```

**The window is 98.5% full and the game itself fills it.** The allocator needs one free 64 KB
block; instances end with **0 to 2**.

The single 2 GB reservation sits at `0x161A70000`, which is the image end plus `0x2000` exactly.
It was at that same address in all 15 instances, both with bottom-up ASLR disabled and with it at
system default, so it is deliberate placement relative to the image and not something ASLR moves.
hmw-mod reserves 2 GB immediately above its own fixed, non-relocatable base and thereby consumes
half of the `rel32` reach its own hook engine depends on. Nothing outside the game can change it.

The results are bimodal. A process either keeps a 16 MB gap or it does not:

```
GOOD   ~64-68 MB free, largest gap 16.0 MB, 1-2 usable slots
BAD    ~47-53 MB free, largest gap  0.1 MB, 0 usable slots
```

`UsableGaps` is leftover headroom *after* hooks are installed, not a pass/fail. Zero means the
instance spent its last slot, which is why runs succeed with several instances at zero.

Two things this rules out, both of which had looked plausible:

- **Instance count is irrelevant.** Four, five and six instance sessions produce the same
  distribution and the same per-process layout. A fifth or sixth instance costs nothing.
- **ProtoInput does not crowd the window.** `committed image` inside the window is only 309.5 MB,
  which is `h1_mp64_ship.exe` plus hmw-mod's own 26 MB. Every system DLL, `ProtoInputHooks64.dll`
  and the SetupAPI chain the OpenXInput path uses all load around `0x7FF...`, far outside +/-2 GB.

### On the bottom-up ASLR experiment

Counting instances that ended with zero spare slots, the knife-edge state:

| | instances | kept the 16 MB gap | at zero spare |
|---|---|---|---|
| `BottomUp` disabled | 9 | 7 | 2 (22%) |
| `BottomUp` at system default | 6 | 2 | 4 (67%) |

That is the opposite of the prediction that motivated removing it. The plausible reading is that
with bottom-up randomisation off, allocations pack deterministically and the 16 MB gap survives
more often. Six processes is a small sample and Fisher's exact is around p=0.13, so this is
suggestive rather than established, but it is the only lever measured so far that correlates with
headroom at all:

```powershell
Set-ProcessMitigation -Name hmw-mod.exe -Disable BottomUp     # apply
cd 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'       # remove: the cmdlet's
cd 'Image File Execution Options'                             # -Remove and -Reset both
Remove-Item hmw-mod.exe -Force                                # fail with C000000D here
```

It weakens a security mitigation for one game binary, so it is a judgement call rather than a
recommendation.

### Hypotheses that measurement killed

Recorded so they are not tried again. Every one of these looked reasonable and was wrong:

| hypothesis | killed by |
|---|---|
| ProtoInput's DLLs crowd the hook window | its DLLs load at `0x7FF...`, outside +/-2 GB |
| injection timing is the trigger | crashes occur 10-39 s *before* injection is attempted |
| the layout is fixed per boot | one boot produced both clean runs and a failure |
| per-process ASLR is the variance | disabling bottom-up did not make it deterministic |
| more instances make it worse | 4, 5 and 6 instance runs measure identically |
| the mitigation pinned the 2 GB block | the block is at the same address without it |

### Crash families, historical

The crash that dominated diagnosis is unrelated to any of the above, and the two families are
worth telling apart before blaming a handler setting:

| exception | modules | ProtoInput mapped | count | when it hits |
|---|---|---|---|---|
| `0xc0000005` at `0x3bf36ae2` | 83-85 | never | 12 | ~6 s, inside D3D11 device creation |
| `0xe06d7363` | 133-136 | **always** | 8 | ~27 s, hook-slot exhaustion |

Neither is caused by OpenXInput. Both predate it, and `openxinput1_3.dll` appears in no crash
report at all.

The key observation is that these are **fixed for a boot session**. Windows randomises each
DLL's image base once per boot and reuses that address for every process, and both game
executables have `DYNAMICBASE` off, so they are pinned at `0x140000000` and `0x160000000` every
launch. The address-space window that hmw-mod's statically linked hook library scans for a free
64 KB block within `rel32` reach therefore looks identical on every launch until you reboot.

That matches the evidence exactly. The identical fault address `0x3bf36ae2` reproduces to the
byte, failures arrive in clusters spanning hours, and every failure on 8 Aug fell inside one
6h46m boot session. **A reboot at 23:18 was followed immediately by two clean five-instance
runs** with no other change.

So if instances start dying at 6 s or throwing at 27 s, reboot before changing any setting.
Nothing in the handler can compensate for an unlucky boot layout.

## Session 1 findings (31 Jul 2026, 23:48)

Two instances launched, save and identity isolation worked, `Game.OnStop` fired and restored
the identity files. Two problems, both now addressed.

### Instance 2 crashed and Nucleus reported "ProtoInput failed to runtime inject"

The crash and the injection failure are one event, not two: the injection attempt itself
faulted inside the game process, which both killed the game and left Nucleus reporting a failed
inject. From the Windows Error Reporting record (`AppCrash_hmw-mod.exe_...\Report.wer`):

- process start `23:49:40.503`, crash `23:50:11`, i.e. **30.5 s after launch** while
  `Game.PauseBetweenProcessGrab` was `30`. The crash is the injection moment.
- faulting module `ntdll.dll`, exception `0xc0000005`, offset `0xb1eb`.
- of the 125 loaded modules, **no ProtoInput or EasyHook module is present**, so the DLL never
  finished loading. The fault is inside the loader during injection.
- instance 1 was not affected; only one crash event exists.

Ruled out along the way:

- **Not the 32-bit `openxinput1_3.dll`.** `UseOpenXinput` was already `false` and no
  `openxinput*` or instance-local `xinput*` DLL appears in the loaded module list. Every
  non-Windows module loaded was x64.
- **Not a shared-file conflict.** `%TEMP%\h1-tlsdll.dll`, which hmw-mod writes and loads, was
  last modified at 11:37 that morning, so neither instance rewrote it under the other. Both
  instances mapping the shared `%LOCALAPPDATA%\hmw-mod\bin\h1_mp64_ship.exe` read-only was
  also fine, it is in the loaded module list of the crashed process.

Fix: switched from `InjectRuntime_EasyHookStealthMethod` to `InjectRuntime_EasyHookMethod`.
ProtoInput's own readme says *"For runtime injection, EasyHook Inject will work for most games.
If it doesn't, try Remote Load Library. Some games that block injection may work with Stealth
Inject."* The base MWR handler was using the last-resort method against a different binary
(`h1_mp64_ship.exe`, spawned by a launcher) than we inject into here.

If injection still fails, enable exactly one of the four `Game.ProtoInput.Inject*` lines. Try
them in this order: `InjectRuntime_EasyHookMethod`, `InjectRuntime_RemoteLoadMethod`,
`InjectStartup`, `InjectRuntime_EasyHookStealthMethod`. If all four fail, the next thing to
try is `Game.SetWindowHook = false`, since that injects a second Nucleus DLL at the same moment.

### Instance 1 repositioned too slowly

Same root setting: `Game.PauseBetweenProcessGrab = 30` meant Nucleus waited half a minute after
launch before grabbing the process and moving the window. The base handler needs 30 because
`h1-mod.exe` has to spawn a separate `h1_mp64_ship.exe`; `hmw-mod.exe` is the game process from
the start. Lowered to **15**. Raise it again if an instance gets grabbed before its window
exists. `Ctrl+R` re-runs the repositioning by hand at any time.

### Handler log was silently empty

`hmwLog` used `System.DateTime.Now.ToString("HH:mm:ss")`. Jint raises *"Object has no method
'ToString'"* on that, and `hmwLog` swallows its own exceptions, so every log write was a no-op
and the first diagnosis had to come from Windows crash reports instead. The timestamp is now
built in plain JS, and `tests/dryrun-helpers.ps1` asserts a log line actually lands.

`DebugLog` was also switched to `True` in `C:\NucleusCoop\Settings.ini` so the next run records
the Nucleus-side injection error text in `C:\NucleusCoop\debug-log.txt`. Leave it on: switching
it back to `False` makes Nucleus delete that file.

## Session 2 (1 Aug 2026, 00:07) - first working run

Two instances launched, stayed up, and **each got its own controller**. No crash. The
`PauseBetweenProcessGrab = 15` plus EasyHook runtime injection change fixed it. Handler log:

```
[00:07:03] === Play() instance 0 -> ...\Instance0
[00:07:03] args: -nosteam -multiplayer +set net_port 27016
[00:07:03] backed up hwgd.pf / hmw-key / hmw-key.pub
[00:07:03] guid {00000000-0000-4000-8000-000000000001}
[00:07:03] host keypair in place
[00:07:33] === Play() instance 1 -> ...\Instance1
[00:07:33] args: -nosteam -multiplayer +set net_port 27018
[00:07:33] guid {00000000-0000-4000-8000-000000000002}
[00:07:33] guest runs anonymously
[00:09:17] === OnStop, restoring identity
```

Confirmed working: per-instance ports, per-instance `players2`, per-player GUIDs, host keeps the
real keypair while guests are anonymous, identity backed up and restored, `Game.OnStop` fires,
no `hmw-mod.exe` crash in the Windows event log, and `%LOCALAPPDATA%\hmw-mod` left byte-identical
to how it started with no stray `.nucleus-original` files.

Still broken in that run: the F2 host-join. See the next section.

## Session 3 (1 Aug 2026, 00:22) - F2 host-join working

Full working multiplayer: two instances, isolated saves and identities, per-instance controllers,
and the guest joining the host on one keypress. Watcher log:

```
[00:22:18] watcher started, pid 6252, variant KeysToggle
[00:23:41] connecting 1 guest(s) using KeysToggle: instances 1
[00:23:41]   instance 1 pid 6964 hwnd 1247502
[00:23:45] done
```

Compare the same code path in session 2:

```
[00:08:31] F2: connecting guests 0, 1
[00:08:31]   instance 0 1 pid 4184 22428
[00:08:31] restored hwgd.pf          <- mid-session, the bug
```

Every symptom is gone. One guest instead of a nested array, instance 1 only so the host is no
longer told to connect to itself, a single pid and a single window handle, and no identity
restore during the session. Start to finish in 4 s for one guest, which matches the per-guest
budget of 500 + 200 + 1000 + 750 ms plus focus time.

## Session 6 (1 Aug 2026, 01:01) - everything working

Two instances, correct split geometry, no crash, and F2 host-join. The complete goal.

The timing fix landed exactly as predicted. `PauseBetweenStarts = 25` shows up as
`Pausing for 25 seconds`, and the last instance's grace went from the 28 s that crashed to 43 s:

| | launch | repositioned | grace |
| --- | --- | --- | --- |
| instance 0 | 01:01:54 | 01:02:54 | 60 s |
| instance 1 | 01:02:39 | 01:03:22 | **43 s**, predicted 43 s |

```
[01:02:54] Attempting to reposition, resize and strip borders for instance 0 (pid 19876)
[01:03:22] Attempting to reposition, resize and strip borders for instance 1 (pid 15952)
[01:04:24] connecting 1 guest(s) using KeysToggle: instances 1
[01:04:24]   instance 1 pid 15952 hwnd 68966
[01:04:28] done
[01:08:05] no hmw-mod.exe for a while, exiting
[01:08:05] restored hwgd.pf / hmw-key / hmw-key.pub
```

No `ERROR - ResetWindows was unsuccessful` anywhere in the session, where session 5 had it for
instance 1, and no `hmw-mod.exe` entry in the Windows Application log. The watcher also exercised
its idle-exit path, restoring the identity files because the session ended without `Game.OnStop`.

Verified working end to end:

- N instances launching from a single `hmw-mod.exe` that is both launcher and game
- per-instance `players2`, so saves, loadouts and settings do not collide
- per-instance identity via `hwgd.pf`, host keeps the real keypair, guests are anonymous, and the
  user's real `%LOCALAPPDATA%\hmw-mod` is backed up and restored
- per-instance ports, 27016 + PlayerID * 2
- one controller per instance
- windows positioned and resized to their slice without cutting the image off
- F2 joining every guest to the host's private match
- identity restored on normal exit, on Nucleus shutdown, and on the watcher's idle path

## Session 8 (1 Aug 2026, 01:42) - three instances, the third fail-fasted after loading

This run had `DebugLog=True`, so there is a full Nucleus log for it. **Graphics was `Default`**, no
preset line appears in the handler log, which makes this a clean test of the multi-instance path.

All three instances launched and **all three had ProtoInput injected successfully**:

```
[01:40:31] Launching Instance0 ... [01:40:46] Obtained pid 25024, Injecting ProtoInput
[01:41:17] Launching Instance1 ... [01:41:32] Obtained pid 2096,  Injecting ProtoInput
[01:42:02] Launching Instance2 ... [01:42:17] Obtained pid 22188, Injecting ProtoInput
[01:42:43] Process is no longer running. Attempting to find process by window title
[01:44:24] All instances accounted for, performing final preperations
[01:44:25] Killing process hmw-mod (pid 2096) / (pid 25024)      <- only two, 22188 already dead
```

Crash, from the event log and WER:

```
Faulting application path: ...\HorizonMW\Instance2\hmw-mod.exe
Faulting module name:      h1_mp64_ship.exe
Exception code:            0xc0000409          STATUS_STACK_BUFFER_OVERRUN
Sig[6] (fault offset):     0x000000000081f4ec
EventType:                 BEX64
loaded modules:            135, including ProtoInputHooks64.dll and nvwgf2umx.dll
```

`0xc0000409` is a **deliberate fail-fast**, the game's own `/GS` or `__fastfail` check firing, not a
stray access violation. 135 modules with the NVIDIA user-mode driver mapped means it was fully
loaded, matching "crashed after loading". It died 28 s after launch and 13 s after injection.

### What this rules out

- **Not a ProtoInput injection failure.** `ProtoInputHooks64.dll` is in the crashed process. Injection
  worked for all three.
- **Not the graphics preset.** This run applied none.
- **Not the reposition path.** Instance 2 was never repositioned; it died at 01:42:30, and "final
  preperations" was 01:44:24. Nucleus then spun for 101 s on `Update data process has not exited`.

### Two distinct failures, not one

The 01:30 and 01:42 crashes are different bugs, and conflating them would be a mistake:

| | 01:30 (4 instances, `Low`) | 01:42 (3 instances, `Default`) |
| --- | --- | --- |
| instance | 1 | 2 |
| when | 6 s after launch, **before** grab | 28 s after launch, **after** injection |
| code | `c0000005` at address `0x8` | `c0000409` fail-fast |
| modules | 84, no ProtoInput, no `nvwgf2umx` | 135, ProtoInput present, `nvwgf2umx` present |
| stage | during D3D11 device creation | fully loaded and running |

Instance 1 survived the whole of this preset-free run, which it did not in the 01:30 preset run. That
is now consistent with the graphics preset having caused the earlier crash, and it is the reason
`sm_enable "0"` and the out-of-range `r_picmip_water "3"` were taken out.

### Where the third instance differs

Worth noting for whoever picks this up. Instance 2 was the only instance that had **not** received
Nucleus's legacy keyboard/mouse hook DLL, because that is injected into already-running instances
when the *next* player is set up, and there was no player 4:

```
[01:41:15] Injecting hook DLL for previous instance   <- into instance 0
[01:41:59] Injecting hook DLL for previous instance   <- into instance 1
```

So the instance with *fewer* hooks is the one that died, which argues against a simple
double-hooking explanation. It also had no controller: nothing XInput was connected during this run.

`Game.SupportsMultipleKeyboardsAndMice = true` enables that legacy layer, and the Nucleus readme
marks it deprecated in favour of ProtoInput. birden's working MWR handler sets it too, so it is not
by itself the difference. The two settings that *do* differ from that known-good handler are
`InjectRuntime_EasyHookMethod` (birden uses `EasyHookStealthMethod`) and `UseOpenXinput = false`
(birden uses `true`, though HMW's bundled `openxinput1_3.dll` is 32-bit while `hmw-mod.exe` is 64-bit).

### Not yet determined

The cause of the fail-fast is unresolved. It needs a game run per hypothesis, so it cannot be settled
from logs alone.

## Session 7 (1 Aug 2026, 01:30) - instance 1 died 6 s into startup

The reported "ProtoInput failed to inject" is a **symptom, not the cause**. The timing rules it out:

| time | event |
| --- | --- |
| 01:30:26 | instance 1 `Play()`, launch |
| **01:30:32** | **instance 1 crashes** |
| 01:30:41 | Nucleus grabs instance 1 and only then injects ProtoInput |

Injection happens 9 s *after* the process was already dead, which is also why the WER module list has
no `ProtoInputHooks64.dll`. The process died before injection was attempted.

Crash signature, from WER: `EventType=BEX64`, `c0000005`, faulting address `0x0000000000000008`, a
null pointer plus 8, faulting module "unknown". 84 loaded modules against 125 and 135 in the two
earlier crashes, so it died far earlier in startup. `d3d11.dll` and `dxgi.dll` were mapped but
`nvwgf2umx.dll`, the NVIDIA D3D11 user-mode driver, was not, which places the crash **inside D3D11
device creation**.

Only instance 1 crashed. Instance 0 ran the same 12 preset dvars and survived, and the run was
stopped by hand at 01:31:37, so instances 2 and 3 never launched.

### What the crash config proved

Because instance 1 crashed it never rewrote `config_mp.cfg`, so the file on disk is exactly what the
handler wrote. Instance 0 exited cleanly and rewrote its own, so comparing the two shows which values
HMW **rejected**:

```
dvar                  written   instance 0 kept
r_picmip              3         3
r_picmip_bump         3         3
r_picmip_spec         3         3
r_picmip_water        3         1     <- silently clamped
sm_enable             0         0
```

`r_picmip_water` maxes out at **1**, not 3. All presets were corrected. Everything else, including
`sm_enable "0"`, was accepted and persisted, so those values are not invalid.

### Architecture this uncovered

The crashing process's module list shows the per-instance `hmw-mod.exe` copy isolates less than it
appears to. The real game binary and its DLLs come from shared locations:

```
C:\Users\gargr\AppData\Local\hmw-mod\bin\h1_mp64_ship.exe
C:\Users\gargr\AppData\Local\Temp\h1-tlsdll.dll
...\steamapps\common\Call of Duty Modern Warfare Remastered\{D3DCOMPILER_47,steam_api64,amd_ags_x64,bink2w64}.dll
```

`Instance1\hmw-mod.exe` is a byte-identical copy of the install exe, but it loads the actual game out
of `%LOCALAPPDATA%\hmw-mod\bin`, which every instance shares. Worth knowing before blaming
per-instance state for anything.

### Changes made

- `r_picmip_water` corrected to its real maximum of 1 in every preset. This is the one proven bug.
- `sm_enable "0"` removed from `Low` and left commented out with a note. It is the most invasive
  value in the preset, and renderer init is where the crash happened, but the game accepted it and
  instance 0 ran with it, so it is a suspect and not a proven cause. `Low` now reduces
  `sm_maxLightsWithShadows` to 1 instead.
- `DebugLog` was found set back to `False` in `Settings.ini`, which is why there is no
  `debug-log.txt` for this run at all. Set back to `True`.

### Still unproven

The graphics preset is a suspect because it is the only new thing that affects startup before the
grab, and the crash is in renderer init. It is **not** proven: instance 0 ran the identical config.
To settle it, run 4 instances with **Graphics = Default**. If instance 1 still dies 6 s in, the
preset is exonerated and the cause is in the multi-instance startup path. If it survives, the preset
is confirmed and the next step is bisecting `Low.cfg`.

Note also that 4 instances have never yet started successfully, so that path is untested independently
of the preset.

## Graphics presets

Nucleus game options menu, **"Graphics preset for every instance"**: `Default`, `Low`, `Medium`,
`High`, `Extra`. Drop it for 4 instances, raise it for 2. It applies to every instance.

`Default` is the default selection and changes nothing, so an existing setup behaves exactly as
before until a preset is picked.

Each other entry is a plain text file of `seta` lines in `handlers\HorizonMW\Graphics\`. **They are
meant to be edited.** Only the dvars a file actually lists are touched; everything else is left as
it was.

### Why files rather than the stock handler's approach

The stock MWR handler implements the same option by copying a whole prebuilt config over
`players2\config_mp.cfg`:

```js
var savePkgOrigin = System.IO.Path.Combine(Game.Folder, "Config\\config_mp_low_opt.cfg");
System.IO.File.Copy(savePkgOrigin, savePath, true);
```

That is not usable here for two reasons. It would discard everything this handler writes
per-instance, the player name, the windowed-mode dvars and the FPS setting, and those shipped
configs use MWR's *hashed* dvar names (`seta 0x617FB3B4 "1"`), which HMW's config does not use.

### Why the shipped presets are conservative

HMW has no master quality dvar, just ~15 individual ones, and several are string enums whose other
accepted values are undocumented:

```
seta sm_tileResolution "High"
seta r_postAA "None"
seta r_depthPrepass "All"
seta sm_cacheSpotShadows "Disabled"
```

A rejected value is *silently ignored* by this engine rather than reported. That is exactly how
`r_mode "2560x720"` got quietly rewritten to `2560x1440`, which is what put a window half
off-screen and crashed an instance. So the shipped presets only set dvars whose type and direction
are unambiguous: the `r_picmip` family, `r_texFilterAniso*`, `sm_enable`,
`sm_maxLightsWithShadows`, `r_drawWater`, `fx_marks`, `ai_corpseLimit`, `ragdoll_mp_limit`,
`r_vsync`. `Extra` also sets `sm_tileResolution "High"`, and only because `"High"` is the value the
untouched install already had, so it is known to be accepted.

Treat the shipped values as a starting point, not as HMW's own presets. They are not, and there is
no way to read HMW's real preset tables from outside the game.

### Capturing a preset that is guaranteed valid

`Capture-GraphicsPreset.ps1` builds a preset from the game's own values, so nothing is guessed:

```powershell
# 1. launch through Nucleus with Graphics = Default
# 2. set the graphics you want in one instance and apply
# 3. quit that instance, so HMW flushes config_mp.cfg
cd C:\NucleusCoop\handlers\HorizonMW
.\Capture-GraphicsPreset.ps1 -Name Low -Instance 0 -Force
```

It warns if `hmw-mod.exe` is still running, because HMW only writes `config_mp.cfg` on exit, so a
capture taken while the game is open misses whatever was just changed in the menu.

### Dvars a preset may never set

`r_fullscreen`, `r_fullscreenWindow`, `r_mode`, `vid_xpos`, `vid_ypos`, `name`.

These are ignored with a log line even if a preset file lists them, because the handler owns them.
A preset putting `r_fullscreen` back to `"1"` or pinning `vid_ypos` at a slice offset would undo the
two fixes that each took a crash to find, and setting `name` would collapse every instance onto one
player profile. There is a test that empties the blocklist and confirms the same preset file then
does break all three, so the guard is doing real work.

Preset application runs *after* the windowed-mode and FPS passes, so a preset can override things
like `r_renderResolutionNative`, but not the blocked list.

## Frame cap

Nucleus game options menu, **"Frame cap per instance (fps)"**: `60`, `90`, `144`, `240`. Written to
every instance as `com_maxfps`. `60` is first and therefore the default.

This is the largest GPU saving available in the handler and it costs nothing visually. The install
config ships `com_maxfps "0"`, meaning uncapped, so each instance renders as fast as it can and
several instances compete for one GPU producing frames nobody sees. On a 240 Hz display, four
uncapped instances are asking for up to 960 frames a second.

Every offered value divides 240 exactly, so frames land on refresh boundaries: `240/4 = 60`,
`240/2 = 120` near the `144` entry. There is deliberately **no uncapped choice**, because uncapped is
the setting the option exists to prevent. An unrecognised or missing selection falls back to `60`
with a log line rather than being written through, for the same reason: skipping would leave
`com_maxfps "0"`, and `com_maxfps "abc"` in a config is indistinguishable from a GPU that cannot keep
up, which is a miserable thing to diagnose.

`com_maxfps` is on the preset blocklist, so a hand-edited preset file cannot quietly outrank the
dropdown, and the cap is applied *after* the preset pass so the dropdown is the last word. Both
properties have tests, including one that reverses the order and requires a failure.

Sizing guidance, for a 1080p display with four instances in a 2×2 grid:

| Instances | Each window | Total pixels/frame | Suggested cap |
|---|---|---|---|
| 2 | 960×1080 | 2.07 MP | 120 or 144 |
| 3 | 960×540 | 1.55 MP | 90 |
| 4 | 960×540 | 2.07 MP | 60 |

The cap reduces GPU *time*, not GPU *memory*. That distinction survived measurement; the claim that
used to sit here, that the preset matters more than the cap because four instances need about 22.5 GB
of video memory, did not.

**The graphics preset does not change video memory on this card.** Measured with four instances up,
per-process `Dedicated Usage`:

| Preset | Render | Per instance | Card |
|---|---|---|---|
| `Low` | 1440p | 3,791 MiB | 15,718 of 16,303 |
| `Low` | 540p | 3,806 MiB | 15,796 of 16,303 |
| `Minimum` | 540p, shadows off | 3,810 MiB | 15,789 of 16,303 |

Cutting the render target to a seventh of the pixels moved it by 0.4%. Turning shadows, the shadow
atlas, shadow-casting lights and dynamic lights off moved it by another 0.1%. The card lands at
96-97% whatever the settings say, which reads as the game or the driver filling what is free with
evictable caches rather than requiring ~3.8 GB per instance.

The 5,463 MiB figure that used to be quoted here was two instances at `Default` divided by two, and
the 22.5 GB projection multiplied that estimate by four. Both are withdrawn. Corroboration: the same
game ran four instances on an 11 GB 2080 Ti with the same amount of system RAM, which fits "takes what
is free" and does not fit a 3.8 GB requirement.

**Confirmed against a prediction made before the measurement.** If each instance takes what is free
rather than what it needs, then per-instance video memory should be roughly the card divided by the
instance count, and the card should stay near 96% whatever that count is:

| Instances | Card | Per instance | Predicted |
|---|---|---|---|
| 2 | 13,275 MiB | 6,342 MiB | — |
| 3 | 15,299 MiB | 5,100 MiB | ~5,200 MiB |
| 4 | 15,239 MiB | 3,810 MiB | — |

Three instances were predicted at ~5,200 MiB each from the 2- and 4-instance figures, and measured at
5,100. Watched live, two instances of a four-instance session exiting took the survivors from
3,810 MiB each to 6,343 MiB each within seconds, without either of them loading anything.

**So video memory does not decide how many instances fit, and a card at 96% is not a warning sign.**
System RAM does scale with the instance count and is the number to watch: 20.9 GB of 31.2 with three
instances, 30.6 GB with four.

So pick a preset for how the game looks and for GPU time, not to make instances fit.

## FPS counter

On in every instance by default. Set `HMW_SHOW_FPS = false` at the top of `HorizonMW.js` to leave
whatever each player last chose in-game instead.

The dvar is **`cg_infobar_fps`**, not the stock `cg_drawFPS`. That was settled empirically rather
than guessed: the counter was toggled on in-game in one instance, then that instance's
`config_mp.cfg` was diffed against another's. `cg_infobar_fps` was the only render dvar that moved,
and `cg_drawFPS` stayed `"0"` in both, so writing the stock dvar would have done nothing visible
and writing both risks two overlapping readouts.

`cg_drawFPSLabels` is already `"1"` out of the box and is left alone. Worth knowing:
`seta cg_drawFPS ` is a prefix of `seta cg_drawFPSLabels `, so `hmwSetCfgValue`'s trailing space is
what keeps them apart. There are tests for both that collision and for the opt-out path.

Reapplied on every launch, like the windowed-mode pass, because HMW rewrites `config_mp.cfg` on
exit. A player who turns the counter off in-game therefore gets it back next launch unless
`HMW_SHOW_FPS` is false.

## Session 5 - instance 1 crashed during "reposition, resize and strip borders"

Session 4 looked much better but instance 1 died just as it was moved to its slice. The Nucleus
debug log puts the crash and the resize at the same second:

```
[00:49:28] Attempting to reposition, resize and strip borders for instance 0 (pid 23332)   <- survived
[00:49:41] Attempting to reposition, resize and strip borders for instance 1 (pid 18536)
[00:49:41] *** hmw-mod.exe faults, exception e06d7363 in KERNELBASE.dll ***
[00:49:43] ERROR - ResetWindows was unsuccessful for instance 1
```

`0xe06d7363` is the MSVC C++ exception marker, so HMW threw and nothing caught it. `ResetWindows`
then "failed" only because the process was already gone. This is a different failure from the
session 2 crash, which was `0xc0000005` in `ntdll` with no ProtoInput module loaded; here
`ProtoInputHooks64.dll` is in the module list and D3D11 came up, so injection is fine.

Two independent causes, both self-inflicted by the session 4 fix.

### 1. r_mode was silently rejected, which made vid_ypos put the window off-screen

Both instances rewrote `r_mode` back to `2560x1440` on exit. `r_mode` only accepts a resolution the
monitor enumerates, and `2560x720` is not one of the 23 this display offers, where the only `*x720`
entry is `1280x720`. So the split-size write achieved nothing, and the visual improvement in
session 4 came entirely from `r_fullscreen "0"`, which let Nucleus resize the window.

That matters because of what it does to `vid_ypos`. With `r_mode` back at native, instance 1 was
told to create a **2560x1440** window at **y=720** on a **1440** tall screen, so half of it hung off
the bottom. Instance 0 got `y=0` and was entirely on-screen. That is the only value that differed
between the instance that crashed and the instance that survived.

Sizing and positioning are now left entirely to Nucleus. `r_mode` is not written at all, and
`vid_xpos`/`vid_ypos` are pinned back to the stock `-1`.

Pinning them explicitly rather than just not writing them is the point: an instance set up by the
session 4 build still has `vid_ypos "720"` on disk, and HMW rewrites `config_mp.cfg` on exit, so
merely stopping would have let the crash reproduce forever. There is a test for exactly that.

### 2. The last instance gets far less startup grace than the others

Every instance except the last is repositioned when the *next* one is grabbed. The last one is
repositioned immediately during "final preperations":

| | launch | repositioned | grace |
| --- | --- | --- | --- |
| instance 0 | 00:48:43 | 00:49:28 | 45 s, survived |
| instance 1 | 00:49:13 | 00:49:41 | 28 s, crashed |

`PauseBetweenStarts` is what buys that time, so it goes from 10 to 25, putting the last instance at
roughly 43 s. `PauseBetweenProcessGrab` stays at 15 so the earlier "didn't reposition fast enough"
complaint does not come back. Two-player startup gets about 15 s longer.

## Session 4 - the second instance was cut off at the split boundary

The handler set `Game.SupportsPositioning` and `Game.ResetWindows` and left it there, writing no
resolution dvars at all. Both instances were therefore launching with the config they inherited
from the install:

```
seta r_fullscreen       "1"
seta r_fullscreenWindow "1"
seta r_mode             "2560x1440"
```

On this single 2560x1440 monitor that means each instance rendered a full-screen 2560x1440
backbuffer. Nucleus moved and resized the *window*, but the game kept rendering full-screen, so
for a horizontal 2-way split the second instance's window sits at y=720 with a 1440-tall client
area and everything below the split boundary is off-screen. Positioning alone cannot fix that;
the game has to be told to render smaller.

`hmwApplyViewport` now writes, on every launch:

| dvar | value | why |
| --- | --- | --- |
| `r_mode` | `<Width>x<Height>` | HMW stores resolution as one `WxH` string, not a width and a height dvar |
| `r_fullscreen` | `0` | windowed, so the window can be sized to the slice |
| `r_fullscreenWindow` | `0` | not borderless-fullscreen |
| `r_aspectRatio` | `auto` | a 2560x720 slice is not 16:9 |
| `r_renderResolutionNative` | `1` | render resolution follows the window |
| `vid_xpos` / `vid_ypos` | `PosX` / `PosY` | correct on the first frame instead of waiting for Nucleus to move it |

Two things worth knowing:

- **`r_renderResolution` is a megapixel count**, not a scale. The install had `"3.6864"`, which is
  exactly 2560x1440 / 1e6. Editing it per instance would mean recomputing that float, so
  `r_renderResolutionNative "1"` pins the render resolution to the window instead and the stale
  value is left alone.

  **Sizing that count to the slice was tried and measured as worthless. Do not try it again without
  new evidence.** Writing `r_renderResolutionNative "0"` plus `r_renderResolution "0.5184"` for a
  960x540 slice, confirmed applied in all four instance configs and in the handler log, moved
  per-instance video memory from **3,737 MiB to 3,791 MiB**: not at all.

  The measurement is `\GPU Process Memory(*)\Dedicated Usage` summed per PID, which agreed with
  `\GPU Adapter Memory(*)\Dedicated Usage` (15,763 MiB) and with `nvidia-smi` (15,718 MiB) to within
  1%. **Use `Dedicated Usage`, not `Local Usage`**: `Local Usage` reported 459 MiB per instance for
  the same processes at the same moment, roughly an eighth of the truth, and an earlier single sample
  of it also reported one instance at 4,685 MiB and its three siblings at ~800 MiB.

  Two conclusions. Whatever holds ~3.8 GB per instance is **resolution independent**, so it is assets
  rather than render targets, and the remaining levers are asset-side. And the reasoning behind the
  attempt was wrong: a stale `"3.6864"` in the config was taken as proof the game was rendering at
  1440p into a 960x540 window, when it only ever proved the handler had not rewritten that line.

  The question that prompted it was still a fair one, and is still unanswered: a similar handler ran
  five instances on an 11 GB 2080 Ti, about 2,200 MiB each. That handler wrote the tile size into
  HMW's hashed-name dvars (`0x6E536C59 "1920"`, `0xF5470D48 "1200"`, which are real and present in
  this install). On this evidence that is not where the saving came from.
- **The Nucleus properties are `Context.PosX` and `Context.PosY`**, not `PositionX`/`PositionY`.
  Confirmed by reflection over `Nucleus.Gaming.dll`; `readme.txt` documents neither.

Rewritten on every launch rather than only when `players2` is seeded, because HMW saves
`config_mp.cfg` on exit and the split geometry changes with the player count and layout.

If the instances come up with a visible title bar stealing pixels, the first thing to try is
`r_fullscreenWindow "1"` with `r_fullscreen "0"`; on this engine that pairing is what usually
yields a borderless window. Nucleus's own `ResetWindows` handles border removal today, which is
why it is off.

### Testing this without launching the game

The viewport logic is a pure function of the four Nucleus numbers, so the suite drives it
directly, including the two mistakes that would otherwise ship silently:

- **dvar prefix collisions.** `hmwSetCfgValue` matches on `key + " "`, so `seta r_fullscreen `
  must not also match `seta r_fullscreenWindow `, and `seta r_renderResolutionNative ` must not
  match `seta r_renderResolution `. Both are asserted, along with a check that no dvar ends up
  duplicated.
- **CLR versus JS numbers.** Nucleus supplies `Context.Width` as a .NET `Int32`, not a JS number.
  Every literal-driven test would still pass if `parseInt` could not read that, while the real
  handler no-opped. The suite builds a CLR object with `Int32` properties, hands it to Jint as
  `Context`, and asserts the config is actually written. Jint does surface it as a JS `number`,
  so it works, but the test now pins that.

### Why F2 did nothing, and the fix

The watcher log gave it away:

```
[00:08:31] F2: connecting guests 0, 1
[00:08:31]   instance 0 1 pid 4184 22428
```

`Index` printed `0 1` and `Id` printed `4184 22428`, so those were not two guests, they were one
nested array. `Get-HmwInstances` ended with `,($result | Sort-Object Index)`. The unary comma
wraps the array, returning it unrolls the *outer* array and emits the inner array as a single
pipeline item, and `@(...)` then collects that one item. So `$all.Count` was 1 and its only
element was the whole array.

One line, three failures:

1. `$_.Index -ne 0` compared against an array, which returns a non-empty array, which is truthy,
   so **instance 0 was never excluded** and the host was told to connect to itself.
2. `$g.Handle` was an array of two handles, so binding it to `[IntPtr]$Handle` threw.
3. That exception escaped the loop into `finally`, which **restored the identity files while the
   game was still running** and killed the watcher, 4 s after F2.

Fixes:

- `Select-HmwGuest` emits objects one at a time; no unary comma anywhere. It is a pure function
  taking the process list as a parameter, so `-SelfTest` drives it with synthetic data. The
  suite asserts the exact regression (`each item is a single object`) plus instance-0 exclusion
  and numeric ordering, and the old line was replayed against those assertions to confirm it
  reproduces `instance 0 1 pid 4184 22428` exactly.
- The watcher only restores identity on the idle-exit path, when the game vanished without
  `Game.OnStop` running. An exception now logs and restores nothing.
- Wait for F2 to be released before sending anything, so a held key cannot leak into the game
  or start the sequence twice.
- `Stop-PreviousWatchers` now requires `-File` in the command line. Matching the script name
  alone also matched any shell that merely mentioned it, which is not hypothetical: a diagnostic
  command in this repo's own development killed itself that way.

### The F2 sequence

Per guest, in order, and only for guests (instance 0 is always excluded):

```
bring the guest window to the foreground, and verify it really is foreground
{~}                        open the console
connect 127.0.0.1:27016    type the command
{ENTER}                    run it
{~}                        close the console
```

Foreground is attempted up to 8 times, 250 ms apart, checking `GetForegroundWindow` each time;
after the third failure it taps Alt, which loosens Windows' foreground lock. A guest that never
comes to the foreground is skipped rather than risk typing the command into the wrong window.
Guests always connect to the host's `27016`, never to their own port.

This is the `KeysToggle` variant and it is the default. The script also has `PostToggle` and
`PostNoToggle`, which post window messages instead and need no focus change, mirroring the
`ControlSend` approach in birden's AutoIt implementation. To try one without relaunching
Nucleus, while the instances are up:

```powershell
powershell -NoProfile -STA -File "C:\NucleusCoop\handlers\HorizonMW\HMWConnectHotkey.ps1" -TestConnect
powershell -NoProfile -STA -File "...\HMWConnectHotkey.ps1" -TestConnect -Variant PostToggle
```

That fires one attempt immediately, prints the tail of the log, and exits. Change
`$DefaultVariant` at the top of the script if a different variant proves better.

Pressing F2 again re-runs the whole sequence, which is useful if a guest failed to connect,
dropped, launched late, or the host started a new match.

## Tests

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-all.ps1
```

Runs the handler helpers under Nucleus' own `Jint.dll` against a temp sandbox, the F2 guest
selection self test, and a syntax check of every `.ps1` plus `HorizonMW.js`. Nothing outside the
sandbox is touched.

## The startup crash, identified (1 Aug 2026, 15:11 and 15:15)

Instance 1 died 27 s after launch and Nucleus stopped, having set up one instance. A retry then
lost instance 2. Both dumps were read, and **this is the failure that has been misreported as
"ProtoInput failed to inject" five separate times.** It is neither ProtoInput nor the graphics
preset nor a resource limit.

| | dump `17588`, 15:11:53 | dump `2264`, 15:15:57 |
|---|---|---|
| exception | `0xe06d7363` C++ EH | `0xc0000005` |
| raised by | `hmw_mod` (base `0x160000000`) | `rip = 0x3bf36ae2`, **unmapped** |
| via | `KERNELBASE!RaiseException` | return address inside `h1_mp64_ship` |
| ProtoInput | **loaded** | **not loaded** |

The frame below `RaiseException` carries address/size pairs one 64 KB granule apart:

```
00000001`d1ad0000  00000000`00010000
00000001`d1ae0000  00000000`00010000
```

That is a hook library walking candidate slots looking for a free 64 KB block, and throwing when it
runs out. The throwing module is **`hmw-mod.exe` itself**, not ProtoInput: HMW statically links its
hooking library, which is why neither `minhook` nor `easyhook` appears as a loaded module. The other
dump is the same fault one step later: the game calls a hooked function whose target was never
validly allocated, and jumps into unmapped memory.

**Why it ran out, measured.** An x64 hook patches a `rel32` jump, so the trampoline has to land within
±2 GB of the code being hooked. Against `h1_mp64_ship` at `0x140000000`, 283 MB of image:

| | |
|---|---|
| distance from the image end to the slot being tried | 2,147,203,584 bytes |
| `rel32` limit, 2^31 - 1 | 2,147,483,647 bytes |
| **headroom remaining** | **280,063 bytes, 0.27 MB** |

The library had scanned to within a quarter of a megabyte of the absolute edge of its reach. Everything
nearer the game image was already taken, and the next step ran off the end and threw.

**So the constraint is a 2 GB window of virtual address space next to the game image, not the amount of
memory in the machine.** That explains the whole shape of this bug: it is untouched by the pagefile, by
16 GB of video memory and by 31 GB of RAM, because none of those widen that window. It is
nondeterministic because allocation order varies with load timing. And it is deterministic *in the
crash address* because neither executable sets `DYNAMICBASE`: `hmw-mod.exe` has
`DllCharacteristics 0x8120` and `h1_mp64_ship.exe` `0xC120`, so both load at fixed bases every time and
a computed-but-invalid pointer reproduces to the byte.

One practical consequence, offered as a hypothesis rather than a measurement: anything that makes the
game reserve more address space early, which is what higher texture settings do, crowds that window
before the hooks are installed. Every observed four-instance success so far has been at `Low` or
`Minimum`; the failures cluster at `Medium`. That is 1 success against 3 failures at `Medium`, which is
suggestive and not proof.

`0x3bf36ae2` is byte-identical to the earlier dump `22232`. Both executables link at fixed bases,
`h1_mp64_ship` at `0x140000000` and `hmw_mod` at `0x160000000`, so a computed-but-invalid target
reproduces exactly rather than landing somewhere random. It looks like a 64-bit pointer that lost its
high half.

**Resources at the moment of the crash rule out every ceiling previously blamed:**

| | at crash | limit |
|---|---|---|
| instances up | 2 | 4 seen working |
| physical RAM | 12.3 GB | 31.2 GB |
| commit | 33.2 GB | 95.2 GB |
| video memory | 13,311 MiB | 16,303 MiB |

So it is a memory-*layout* lottery at hook time, not a memory-*quantity* problem, which is why it
survived the pagefile fix, ignores the graphics preset, and struck a run whose only change from a
successful one was the frame cap. **It is nondeterministic: relaunch.** One caveat worth stating: the
earlier `0xe06d7363` pair on 1 Aug was attributed to commit exhaustion, and the arithmetic there was
sound, but the same exception now appears with 62 GB of commit free. Commit exhaustion can trigger
this code path; it is not the only thing that does.

## Troubleshooting

Three logs:

- `%TEMP%\HorizonMWHandler.log` - per-instance handler steps: ports, GUIDs, identity
  backup/restore, watcher startup.
- `%TEMP%\HMWConnectHotkey.log` - watcher lifecycle and every F2 press.
- `C:\NucleusCoop\debug-log.txt` - the Nucleus side, including ProtoInput injection errors.
  Needs `DebugLog=True` in `Settings.ini`. **Nucleus deletes this file when that setting is off**,
  so turn it on and leave it on rather than toggling it after a bad run.

### "Savefile is corrupted!" for the same players every session

Fixed automatically since 23 Aug 2026; this is here to explain what it was.

The dialog reads *"Savefile is corrupted! Backups is saved in your
...\Instance1/players2_backups"* and tells you to pick the second newest backup.
**Do not follow that advice.** `players2_backups` held exactly one backup, from 31 July,
with an empty `user\` folder, so restoring it would have destroyed the good save.

The real fault was `players2\user\hmwcdta` being **entirely zero bytes**:

| instance | hmwcdta | verdict |
|---|---|---|
| Instance0 | 237 bytes, 0 non-zero | corrupt |
| Instance1 | 240 bytes, 0 non-zero | corrupt |
| Instance2 | 220 bytes, 218 non-zero | fine |
| Instance3 | 212 bytes, 210 non-zero | fine |

That is what a write killed mid-flight looks like: Windows extends the file to its final
length, the process dies before the data is flushed, and the tail reads back as NULs.
Both were stamped 18 Aug 22:06:36-38, the same instant their settings files were written,
which is session shutdown. HMW then refuses to overwrite a save it considers corrupt, so
the same two players were nagged every session while the other two were never affected.

Nothing was lost. `hmwdta`, the actual progression file, decompresses cleanly to 21,076
bytes in every instance, including the two that showed the dialog. `hmwcdta` is small:
3,716 bytes decompressed, only 297 of them non-zero.

Both save files are `[4-byte checksum][zlib stream]`, which is how this was diagnosed:
`hmwdta` inflated in all four instances, `hmwcdta` had no zlib header at all in two.

`hmwRepairZeroedSave` now runs on every launch against `hmwcdta`, `hmwdta` and both
`settings_*.zip.h1`. A file that exists, is non-empty and is entirely zeros gets deleted
so the seeding immediately restores the install's valid copy. The test is exact rather
than a heuristic, because it deletes files: a single non-zero byte anywhere protects the
file, and a zero-length file is a legitimate first-launch placeholder. Six tests pin
those boundaries, plus one asserting the repair runs *before* the seeding, since every
seed helper returns early when the destination already exists.

An earlier theory, that the shared `%LOCALAPPDATA%\hmw-mod` keypair was being rewritten
by each guest and invalidating saves, was wrong. It predicted the fault would spread to
players 3 and 4, and it did not.

### "ProtoInput failed to inject" usually means the game died first

This message is reported three times out of three in the logs here **after** the game process had
already exited, and it says nothing about ProtoInput. Nucleus launches, waits
`PauseBetweenProcessGrab` seconds, then tries to grab the pid; if the process died during that
wait, the grab fails and this is the error you see.

Before investigating injection, subtract the two timestamps:

```
launch time (handler log "=== Play() instance N")
+ PauseBetweenProcessGrab (45)
= when injection was actually attempted
```

Compare that against the fault time in event ID 1000. In every case here the game had died 10 to
39 seconds *before* injection was due, and `ProtoInputHooks64.dll` was absent from the crash's
module list, which proves ProtoInput never touched the process. Then reboot, see
[the startup crash is per-boot](#the-startup-crash-is-per-boot-not-random).

For a game crash, the most informative source is the Windows Error Reporting record:

```powershell
Get-WinEvent -FilterHashtable @{LogName='Application'; Id=1000} |
  Where-Object { $_.Message -match 'hmw-mod' } | Select-Object -First 1 -Expand Message
Get-ChildItem "$env:ProgramData\Microsoft\Windows\WER\ReportArchive" -Directory |
  Where-Object Name -like 'AppCrash_hmw-mod.exe*' | Sort-Object LastWriteTime -Desc |
  Select-Object -First 1 | Get-ChildItem | Get-Content | Select-String 'LoadedModule|Sig\['
```

The loaded module list tells you whether ProtoInput actually got in, and the fault offset plus
the interval between process start and crash tells you whether the crash coincides with
`PauseBetweenProcessGrab`.

If Nucleus is killed hard mid-session, `%LOCALAPPDATA%\hmw-mod\*.nucleus-original` may still be
present. Launch a session and close it normally, or copy those files back over their originals
by hand.
