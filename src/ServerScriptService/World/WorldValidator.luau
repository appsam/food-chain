--!strict

local ArenaValidator = require(script.Parent.ArenaValidator)
local Config = require(script.Parent.WorldConfig)
local WorldFingerprint = require(script.Parent.WorldFingerprint)
local WorldMetadataValidator = require(script.Parent.WorldMetadataValidator)
local WorldRouteValidator = require(script.Parent.WorldRouteValidator)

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
export type ValidationReport = {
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

local WorldValidator = {}

local LOCKED_NUMBERS = table.freeze({
	collectionSize = 520,
	sectorCount = 4,
	socketsPerSector = 18,
	altarFaceCount = 4,
	arenaDiameter = 240,
	startingSafeRadius = 120,
	spawnDirectionCount = 12,
	spawnRadius = 90,
	corridorMinimumRadius = 40,
	corridorMaximumRadius = 90,
	lateSafeRadius = 66,
	projectionMargin = 8,
	projectionRadius = 58,
})

local LOCK_ERRORS = table.freeze({
	collectionSize = "COLLECTION_SIZE_LOCK_VIOLATION",
	sectorCount = "SECTOR_COUNT_LOCK_VIOLATION",
	socketsPerSector = "SOCKETS_PER_SECTOR_LOCK_VIOLATION",
	altarFaceCount = "ALTAR_FACE_COUNT_LOCK_VIOLATION",
	arenaDiameter = "ARENA_DIAMETER_LOCK_VIOLATION",
	startingSafeRadius = "STARTING_SAFE_RADIUS_LOCK_VIOLATION",
	spawnDirectionCount = "SPAWN_DIRECTION_COUNT_LOCK_VIOLATION",
	spawnRadius = "SPAWN_RADIUS_LOCK_VIOLATION",
	corridorMinimumRadius = "CORRIDOR_MINIMUM_RADIUS_LOCK_VIOLATION",
	corridorMaximumRadius = "CORRIDOR_MAXIMUM_RADIUS_LOCK_VIOLATION",
	lateSafeRadius = "LATE_SAFE_RADIUS_LOCK_VIOLATION",
	projectionMargin = "PROJECTION_MARGIN_LOCK_VIOLATION",
	projectionRadius = "PROJECTION_RADIUS_LOCK_VIOLATION",
})

local function append(target: { string }, source: { string })
	for _, message in ipairs(source) do
		table.insert(target, message)
	end
end

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function asDictionary(value: unknown): { [string]: unknown }?
	if type(value) ~= "table" then
		return nil
	end
	return value :: { [string]: unknown }
end

function WorldValidator.validateContract(value: unknown): { ok: boolean, errors: { string } }
	local errors: { string } = {}
	local contract = asDictionary(value)
	if contract == nil then
		return { ok = false, errors = { "WORLD_CONFIG_NOT_TABLE" } }
	end
	if contract.worldVersion ~= Config.Version then
		table.insert(errors, "WORLD_VERSION_INVALID")
	end
	for name, expected in pairs(LOCKED_NUMBERS) do
		local actual = contract[name]
		if type(actual) ~= "number" then
			table.insert(errors, `WORLD_CONFIG_FIELD_TYPE:{name}`)
		elseif not finite(actual) then
			table.insert(
				errors,
				if name == "spawnRadius"
					then "SPAWN_RADIUS_NOT_FINITE"
					else `WORLD_CONFIG_FIELD_NOT_FINITE:{name}`
			)
		elseif actual ~= expected then
			table.insert(errors, LOCK_ERRORS[name])
		end
	end
	table.sort(errors)
	return { ok = #errors == 0, errors = errors }
end

function WorldValidator.validate(root: Instance): ValidationReport
	local errors: { string } = {}
	append(errors, WorldValidator.validateContract(Config.Contract).errors)
	local metadataReport = WorldMetadataValidator.validate(root)
	append(errors, metadataReport.errors)

	local routeReport = WorldRouteValidator.validate(root)
	append(errors, routeReport.errors)
	local arenaReport = ArenaValidator.validate(root)
	append(errors, arenaReport.errors)
	local fingerprint = WorldFingerprint.compute(root)
	if root:GetAttribute("TopologyFingerprint") ~= fingerprint then
		table.insert(errors, "WORLD_FINGERPRINT_ATTRIBUTE_STALE")
	end
	table.sort(errors)
	return {
		ok = #errors == 0,
		worldVersion = tostring(root:GetAttribute("WorldVersion")),
		fingerprint = fingerprint,
		counts = metadataReport.counts,
		socketsPerSector = metadataReport.socketsPerSector,
		corridorSamples = arenaReport.corridorSamples,
		projectedLegal = arenaReport.projectedLegal,
		mandatoryRoutePairs = routeReport.mandatoryRoutePairs,
		legalTrapLayouts = routeReport.legalTrapLayouts,
		tagsPresent = metadataReport.tagsPresent,
		attributesPresent = metadataReport.attributesPresent,
		blockedFaceId = routeReport.blockedFaceId,
		blockedRouteId = routeReport.blockedRouteId,
		errors = errors,
	}
end

return table.freeze(WorldValidator)
