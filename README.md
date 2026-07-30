# Food Chain Roblox workspace

This repository is the D-local bootstrap for the approved Food Chain plan. Todo 1 contains only
the pinned toolchain, a minimal unpublished Rojo place, and the reusable Studio multiplayer
oracle. It deliberately contains no Todo 2+ game logic and does not publish or contact Roblox
cloud game services.

## Bootstrap

Run from `D:\develop\game\roblox` in PowerShell 7:

```powershell
pwsh -NoProfile -File scripts/bootstrap.ps1 -Manifest rokit.toml -Lane task-1
```

The script resolves the real Roblox-managed Studio executable before applying temporary D-local
tool environment overrides. Rokit 1.2.0 and all pinned payloads, caches, downloads, temporary
files, builds, and evidence remain below this repository. No user or machine environment variable
is changed.

After the implementation commit, bind the place to the clean HEAD and open it with the official
Studio CLI:

```powershell
$bootstrapSha = git rev-parse HEAD
pwsh -NoProfile -File scripts/bootstrap.ps1 -Manifest rokit.toml -Lane task-1 -Commit $bootstrapSha
pwsh -NoProfile -File scripts/open-studio.ps1 -Place (Resolve-Path build/bootstrap-smoke.rbxlx) -Commit $bootstrapSha -Lane task-1
pwsh -NoProfile -File scripts/run-studio-multiplayer.ps1 -Place (Resolve-Path build/bootstrap-smoke.rbxlx) -Commit $bootstrapSha -Lane task-1 -IncludeAdversarial
```

`open-studio.ps1` opens the file. MCP only attaches afterward. The project-local client command is
`cmd.exe /d /s /c %LOCALAPPDATA%\Roblox\mcp.bat`.

The runner requires the already-open, SHA-bound local place and uses
`list_roblox_studios`/`set_active_studio` before executing any code. Its bootstrap wall is 90
seconds (60-second inner readiness, 75-second watchdog, 15-second cleanup). The later full-round
timing/result shape is scaffolded in `tests/bootstrap/StudioHarnessContract.json`; no later game
logic is present here.

## Verification

```powershell
pwsh -NoProfile -File tests/bootstrap/Invoke-BootstrapContract.ps1 -Mode Full
.\.tools\rokit\rokit.exe --version
.\.tools\bin\rojo.exe --version
.\.tools\bin\stylua.exe --version
.\.tools\bin\selene.exe --version
git status --short
git log -1 --oneline
```

Generated state is ignored but never redirected outside D. See
[`docs/STORAGE_POLICY.md`](docs/STORAGE_POLICY.md) and
[`docs/EXTERNAL_RESOURCES.md`](docs/EXTERNAL_RESOURCES.md).
