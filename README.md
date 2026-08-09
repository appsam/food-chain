# Food Chain Roblox workspace

This repository is the local source workspace for the approved Food Chain plan. Todo 1 pins the
toolchain and reusable Studio oracle; Todo 2 adds the Rojo source topology and repeatable local
checks/builds; Todo 3 defines strict shared contracts, locked balance configuration, deterministic
randomness, and a service-free virtual profile store. The workspace does not publish or contact
Roblox cloud game services.

## macOS (Apple silicon)

Run these commands from the repository root. The checked-in local PowerShell runtime avoids a
machine-wide PowerShell dependency, and bootstrap reuses already-valid project tools before it
considers downloading a pinned platform archive.

```powershell
$pwsh = "./.tools/pwsh/pwsh"
& $pwsh -NoProfile -NonInteractive -File scripts/bootstrap.ps1 -Manifest rokit.toml -Lane task-1
& $pwsh -NoProfile -NonInteractive -File scripts/check.ps1
& $pwsh -NoProfile -NonInteractive -File scripts/build.ps1
```

Roblox Studio is resolved from `/Applications/RobloxStudio.app/Contents/MacOS/RobloxStudio` by
default. Set `ROBLOX_STUDIO_PATH` when Studio is installed elsewhere. Build and open the local
place, then list the open Studio instance through its bundled MCP server:

```powershell
$env:ROBLOX_STUDIO_PATH = "/Applications/RobloxStudio.app/Contents/MacOS/RobloxStudio"
& $pwsh -NoProfile -NonInteractive -File scripts/open-local-studio.ps1 -Place build/food-chain.rbxlx
& $pwsh -NoProfile -NonInteractive -File scripts/Invoke-RobloxMcp.ps1 -Operation ListStudios
```

After copying the returned Studio ID, an exact MCP code probe is:

```powershell
& $pwsh -NoProfile -NonInteractive -File scripts/Invoke-RobloxMcp.ps1 -Operation RunCode -StudioId "<studio-id>" -Code 'return "FOOD_CHAIN_MCP_OK"'
```

`Invoke-RobloxMcp.ps1` uses `StudioMCP` next to the resolved Studio executable on macOS. Set
`ROBLOX_MCP_PATH` only when that helper is installed elsewhere.

## Windows bootstrap and Studio

Run from `D:\develop\game\roblox` in PowerShell 7:

```powershell
pwsh -NoProfile -File scripts/bootstrap.ps1 -Manifest rokit.toml -Lane task-1
```

The script resolves the real Roblox-managed Studio executable before applying temporary
project-local tool environment overrides. Rokit 1.2.0 and all pinned payloads, caches, downloads,
temporary files, builds, and evidence remain below this repository. No user or machine environment
variable is changed.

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

## Shared contracts and Studio tests

Authoritative constants live in the small modules below `src/ReplicatedStorage/Shared/Config`.
Remote requests are parsed by `Shared/Net/RemoteContract` before downstream use. Tests support
filtered `config`, `decoder`, `rng`, and `profile-store` suites with the deterministic seed printed
in every result. External commerce entries remain disabled and contain no production identifiers.
The server-authoritative roster, reconnect, abort, and exact 440-second phase contract is documented
in [`docs/ROUND_LIFECYCLE.md`](docs/ROUND_LIFECYCLE.md).

Build the place before invoking the real Studio MCP test surface:

```powershell
pwsh -NoProfile -NonInteractive -ExecutionPolicy Bypass -File scripts/build.ps1
pwsh -NoProfile -NonInteractive -ExecutionPolicy Bypass -File tests/Invoke-Todo3StudioQa.ps1 `
  -Place build/food-chain.rbxlx -Suite all -Mode all -Seed 7302026 `
  -OutputPath .omo/evidence/todo-3/studio-all.json
```

`-Suite` accepts `config`, `decoder`, `rng`, `profile-store`, or `all`; `-Mode` accepts `happy`,
`failure`, or `all`. The wrapper uses a bounded task-owned Studio process, verifies the structured
`FOOD_CHAIN_TESTS_OK` result and literal counts, then closes only the process it launched.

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

Generated state is ignored and remains below the repository root. See
[`docs/STORAGE_POLICY.md`](docs/STORAGE_POLICY.md) and
[`docs/EXTERNAL_RESOURCES.md`](docs/EXTERNAL_RESOURCES.md).
