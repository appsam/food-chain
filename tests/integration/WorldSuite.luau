--!strict

local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

type Counts = {
	ownedRoots: number,
	sectors: number,
	sockets: number,
	altarFaces: number,
	trapPads: number,
	spawnDirections: number,
	corridors: number,
	lobby: number,
	staging: number,
	killPlane: number,
}
type ValidationReport = {
	ok: boolean,
	worldVersion: string,
	fingerprint: string,
	counts: Counts,
	socketsPerSector: { [string]: number },
	corridorSamples: number,
	projectedLegal: number,
	mandatoryRoutePairs: number,
	legalTrapLayouts: number,
	tagsPresent: boolean,
	attributesPresent: boolean,
	blockedFaceId: string?,
	blockedRouteId: string?,
	errors: { string },
}
type ContractReport = { ok: boolean, errors: { string } }
type Validator = {
	validate: (Instance) -> ValidationReport,
	validateContract: (unknown) -> ContractReport,
}
type Builder = { rebuild: () -> Instance }
type AltarQuery = { face: (Instance, number) -> BasePart? }
type Traversal = { run: (Instance) -> { count: number, names: { string } } }
type GeometryProbe = { run: (Instance, Validator) -> unknown }
type AdversarialHarness = {
	blockedMandatoryRoute: (Instance, Validator) -> unknown,
	malformedContract: (Validator) -> unknown,
	duplicateSocketId: (Instance, Validator) -> unknown,
	forbiddenTrapMetadata: (Instance, Validator) -> unknown,
	staleWorldVersion: (Instance, Validator) -> unknown,
	unownedRootConflict: (Instance, Builder, Validator) -> unknown,
}

local function expectEqual(actual: unknown, expected: unknown, label: string)
	if actual ~= expected then
		error(`{label}: expected={tostring(expected)} actual={tostring(actual)}`)
	end
end

local function worldModule(name: string): ModuleScript
	local world = ServerScriptService:FindFirstChild("World")
	local moduleScript = if world then world:FindFirstChild(name) else nil
	if moduleScript == nil or not moduleScript:IsA("ModuleScript") then
		error(`WORLD_MODULE_MISSING:{name}`)
	end
	return moduleScript
end

local function worldRoot(): Instance
	local root = Workspace:FindFirstChild("FoodChainWorld")
	if root == nil then
		root = Workspace:WaitForChild("FoodChainWorld", 5)
	end
	if root == nil then
		error("WORLD_ROOT_MISSING")
	end
	return root
end

local function validator(): Validator
	return require(worldModule("WorldValidator")) :: Validator
end

local function altarQuery(): AltarQuery
	return require(worldModule("AltarWorldQuery")) :: AltarQuery
end

local function traversalHarness(): Traversal
	local testsFolder = ServerScriptService:FindFirstChild("Tests")
	local support = if testsFolder then testsFolder:FindFirstChild("Support") else nil
	local moduleScript = if support then support:FindFirstChild("WorldTraversalHarness") else nil
	if moduleScript == nil or not moduleScript:IsA("ModuleScript") then
		error("WORLD_TRAVERSAL_HARNESS_MISSING")
	end
	return require(moduleScript) :: Traversal
end

local function geometryProbe(): GeometryProbe
	local testsFolder = ServerScriptService:FindFirstChild("Tests")
	local support = if testsFolder then testsFolder:FindFirstChild("Support") else nil
	local moduleScript = if support then support:FindFirstChild("WorldGeometryProbe") else nil
	if moduleScript == nil or not moduleScript:IsA("ModuleScript") then
		error("WORLD_GEOMETRY_PROBE_MISSING")
	end
	return require(moduleScript) :: GeometryProbe
end

local function adversarialHarness(): AdversarialHarness
	local testsFolder = ServerScriptService:FindFirstChild("Tests")
	local support = if testsFolder then testsFolder:FindFirstChild("Support") else nil
	local moduleScript = if support then support:FindFirstChild("WorldAdversarialHarness") else nil
	if moduleScript == nil or not moduleScript:IsA("ModuleScript") then
		error("WORLD_ADVERSARIAL_HARNESS_MISSING")
	end
	return require(moduleScript) :: AdversarialHarness
end

local function expectValid(report: ValidationReport)
	if not report.ok then
		error(`WORLD_VALIDATION_FAILED:{table.concat(report.errors, "|")}`)
	end
end

local tests = {
	{
		name = "built-world-satisfies-locked-spatial-contract",
		class = "happy",
		run = function(_seed: number): unknown
			local root = worldRoot()
			local report = validator().validate(root)
			expectValid(report)
			expectEqual(report.worldVersion, "food-chain-world-v1", "world version")
			expectEqual(report.counts.ownedRoots, 1, "owned roots")
			expectEqual(report.counts.sectors, 4, "sectors")
			expectEqual(report.counts.sockets, 72, "sockets")
			expectEqual(report.counts.altarFaces, 4, "altar faces")
			expectEqual(report.counts.spawnDirections, 12, "spawn directions")
			expectEqual(report.counts.corridors, 12, "corridors")
			expectEqual(report.counts.lobby, 1, "lobby")
			expectEqual(report.counts.staging, 1, "staging")
			expectEqual(report.counts.killPlane, 1, "kill plane")
			expectEqual(report.corridorSamples, 612, "corridor samples")
			expectEqual(report.projectedLegal, 12, "radius-58 projections")
			expectEqual(report.mandatoryRoutePairs, 16, "mandatory route pairs")
			expectEqual(report.legalTrapLayouts, 4096, "legal trap layouts")
			expectEqual(report.tagsPresent, true, "required tags")
			expectEqual(report.attributesPresent, true, "required attributes")
			for _, sectorId in ipairs({ "NORTH", "EAST", "SOUTH", "WEST" }) do
				expectEqual(report.socketsPerSector[sectorId], 18, `sockets in {sectorId}`)
			end
			return {
				worldVersion = report.worldVersion,
				fingerprint = report.fingerprint,
				counts = report.counts,
				socketsPerSector = report.socketsPerSector,
				corridorSamples = report.corridorSamples,
				projectedLegal = report.projectedLegal,
				mandatoryRoutePairs = report.mandatoryRoutePairs,
				legalTrapLayouts = report.legalTrapLayouts,
			}
		end,
	},
	{
		name = "fixed-version-rebuild-is-idempotent-and-deterministic",
		class = "happy",
		run = function(_seed: number): unknown
			worldRoot()
			local builder = require(worldModule("WorldBuilder")) :: Builder
			local first = builder.rebuild()
			local firstReport = validator().validate(first)
			expectValid(firstReport)
			local second = builder.rebuild()
			local secondReport = validator().validate(second)
			expectValid(secondReport)
			expectEqual(secondReport.fingerprint, firstReport.fingerprint, "rebuild fingerprint")
			expectEqual(secondReport.counts.ownedRoots, 1, "owned root after rebuild")
			return {
				worldVersion = secondReport.worldVersion,
				firstFingerprint = firstReport.fingerprint,
				secondFingerprint = secondReport.fingerprint,
				ownedRoots = secondReport.counts.ownedRoots,
			}
		end,
	},
	{
		name = "rebuilt-world-resolves-all-altar-faces-by-authoritative-metadata",
		class = "happy",
		run = function(_seed: number): unknown
			local builder = require(worldModule("WorldBuilder")) :: Builder
			local root = builder.rebuild()
			local resolved = {}
			for faceIndex = 1, 4 do
				local face = altarQuery().face(root, faceIndex)
				if face == nil then
					error(`ALTAR_FACE_METADATA_RESOLUTION_FAILED:{faceIndex}`)
				end
				expectEqual(face:IsDescendantOf(root), true, `face {faceIndex} world ownership`)
				expectEqual(face:GetAttribute("SpatialKind"), "AltarFace", `face {faceIndex} kind`)
				expectEqual(face:GetAttribute("FaceIndex"), faceIndex, `face {faceIndex} index`)
				table.insert(resolved, face:GetAttribute("StableId"))
			end
			return { resolved = resolved, count = #resolved }
		end,
	},
	{
		name = "task-owned-character-traverses-all-spatial-targets",
		class = "happy",
		run = function(_seed: number): unknown
			local result = traversalHarness().run(worldRoot())
			expectEqual(result.count, 34, "named traversal targets")
			return { count = result.count, names = result.names }
		end,
	},
	{
		name = "legal-trap-exclusions-use-world-horizontal-plane",
		class = "failure",
		run = function(_seed: number): unknown
			local root = worldRoot()
			return geometryProbe().run(root, validator())
		end,
	},
	{
		name = "blocked-mandatory-route-names-exact-altar-face",
		class = "failure",
		run = function(_seed: number): unknown
			return adversarialHarness().blockedMandatoryRoute(worldRoot(), validator())
		end,
	},
	{
		name = "malformed-world-contract-is-rejected",
		class = "failure",
		run = function(_seed: number): unknown
			return adversarialHarness().malformedContract(validator())
		end,
	},
	{
		name = "duplicate-socket-id-is-rejected",
		class = "failure",
		run = function(_seed: number): unknown
			return adversarialHarness().duplicateSocketId(worldRoot(), validator())
		end,
	},
	{
		name = "trap-pad-on-forbidden-metadata-is-rejected",
		class = "failure",
		run = function(_seed: number): unknown
			return adversarialHarness().forbiddenTrapMetadata(worldRoot(), validator())
		end,
	},
	{
		name = "stale-world-version-and-fingerprint-are-rejected",
		class = "failure",
		run = function(_seed: number): unknown
			return adversarialHarness().staleWorldVersion(worldRoot(), validator())
		end,
	},
	{
		name = "unowned-canonical-root-is-preserved-and-rebuild-is-rejected",
		class = "failure",
		run = function(_seed: number): unknown
			local builder = require(worldModule("WorldBuilder")) :: Builder
			return adversarialHarness().unownedRootConflict(worldRoot(), builder, validator())
		end,
	},
}

return table.freeze({ name = "world", tests = table.freeze(tests) })
