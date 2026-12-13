# AI Prompt — Generate a Custom PC Gaming Optimizer (`installer.exe` + `uninstaller.exe`)

Copy and paste the prompt below into your AI coding assistant (e.g., Antigravity, Cursor, Claude Code, Copilot) from the root of this repository.

---

## Prompt to Copy

```text
Inspect my PC hardware and current Windows configuration (read-only first), then build a tailored, reversible, real OS-level gaming optimizer for my exact machine using this repository's structure.

Requirements:
1. Audit my exact hardware & OS first:
   - Exact model (Win32_ComputerSystem / Win32_BaseBoard), CPU, GPU (integrated APU vs discrete GPU), RAM (total + usable/free), storage type (NVMe/SATA), OS version/build, active power plan, and monitor refresh rate.
   - Check whether I am on a TDP-limited handheld/laptop APU vs a desktop PC. Do NOT apply desktop-only tweaks that hurt TDP/thermal budgets on handheld/laptop APUs (for example, avoid disabling dynamic tick, forcing global high-resolution timer requests, forcing HPET, disabling prefetcher, or disabling USB Ethernet offloads on a Ryzen Z1 Extreme / similar handheld APU).
   - Check current values of registry keys, power indices, services, scheduled tasks, and startup apps BEFORE deciding what to change.

2. Real OS-level optimizations ONLY:
   - Do NOT edit game config files (like Fortnite's GameUserSettings.ini). Focus on real Windows scheduler, power throttling, MMCSS, NTFS/boot overhead, DWM latency, bloat/telemetry policies, safe background services, and non-essential startup entries.
   - Never disable services needed for networking, Bluetooth, audio, anti-cheat (EAC/BattlEye), GPU drivers, or platform services (e.g., GamingServices / Xbox sign-in if used).
   - Wrap individual writes (registry, scheduled tasks, services, power, BCD) in try/catch so Windows-protected keys print [WARN] instead of crashing.

3. Safety & full reversibility:
   - Always create a Windows System Restore Point FIRST and abort before making any changes if restore point creation fails.
   - Save every original value to backup/original_state.json relative to the executable's directory ($WorkDir). Never overwrite an existing backup entry; only append newly introduced items.
   - Make install.ps1 idempotent: skip any tweak that is already applied ([SKIP]).
   - Make uninstall.ps1 restore every single backed-up setting (registry value or remove if it didn't previously exist, power plan & indices, services + original running status, scheduled tasks, startup entries, and any optional BCD/NIC settings if recorded).

4. Output format:
   - Create src/<my-device-slug>/install.ps1 and src/<my-device-slug>/uninstall.ps1 (accepting [string]$WorkDir parameter passed by src/Launcher.cs).
   - Syntax-check both PowerShell scripts with the PowerShell AST parser (0 errors).
   - Compile them with scripts/build.ps1 -Device <my-device-slug> to produce:
     - output/<my-device-slug>/installer.exe
     - output/<my-device-slug>/uninstaller.exe
   - Do NOT commit backup/ or any personal machine state to git.
```

---

## Repository Conventions
- **`src/Launcher.cs`**: Minimal UAC-elevated C# wrapper compiled with .NET Framework `csc.exe`. Extracts its embedded `install.ps1` or `uninstall.ps1` to a temp file, runs it with `-WorkDir <exe folder>`, and cleans up the temp file on exit.
- **`src/app.manifest`**: Requests Administrator privileges (`requireAdministrator`) automatically when double-clicked.
- **`scripts/build.ps1`**: Compiles `src/<device>/` into `output/<device>/installer.exe` and `output/<device>/uninstaller.exe`.
- **`output/<device>/`**: End-user deliverables — only two executables (`installer.exe` and `uninstaller.exe`). `backup/original_state.json` is created next to them when run.
