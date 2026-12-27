# PC Gaming Optimizer

One-click, reversible Windows OS-level gaming optimizations packaged as standalone executables (`installer.exe` and `uninstaller.exe`) — **zero game config files are touched**.

## Ready-to-Use Builds
| Device | Folder | Deliverables |
| --- | --- | --- |
| **ASUS ROG Ally (RC71L) — Ryzen Z1 Extreme** | [`output/rog-ally-z1-extreme/`](output/rog-ally-z1-extreme/) | `installer.exe`, `uninstaller.exe` |

## How to Use
1. Open your device folder in `output/<device>/`.
2. Double-click **`installer.exe`** and click **Yes** on the Administrator prompt.
   - Creates a Windows System Restore Point **first** (aborts if it fails).
   - Backs up all original values to `backup\original_state.json` in the same folder (never overwrites existing backups).
   - Skips anything already optimized (`[SKIP]`).
   - Includes **VBS/Hypervisor disable**, **Windows MPO disable** (fixes AMD RDNA3 micro-stutters & high-Hz idle blackouts), **Fortnite High CPU priority (`IFEO`)**, **Windows Defender Fortnite exclusion**, and proven APU-safe scheduler/power/service optimizations.
3. **Reboot your PC.**
4. To undo everything back to your exact original values, double-click **`uninstaller.exe`** and reboot.

> Keep `backup\original_state.json` in the same folder as `uninstaller.exe` so it can restore every original value.

## Using a Different PC?
Every PC has different hardware, power budgets, and Windows defaults (especially handheld APUs vs desktops).
Open **[`PROMPT.md`](PROMPT.md)** and paste the prompt into your own AI assistant so it audits *your* exact PC and generates a custom `output/<your-device>/installer.exe` and `uninstaller.exe`.

## Building From Source
```powershell
.\scripts\build.ps1 -Device rog-ally-z1-extreme
```
Requires Windows built-in .NET Framework 4.x `csc.exe` (`C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe`).
