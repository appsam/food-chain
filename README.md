# Food Chain Roblox workspace

This repository is the D-local source workspace for the approved Food Chain plan. Todo 1 pins the
toolchain and reusable Studio oracle; Todo 2 adds the Rojo source topology and repeatable local
checks/builds. The workspace does not publish or contact Roblox cloud game services.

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

## Source topology and repeatable commands

The Rojo source of truth is `default.project.json` plus the exact roots below. Generated
`build/*.rbxlx` places and `sourcemap.json` are ignored outputs.

```text
src/ReplicatedStorage/Shared
src/ServerScriptService/Services
src/ServerScriptService/World
src/StarterPlayer/StarterPlayerScripts/Controllers
src/StarterGui/App
tests/shared
tests/server
tests/integration
assets
build/                 # ignored generated output
```

The two composition roots use explicit, static startup order lists. They contain no gameplay rules
or dynamic service lookup.

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts/check.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts/build.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts/qa.ps1 -Suite topology
```

`check.ps1` uses only the pinned binaries under `.tools/`, validates the structured project tree,
and runs StyLua/Selene. `build.ps1` validates the tree, regenerates the sourcemap and place in
process-local D temporary paths, inspects the structured sourcemap for both composition roots,
then promotes the outputs. `qa.ps1` runs the positive commands and creates a temporary duplicate
instance-path project that must be rejected by `validate-topology.ps1`.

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
