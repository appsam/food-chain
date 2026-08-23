--!strict

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Economy = require(ReplicatedStorage.Shared.Config.Economy)

local CURRENT_SCHEMA = 1
local LEASE_SECONDS = Economy.ProfileLease.ExpiryTicks / 60
local RENEW_SECONDS = Economy.ProfileLease.OwnerHeartbeatTicks / 60
local AUTOSAVE_SECONDS = 120
local MAX_RECEIPTS = 20000
local COMMERCE_HEADROOM_LIMIT = math.floor(MAX_RECEIPTS * 0.75)
local RETRY_DELAYS = { 1, 2, 4 }

export type SessionLease = {
	ownerToken: string,
	acquiredAt: number,
	expiresAt: number,
}
export type ReceiptRecord = {
	productId: string,
	grantHash: string,
	completedAt: number,
}
export type ReceiptAudit = {
	purchaseId: string,
	productId: string,
	grantHash: string,
	completedAt: number,
}
export type GadgetOperation = {
	opId: string,
	roundId: number,
	economySeq: number,
	gadgetId: string,
	stockBefore: number,
	cooldownBefore: number,
	cooldownAfter: number,
	status: "PENDING" | "FINALIZED" | "ABORT_REFUNDED",
}
export type Profile = {
	schemaVersion: number,
	coins: number,
	wins: number,
	matches: number,
	placements: number,
	namedStock: { [string]: number },
	phase1GadgetCooldownExpiresAtByType: { [string]: number },
	cosmetics: { [string]: boolean },
	equippedCosmetics: { [string]: string },
	settings: { [string]: string | number | boolean },
	processedReceiptIds: { [string]: ReceiptRecord },
	recentReceiptAudit: { ReceiptAudit },
	createdAt: number,
	updatedAt: number,
	lastCommittedEconomySeq: number,
	pendingGadgetOps: { [string]: GadgetOperation },
	roundSettlements: { [string]: string },
	sessionLease: SessionLease?,
}
export type BackendResult = {
	ok: boolean,
	reason: string?,
	value: unknown?,
	revision: number?,
}
export type Backend = {
	read: (self: Backend, key: string) -> unknown?,
	updateAsync: (
		self: Backend,
		key: string,
		transform: (current: unknown?, revision: number) -> unknown?,
		operation: string?
	) -> BackendResult,
	clock: (self: Backend) -> Clock,
	exportSnapshot: (self: Backend) -> unknown,
}
export type Clock = {
	now: (self: Clock) -> number,
	advance: (self: Clock, seconds: number) -> number,
}
export type ReceiptInput = {
	purchaseId: string,
	productId: string,
	grantHash: string,
	configVersion: string?,
}
export type CommerceSafety = {
	schemaVersion: number,
	reviewedConfigVersion: string,
	disabledProductIds: { [string]: boolean },
	conflictDigests: { [string]: boolean },
	latestConflictDigest: string?,
}
export type GadgetMutation =
	{ kind: "reserve", operation: GadgetOperation }
	| { kind: "abortOperation", opId: string }
	| { kind: "finalizeRound", roundId: number }
	| { kind: "reconcileAbort", roundId: number }
export type EconomyRequest = {
	economySeq: number,
	coinDelta: number,
	winDelta: number?,
	matchDelta: number?,
	placementDelta: number?,
	stockDeltas: { [string]: number }?,
	gadgetMutation: GadgetMutation?,
	receipt: ReceiptInput?,
}
export type SavePatch = {
	coins: number?,
	wins: number?,
	matches: number?,
	placements: number?,
	namedStock: { [string]: number }?,
	phase1GadgetCooldownExpiresAtByType: { [string]: number }?,
	cosmetics: { [string]: boolean }?,
	equippedCosmetics: { [string]: string }?,
	settings: { [string]: string | number | boolean }?,
}
export type Result = {
	ok: boolean,
	reason: string?,
	profile: Profile?,
	revision: number?,
	retried: number?,
	replay: boolean?,
	migrated: boolean?,
	safety: CommerceSafety?,
	conflictDigest: string?,
}
export type DataServiceOptions = {
	backend: Backend,
	environment: string?,
	ownerToken: string?,
}
export type DataService = {
	keyspace: (self: DataService) -> string,
	recordKey: (self: DataService, userId: number) -> string,
	ownerToken: (self: DataService) -> string,
	load: (self: DataService, userId: number) -> Result,
	readProfile: (self: DataService, userId: number) -> Profile?,
	save: (self: DataService, userId: number, patch: SavePatch?) -> Result,
	commitEconomy: (self: DataService, userId: number, request: EconomyRequest) -> Result,
	renew: (self: DataService, userId: number) -> Result,
	release: (self: DataService, userId: number) -> Result,
	flushClose: (self: DataService) -> { Result },
	tick: (self: DataService) -> { Result },
	commerceHeadroom: (self: DataService, userId: number, incomingReceipts: number?) -> Result,
	loadCommerceSafety: (self: DataService, configVersion: string) -> Result,
	canPromptProduct: (
		self: DataService,
		userId: number,
		productId: string,
		configVersion: string,
		cooldownActive: boolean
	) -> Result,
	exportSnapshot: (self: DataService) -> unknown,
}
export type LifecycleConnection = { Disconnect: (self: LifecycleConnection) -> () }
export type PlayerRemovingSignal = {
	Connect: (
		self: PlayerRemovingSignal,
		callback: (player: { UserId: number }) -> ()
	) -> LifecycleConnection,
}

type ServiceInternal = {
	_backend: Backend,
	_clock: Clock,
	_environment: string,
	_keyspace: string,
	_ownerToken: string,
	_profiles: { [number]: Profile },
	_loaded: { [number]: boolean },
	_nextRenewAt: { [number]: number },
	_nextAutosaveAt: { [number]: number },
	_maxReceipts: number,
	_localDisabledProductIds: { [string]: boolean },
	_closed: boolean,
}

local ServiceModel = {}
ServiceModel.__index = ServiceModel

local function serviceInternal(self: DataService): ServiceInternal
	return (self :: unknown) :: ServiceInternal
end

local function deepClone(value: unknown): unknown
	if type(value) ~= "table" then
		return value
	end
	local copy: { [unknown]: unknown } = {}
	for key, child in pairs(value :: { [unknown]: unknown }) do
		copy[deepClone(key)] = deepClone(child)
	end
	return copy
end

local function commerceSafetyKey(environment: string): string
	return `commerce-safety:{environment}`
end

local function conflictDigest(
	purchaseId: string,
	recordedProductId: string,
	incomingProductId: string,
	recordedGrantHash: string,
	incomingGrantHash: string
): string
	local input = table.concat({
		purchaseId,
		recordedProductId,
		incomingProductId,
		recordedGrantHash,
		incomingGrantHash,
	}, "|")
	local digest = 5381
	for index = 1, #input do
		digest = (digest * 33 + string.byte(input, index)) % 2147483647
	end
	return string.format("fc-receipt-%08x", digest)
end

local function normalizeCommerceSafety(value: unknown): CommerceSafety?
	if type(value) ~= "table" then
		return nil
	end
	local source = value :: { [string]: unknown }
	if
		source.schemaVersion ~= 1
		or type(source.reviewedConfigVersion) ~= "string"
		or type(source.disabledProductIds) ~= "table"
		or type(source.conflictDigests) ~= "table"
	then
		return nil
	end
	local disabled: { [string]: boolean } = {}
	for productId, isDisabled in pairs(source.disabledProductIds :: { [unknown]: unknown }) do
		if type(productId) ~= "string" or isDisabled ~= true then
			return nil
		end
		disabled[productId :: string] = true
	end
	local digests: { [string]: boolean } = {}
	for digest, present in pairs(source.conflictDigests :: { [unknown]: unknown }) do
		if type(digest) ~= "string" or present ~= true then
			return nil
		end
		digests[digest :: string] = true
	end
	if source.latestConflictDigest ~= nil and type(source.latestConflictDigest) ~= "string" then
		return nil
	end
	return {
		schemaVersion = 1,
		reviewedConfigVersion = source.reviewedConfigVersion :: string,
		disabledProductIds = disabled,
		conflictDigests = digests,
		latestConflictDigest = source.latestConflictDigest :: string?,
	}
end

local function isFinite(value: unknown): boolean
	return type(value) == "number"
		and (value :: number) == (value :: number)
		and value ~= math.huge
		and value ~= -math.huge
end

local function isInteger(value: unknown): boolean
	return isFinite(value) and (value :: number) % 1 == 0
end

local function numberOr(value: unknown, fallback: number): number
	return if isFinite(value) then value :: number else fallback
end

local function cloneNumberMap(value: unknown): ({ [string]: number }?, string?)
	if value == nil then
		return {}, nil
	end
	if type(value) ~= "table" then
		return nil, "MAP_NOT_TABLE"
	end
	local output: { [string]: number } = {}
	for key, child in pairs(value :: { [unknown]: unknown }) do
		if type(key) ~= "string" or not isFinite(child) then
			return nil, "MAP_VALUE_INVALID"
		end
		output[key :: string] = child :: number
	end
	return output, nil
end

local function cloneBooleanMap(value: unknown): ({ [string]: boolean }?, string?)
	if value == nil then
		return {}, nil
	end
	if type(value) ~= "table" then
		return nil, "MAP_NOT_TABLE"
	end
	local output: { [string]: boolean } = {}
	for key, child in pairs(value :: { [unknown]: unknown }) do
		if type(key) ~= "string" or type(child) ~= "boolean" then
			return nil, "MAP_VALUE_INVALID"
		end
		output[key :: string] = child :: boolean
	end
	return output, nil
end

local function cloneStringMap(value: unknown): ({ [string]: string }?, string?)
	if value == nil then
		return {}, nil
	end
	if type(value) ~= "table" then
		return nil, "MAP_NOT_TABLE"
	end
	local output: { [string]: string } = {}
	for key, child in pairs(value :: { [unknown]: unknown }) do
		if type(key) ~= "string" or type(child) ~= "string" then
			return nil, "MAP_VALUE_INVALID"
		end
		output[key :: string] = child :: string
	end
	return output, nil
end

local function cloneSettings(value: unknown): ({ [string]: string | number | boolean }?, string?)
	if value == nil then
		return { colorBlindMode = "off", reducedMotion = false, locale = "en-US" }, nil
	end
	if type(value) ~= "table" then
		return nil, "SETTINGS_NOT_TABLE"
	end
	local output: { [string]: string | number | boolean } = {}
	for key, child in pairs(value :: { [unknown]: unknown }) do
		if type(key) ~= "string" then
			return nil, "SETTINGS_KEY_INVALID"
		end
		if type(child) ~= "string" and type(child) ~= "number" and type(child) ~= "boolean" then
			return nil, "SETTINGS_VALUE_INVALID"
		end
		output[key :: string] = child :: string | number | boolean
	end
	return output, nil
end

local function cloneReceipts(value: unknown): ({ [string]: ReceiptRecord }?, string?)
	if value == nil then
		return {}, nil
	end
	if type(value) ~= "table" then
		return nil, "RECEIPTS_NOT_TABLE"
	end
	local output: { [string]: ReceiptRecord } = {}
	for key, child in pairs(value :: { [unknown]: unknown }) do
		if type(key) ~= "string" or type(child) ~= "table" then
			return nil, "RECEIPT_RECORD_INVALID"
		end
		local record = child :: { [string]: unknown }
		if
			type(record.productId) ~= "string"
			or type(record.grantHash) ~= "string"
			or not isFinite(record.completedAt)
		then
			return nil, "RECEIPT_RECORD_INVALID"
		end
		output[key :: string] = {
			productId = record.productId :: string,
			grantHash = record.grantHash :: string,
			completedAt = record.completedAt :: number,
		}
	end
	return output, nil
end

local function cloneOperations(value: unknown): ({ [string]: GadgetOperation }?, string?)
	if value == nil then
		return {}, nil
	end
	if type(value) ~= "table" then
		return nil, "OPERATIONS_NOT_TABLE"
	end
	local output: { [string]: GadgetOperation } = {}
	for key, child in pairs(value :: { [unknown]: unknown }) do
		if type(key) ~= "string" or type(child) ~= "table" then
			return nil, "OPERATION_INVALID"
		end
		local operation = child :: { [string]: unknown }
		if
			type(operation.opId) ~= "string"
			or not isInteger(operation.roundId)
			or not isInteger(operation.economySeq)
			or type(operation.gadgetId) ~= "string"
			or not isFinite(operation.stockBefore)
			or not isFinite(operation.cooldownBefore)
			or not isFinite(operation.cooldownAfter)
			or type(operation.status) ~= "string"
		then
			return nil, "OPERATION_INVALID"
		end
		local status = operation.status :: string
		if status ~= "PENDING" and status ~= "FINALIZED" and status ~= "ABORT_REFUNDED" then
			return nil, "OPERATION_STATUS_INVALID"
		end
		output[key :: string] = {
			opId = operation.opId :: string,
			roundId = operation.roundId :: number,
			economySeq = operation.economySeq :: number,
			gadgetId = operation.gadgetId :: string,
			stockBefore = operation.stockBefore :: number,
			cooldownBefore = operation.cooldownBefore :: number,
			cooldownAfter = operation.cooldownAfter :: number,
			status = status :: "PENDING" | "FINALIZED" | "ABORT_REFUNDED",
		}
	end
	return output, nil
end

local function cloneSettlements(value: unknown): ({ [string]: string }?, string?)
	if value == nil then
		return {}, nil
	end
	if type(value) ~= "table" then
		return nil, "SETTLEMENTS_NOT_TABLE"
	end
	local output: { [string]: string } = {}
	for key, child in pairs(value :: { [unknown]: unknown }) do
		if type(key) ~= "string" or type(child) ~= "string" then
			return nil, "SETTLEMENT_INVALID"
		end
		output[key :: string] = child :: string
	end
	return output, nil
end

local function cloneLease(value: unknown): (SessionLease?, string?)
	if value == nil then
		return nil, nil
	end
	if type(value) ~= "table" then
		return nil, "LEASE_INVALID"
	end
	local lease = value :: { [string]: unknown }
	if
		type(lease.ownerToken) ~= "string"
		or not isFinite(lease.acquiredAt)
		or not isFinite(lease.expiresAt)
	then
		return nil, "LEASE_INVALID"
	end
	return {
		ownerToken = lease.ownerToken :: string,
		acquiredAt = lease.acquiredAt :: number,
		expiresAt = lease.expiresAt :: number,
	},
		nil
end

local function deriveAudit(receipts: { [string]: ReceiptRecord }): { ReceiptAudit }
	local rows: { ReceiptAudit } = {}
	for purchaseId, record in pairs(receipts) do
		table.insert(rows, {
			purchaseId = purchaseId,
			productId = record.productId,
			grantHash = record.grantHash,
			completedAt = record.completedAt,
		})
	end
	table.sort(rows, function(left, right)
		if left.completedAt == right.completedAt then
			return left.purchaseId < right.purchaseId
		end
		return left.completedAt < right.completedAt
	end)
	while #rows > 200 do
		table.remove(rows, 1)
	end
	return rows
end

local function defaultProfile(now: number): Profile
	return {
		schemaVersion = CURRENT_SCHEMA,
		coins = 0,
		wins = 0,
		matches = 0,
		placements = 0,
		namedStock = {
			SealCharm = 0,
			ThiefGlove = 0,
			DecoyOffering = 0,
			PushPlate = 0,
		},
		phase1GadgetCooldownExpiresAtByType = {},
		cosmetics = {},
		equippedCosmetics = {},
		settings = { colorBlindMode = "off", reducedMotion = false, locale = "en-US" },
		processedReceiptIds = {},
		recentReceiptAudit = {},
		createdAt = now,
		updatedAt = now,
		lastCommittedEconomySeq = 0,
		pendingGadgetOps = {},
		roundSettlements = {},
		sessionLease = nil,
	}
end

local function normalizeProfile(value: unknown, now: number): (Profile?, string?, boolean)
	if value == nil then
		return defaultProfile(now), nil, true
	end
	if type(value) ~= "table" then
		return nil, "SCHEMA_CORRUPT", false
	end
	local source = value :: { [string]: unknown }
	local schemaVersion = if source.schemaVersion == nil then 0 else source.schemaVersion
	if not isInteger(schemaVersion) or (schemaVersion :: number) > CURRENT_SCHEMA then
		return nil, "SCHEMA_VERSION_UNSUPPORTED", false
	end
	local profile = defaultProfile(now)
	if source.coins ~= nil and not isFinite(source.coins) then
		return nil, "SCHEMA_CORRUPT", false
	end
	if source.wins ~= nil and not isInteger(source.wins) then
		return nil, "SCHEMA_CORRUPT", false
	end
	if source.matches ~= nil and not isInteger(source.matches) then
		return nil, "SCHEMA_CORRUPT", false
	end
	if source.placements ~= nil and not isInteger(source.placements) then
		return nil, "SCHEMA_CORRUPT", false
	end
	profile.coins = numberOr(source.coins, profile.coins)
	profile.wins = numberOr(source.wins, profile.wins)
	profile.matches = numberOr(source.matches, profile.matches)
	profile.placements = numberOr(source.placements, profile.placements)
	local namedStock, stockReason = cloneNumberMap(source.namedStock)
	local cooldowns, cooldownReason =
		cloneNumberMap(source.phase1GadgetCooldownExpiresAtByType or source.gadgetCooldowns)
	local cosmetics, cosmeticsReason = cloneBooleanMap(source.cosmetics)
	local equipped, equippedReason = cloneStringMap(source.equippedCosmetics)
	local settings, settingsReason = cloneSettings(source.settings)
	local receipts, receiptsReason = cloneReceipts(source.processedReceiptIds)
	local operations, operationsReason = cloneOperations(source.pendingGadgetOps)
	local settlements, settlementsReason = cloneSettlements(source.roundSettlements)
	if
		namedStock == nil
		or cooldowns == nil
		or cosmetics == nil
		or equipped == nil
		or settings == nil
		or receipts == nil
		or operations == nil
		or settlements == nil
	then
		return nil,
			stockReason
				or cooldownReason
				or cosmeticsReason
				or equippedReason
				or settingsReason
				or receiptsReason
				or operationsReason
				or settlementsReason
				or "SCHEMA_CORRUPT",
			false
	end
	local lease, leaseReason = cloneLease(source.sessionLease)
	if leaseReason ~= nil then
		return nil, leaseReason, false
	end
	profile.namedStock = namedStock
	profile.phase1GadgetCooldownExpiresAtByType = cooldowns
	profile.cosmetics = cosmetics
	profile.equippedCosmetics = equipped
	profile.settings = settings
	profile.processedReceiptIds = receipts
	profile.recentReceiptAudit = deriveAudit(receipts)
	profile.createdAt = numberOr(source.createdAt, now)
	profile.updatedAt = numberOr(source.updatedAt, now)
	profile.lastCommittedEconomySeq = numberOr(source.lastCommittedEconomySeq, 0)
	profile.pendingGadgetOps = operations
	profile.roundSettlements = settlements
	profile.sessionLease = lease
	return profile, nil, (schemaVersion :: number) < CURRENT_SCHEMA
end

local function isRetryable(reason: string?): boolean
	return reason == "BACKEND_CONFLICT"
		or reason == "BACKEND_THROTTLED"
		or reason == "BACKEND_TIMEOUT"
		or reason == "CONFLICT"
end

local function cloneProfile(profile: Profile): Profile
	return deepClone(profile) :: Profile
end

local function mergePatch(profile: Profile, patch: SavePatch)
	if patch.coins ~= nil then
		profile.coins = patch.coins :: number
	end
	if patch.wins ~= nil then
		profile.wins = patch.wins :: number
	end
	if patch.matches ~= nil then
		profile.matches = patch.matches :: number
	end
	if patch.placements ~= nil then
		profile.placements = patch.placements :: number
	end
	if patch.namedStock ~= nil then
		profile.namedStock = table.clone(patch.namedStock :: { [string]: number })
	end
	if patch.phase1GadgetCooldownExpiresAtByType ~= nil then
		profile.phase1GadgetCooldownExpiresAtByType =
			table.clone(patch.phase1GadgetCooldownExpiresAtByType :: { [string]: number })
	end
	if patch.cosmetics ~= nil then
		profile.cosmetics = table.clone(patch.cosmetics :: { [string]: boolean })
	end
	if patch.equippedCosmetics ~= nil then
		profile.equippedCosmetics = table.clone(patch.equippedCosmetics :: { [string]: string })
	end
	if patch.settings ~= nil then
		profile.settings = table.clone(patch.settings :: { [string]: string | number | boolean })
	end
end

local function reconcilePending(profile: Profile)
	for _, operation in pairs(profile.pendingGadgetOps) do
		if operation.status == "PENDING" then
			profile.namedStock[operation.gadgetId] = (profile.namedStock[operation.gadgetId] or 0)
				+ 1
			profile.phase1GadgetCooldownExpiresAtByType[operation.gadgetId] =
				operation.cooldownBefore
			operation.status = "ABORT_REFUNDED"
			profile.roundSettlements[tostring(operation.roundId)] = "ABORT_REFUNDED"
		end
	end
end

local function applyGadgetMutation(profile: Profile, mutation: GadgetMutation): (boolean, string?)
	if mutation.kind == "reserve" then
		local operation = mutation.operation
		if profile.pendingGadgetOps[operation.opId] ~= nil then
			return false, "GADGET_OP_DUPLICATE"
		end
		if profile.roundSettlements[tostring(operation.roundId)] == "FINALIZED" then
			return false, "GADGET_ROUND_FINALIZED"
		end
		profile.phase1GadgetCooldownExpiresAtByType[operation.gadgetId] = operation.cooldownAfter
		profile.pendingGadgetOps[operation.opId] = table.clone(operation)
	elseif mutation.kind == "abortOperation" then
		local operation = profile.pendingGadgetOps[mutation.opId]
		if operation == nil or operation.status ~= "PENDING" then
			return false, "GADGET_OP_NOT_PENDING"
		end
		profile.namedStock[operation.gadgetId] = (profile.namedStock[operation.gadgetId] or 0) + 1
		profile.phase1GadgetCooldownExpiresAtByType[operation.gadgetId] = operation.cooldownBefore
		operation.status = "ABORT_REFUNDED"
	elseif mutation.kind == "finalizeRound" then
		for _, operation in pairs(profile.pendingGadgetOps) do
			if operation.roundId == mutation.roundId and operation.status == "PENDING" then
				operation.status = "FINALIZED"
			end
		end
		profile.roundSettlements[tostring(mutation.roundId)] = "FINALIZED"
	elseif mutation.kind == "reconcileAbort" then
		if profile.roundSettlements[tostring(mutation.roundId)] ~= "FINALIZED" then
			for _, operation in pairs(profile.pendingGadgetOps) do
				if operation.roundId == mutation.roundId and operation.status == "PENDING" then
					profile.namedStock[operation.gadgetId] = (
						profile.namedStock[operation.gadgetId] or 0
					) + 1
					profile.phase1GadgetCooldownExpiresAtByType[operation.gadgetId] =
						operation.cooldownBefore
					operation.status = "ABORT_REFUNDED"
				end
			end
			profile.roundSettlements[tostring(mutation.roundId)] = "ABORT_REFUNDED"
		end
	end
	return true, nil
end

local function retryUpdate(
	self: DataService,
	key: string,
	transform: (unknown?, number) -> unknown?,
	operation: string
): (BackendResult, number)
	local internal = serviceInternal(self)
	local retries = 0
	for attempt = 0, #RETRY_DELAYS do
		local result = internal._backend:updateAsync(key, transform, operation)
		if result.ok then
			return result, retries
		end
		if not isRetryable(result.reason) or attempt == #RETRY_DELAYS then
			return result, retries
		end
		retries += 1
		internal._clock:advance(RETRY_DELAYS[attempt + 1])
	end
	error("PERSISTENCE_RETRY_LOOP_INVALID")
end

local function loadCurrent(self: DataService, userId: number): Profile?
	return serviceInternal(self)._profiles[userId]
end

local function persistReceiptConflict(
	self: DataService,
	purchaseId: string,
	recorded: ReceiptRecord,
	incoming: ReceiptInput
): (boolean, string)
	local internal = serviceInternal(self)
	internal._localDisabledProductIds[recorded.productId] = true
	internal._localDisabledProductIds[incoming.productId] = true
	local digest = conflictDigest(
		purchaseId,
		recorded.productId,
		incoming.productId,
		recorded.grantHash,
		incoming.grantHash
	)
	local configVersion = incoming.configVersion or "fixture-v1"
	local transformInvalid = false
	local result = internal._backend:updateAsync(
		commerceSafetyKey(internal._environment),
		function(raw: unknown?, _revision: number): unknown?
			local safety: CommerceSafety
			if raw == nil then
				safety = {
					schemaVersion = 1,
					reviewedConfigVersion = configVersion,
					disabledProductIds = {},
					conflictDigests = {},
					latestConflictDigest = nil,
				}
			else
				local normalized = normalizeCommerceSafety(raw)
				if normalized == nil then
					transformInvalid = true
					return nil
				end
				safety = normalized
			end
			safety.disabledProductIds[recorded.productId] = true
			safety.disabledProductIds[incoming.productId] = true
			safety.conflictDigests[digest] = true
			safety.latestConflictDigest = digest
			return safety
		end,
		"commerce-safety-conflict"
	)
	return result.ok and not transformInvalid, digest
end

function ServiceModel.keyspace(self: DataService): string
	return serviceInternal(self)._keyspace
end

function ServiceModel.recordKey(self: DataService, userId: number): string
	return `{serviceInternal(self)._keyspace}:player:{userId}`
end

function ServiceModel.ownerToken(self: DataService): string
	return serviceInternal(self)._ownerToken
end

function ServiceModel.readProfile(self: DataService, userId: number): Profile?
	local profile = loadCurrent(self, userId)
	return if profile == nil then nil else cloneProfile(profile)
end

function ServiceModel.load(self: DataService, userId: number): Result
	if not isInteger(userId) or userId <= 0 then
		return { ok = false, reason = "USER_ID_INVALID" }
	end
	local internal = serviceInternal(self)
	if internal._closed then
		return { ok = false, reason = "SERVICE_CLOSED" }
	end
	local takeover = false
	local migrated = false
	local transformReason: string? = nil
	local result, retries = retryUpdate(
		self,
		self:recordKey(userId),
		function(current: unknown?, _revision: number): unknown?
			local profile, reason, didMigrate = normalizeProfile(current, internal._clock:now())
			if profile == nil then
				transformReason = reason or "SCHEMA_CORRUPT"
				return nil
			end
			migrated = didMigrate
			local lease = profile.sessionLease
			if
				lease ~= nil
				and lease.ownerToken ~= internal._ownerToken
				and lease.expiresAt > internal._clock:now()
			then
				transformReason = "SESSION_LEASE_HELD"
				return nil
			end
			if
				lease ~= nil
				and lease.ownerToken ~= internal._ownerToken
				and lease.expiresAt <= internal._clock:now()
			then
				takeover = true
				reconcilePending(profile)
			end
			profile.sessionLease = {
				ownerToken = internal._ownerToken,
				acquiredAt = if takeover
					then internal._clock:now()
					else (lease and lease.acquiredAt or internal._clock:now()),
				expiresAt = internal._clock:now() + LEASE_SECONDS,
			}
			profile.updatedAt = internal._clock:now()
			return profile
		end,
		"load"
	)
	if not result.ok then
		return {
			ok = false,
			reason = transformReason or `LOAD_FAILED:{tostring(result.reason)}`,
			retried = retries,
		}
	end
	if type(result.value) ~= "table" then
		return { ok = false, reason = "LOAD_FAILED:PROFILE_MISSING", retried = retries }
	end
	local profile = result.value :: Profile
	internal._profiles[userId] = cloneProfile(profile)
	internal._loaded[userId] = true
	internal._nextRenewAt[userId] = internal._clock:now() + RENEW_SECONDS
	internal._nextAutosaveAt[userId] = internal._clock:now() + AUTOSAVE_SECONDS
	return {
		ok = true,
		profile = cloneProfile(profile),
		revision = result.revision,
		retried = retries,
		migrated = migrated,
	}
end

local function saveProfile(
	self: DataService,
	userId: number,
	patch: SavePatch?,
	allowClosed: boolean
): Result
	local internal = serviceInternal(self)
	if internal._closed and not allowClosed then
		return { ok = false, reason = "SERVICE_CLOSED" }
	end
	local current = loadCurrent(self, userId)
	if current == nil or not internal._loaded[userId] then
		return { ok = false, reason = "PROFILE_NOT_LOADED" }
	end
	local transformReason: string? = nil
	local result, retries = retryUpdate(
		self,
		self:recordKey(userId),
		function(raw: unknown?, _revision: number): unknown?
			local profile, reason = normalizeProfile(raw, internal._clock:now())
			if profile == nil then
				transformReason = reason
				return nil
			end
			local lease = profile.sessionLease
			if lease == nil or lease.ownerToken ~= internal._ownerToken then
				transformReason = "OWNER_TOKEN_REJECTED"
				return nil
			end
			if lease.expiresAt <= internal._clock:now() then
				transformReason = "SESSION_LEASE_EXPIRED"
				return nil
			end
			if patch ~= nil then
				mergePatch(profile, patch)
			end
			profile.updatedAt = internal._clock:now()
			return profile
		end,
		"save"
	)
	if not result.ok then
		return {
			ok = false,
			reason = transformReason or `SAVE_FAILED:{tostring(result.reason)}`,
			retried = retries,
		}
	end
	if type(result.value) ~= "table" then
		return { ok = false, reason = "SAVE_FAILED:PROFILE_MISSING", retried = retries }
	end
	local profile = result.value :: Profile
	internal._profiles[userId] = cloneProfile(profile)
	internal._nextAutosaveAt[userId] = internal._clock:now() + AUTOSAVE_SECONDS
	return {
		ok = true,
		profile = cloneProfile(profile),
		revision = result.revision,
		retried = retries,
	}
end

function ServiceModel.save(self: DataService, userId: number, patch: SavePatch?): Result
	return saveProfile(self, userId, patch, false)
end

function ServiceModel.commitEconomy(
	self: DataService,
	userId: number,
	request: EconomyRequest
): Result
	local internal = serviceInternal(self)
	if internal._closed then
		return { ok = false, reason = "SERVICE_CLOSED" }
	end
	if not internal._loaded[userId] then
		return { ok = false, reason = "PROFILE_NOT_LOADED" }
	end
	if not isInteger(request.economySeq) or not isInteger(request.coinDelta) then
		return { ok = false, reason = "MUTATION_REJECTED" }
	end
	local current = loadCurrent(self, userId)
	if current == nil then
		return { ok = false, reason = "PROFILE_NOT_LOADED" }
	end
	if request.receipt ~= nil then
		local receipt = request.receipt
		local existing = current.processedReceiptIds[receipt.purchaseId]
		if existing ~= nil then
			if
				existing.productId == receipt.productId
				and existing.grantHash == receipt.grantHash
			then
				return { ok = true, profile = cloneProfile(current), replay = true }
			end
			local persisted, digest =
				persistReceiptConflict(self, receipt.purchaseId, existing, receipt)
			return {
				ok = false,
				reason = "RECEIPT_ID_CONFLICT",
				conflictDigest = digest,
				revision = if persisted then 1 else 0,
			}
		end
		local receiptCount = 0
		for _ in pairs(current.processedReceiptIds) do
			receiptCount += 1
		end
		if receiptCount >= COMMERCE_HEADROOM_LIMIT then
			return { ok = false, reason = "COMMERCE_HEADROOM_LOW" }
		end
	end
	local transformReason: string? = nil
	local transformReplay = false
	local result, retries = retryUpdate(
		self,
		self:recordKey(userId),
		function(raw: unknown?, _revision: number): unknown?
			local profile, reason = normalizeProfile(raw, internal._clock:now())
			if profile == nil then
				transformReason = reason
				return nil
			end
			local lease = profile.sessionLease
			if lease == nil or lease.ownerToken ~= internal._ownerToken then
				transformReason = "OWNER_TOKEN_REJECTED"
				return nil
			end
			if lease.expiresAt <= internal._clock:now() then
				transformReason = "SESSION_LEASE_EXPIRED"
				return nil
			end
			if request.receipt ~= nil then
				local receipt = request.receipt
				local existing = profile.processedReceiptIds[receipt.purchaseId]
				if existing ~= nil then
					if
						existing.productId == receipt.productId
						and existing.grantHash == receipt.grantHash
					then
						transformReplay = true
						return profile
					end
					transformReason = "RECEIPT_ID_CONFLICT"
					return nil
				end
			end
			local effectiveEconomySeq = request.economySeq
			if
				request.receipt ~= nil
				and effectiveEconomySeq <= profile.lastCommittedEconomySeq
			then
				effectiveEconomySeq = profile.lastCommittedEconomySeq + 1
			end
			local isAbort = request.gadgetMutation ~= nil
				and request.gadgetMutation.kind == "abortOperation"
			if effectiveEconomySeq == profile.lastCommittedEconomySeq and not isAbort then
				transformReason = "ECONOMY_SEQ_DUPLICATE"
				return nil
			end
			if effectiveEconomySeq < profile.lastCommittedEconomySeq then
				transformReason = "ECONOMY_SEQ_NON_MONOTONIC"
				return nil
			end
			local nextProfile = cloneProfile(profile)
			nextProfile.coins += request.coinDelta
			if nextProfile.coins < 0 then
				transformReason = "MUTATION_REJECTED"
				return nil
			end
			local winDelta = request.winDelta or 0
			local matchDelta = request.matchDelta or 0
			local placementDelta = request.placementDelta or 0
			if
				not isInteger(winDelta)
				or not isInteger(matchDelta)
				or not isInteger(placementDelta)
			then
				transformReason = "MUTATION_REJECTED"
				return nil
			end
			nextProfile.wins += winDelta
			nextProfile.matches += matchDelta
			nextProfile.placements += placementDelta
			for stockId, delta in pairs(request.stockDeltas or {}) do
				if type(stockId) ~= "string" or not isInteger(delta) then
					transformReason = "MUTATION_REJECTED"
					return nil
				end
				local nextAmount = (nextProfile.namedStock[stockId] or 0) + (delta :: number)
				if nextAmount < 0 then
					transformReason = "MUTATION_REJECTED"
					return nil
				end
				nextProfile.namedStock[stockId] = nextAmount
			end
			if request.gadgetMutation ~= nil then
				local mutationOk, mutationReason =
					applyGadgetMutation(nextProfile, request.gadgetMutation)
				if not mutationOk then
					transformReason = mutationReason
					return nil
				end
			end
			if request.receipt ~= nil then
				local receipt = request.receipt
				nextProfile.processedReceiptIds[receipt.purchaseId] = {
					productId = receipt.productId,
					grantHash = receipt.grantHash,
					completedAt = internal._clock:now(),
				}
				nextProfile.recentReceiptAudit = deriveAudit(nextProfile.processedReceiptIds)
			end
			nextProfile.lastCommittedEconomySeq = effectiveEconomySeq
			nextProfile.updatedAt = internal._clock:now()
			return nextProfile
		end,
		"commit"
	)
	if not result.ok then
		if transformReason == "RECEIPT_ID_CONFLICT" and request.receipt ~= nil then
			local receipt = request.receipt
			local raw = internal._backend:read(self:recordKey(userId))
			if type(raw) == "table" then
				local receipts = (raw :: { [string]: unknown }).processedReceiptIds
				if type(receipts) == "table" then
					local existing = (receipts :: { [string]: ReceiptRecord })[receipt.purchaseId]
					if existing ~= nil then
						local persisted, digest =
							persistReceiptConflict(self, receipt.purchaseId, existing, receipt)
						return {
							ok = false,
							reason = "RECEIPT_ID_CONFLICT",
							conflictDigest = digest,
							revision = if persisted then 1 else 0,
						}
					end
				end
			end
		end
		return {
			ok = false,
			reason = transformReason or `COMMIT_FAILED:{tostring(result.reason)}`,
			retried = retries,
		}
	end
	if type(result.value) ~= "table" then
		return { ok = false, reason = "COMMIT_FAILED:PROFILE_MISSING", retried = retries }
	end
	local profile = result.value :: Profile
	internal._profiles[userId] = cloneProfile(profile)
	internal._nextAutosaveAt[userId] = internal._clock:now() + AUTOSAVE_SECONDS
	return {
		ok = true,
		profile = cloneProfile(profile),
		replay = transformReplay,
		revision = result.revision,
		retried = retries,
	}
end

function ServiceModel.renew(self: DataService, userId: number): Result
	local internal = serviceInternal(self)
	if internal._closed then
		return { ok = false, reason = "SERVICE_CLOSED" }
	end
	if not internal._loaded[userId] then
		return { ok = false, reason = "PROFILE_NOT_LOADED" }
	end
	local transformReason: string? = nil
	local result, retries = retryUpdate(
		self,
		self:recordKey(userId),
		function(raw: unknown?, _revision: number): unknown?
			local profile, reason = normalizeProfile(raw, internal._clock:now())
			if profile == nil then
				transformReason = reason
				return nil
			end
			local lease = profile.sessionLease
			if lease == nil or lease.ownerToken ~= internal._ownerToken then
				transformReason = "OWNER_TOKEN_REJECTED"
				return nil
			end
			if lease.expiresAt <= internal._clock:now() then
				transformReason = "SESSION_LEASE_EXPIRED"
				return nil
			end
			lease.expiresAt = internal._clock:now() + LEASE_SECONDS
			profile.updatedAt = internal._clock:now()
			return profile
		end,
		"renew"
	)
	if not result.ok then
		return {
			ok = false,
			reason = transformReason or `RENEW_FAILED:{tostring(result.reason)}`,
			retried = retries,
		}
	end
	local profile = result.value :: Profile
	internal._profiles[userId] = cloneProfile(profile)
	internal._nextRenewAt[userId] = internal._clock:now() + RENEW_SECONDS
	return {
		ok = true,
		profile = cloneProfile(profile),
		revision = result.revision,
		retried = retries,
	}
end

function ServiceModel.release(self: DataService, userId: number): Result
	local internal = serviceInternal(self)
	local saved = saveProfile(self, userId, nil, true)
	if not saved.ok then
		return saved
	end
	local transformReason: string? = nil
	local result, retries = retryUpdate(
		self,
		self:recordKey(userId),
		function(raw: unknown?, _revision: number): unknown?
			local profile, reason = normalizeProfile(raw, internal._clock:now())
			if profile == nil then
				transformReason = reason
				return nil
			end
			if
				profile.sessionLease == nil
				or profile.sessionLease.ownerToken ~= internal._ownerToken
			then
				transformReason = "OWNER_TOKEN_REJECTED"
				return nil
			end
			profile.sessionLease = nil
			profile.updatedAt = internal._clock:now()
			return profile
		end,
		"release"
	)
	if not result.ok then
		return {
			ok = false,
			reason = transformReason or `RELEASE_FAILED:{tostring(result.reason)}`,
			retried = retries,
		}
	end
	local profile = result.value :: Profile
	internal._profiles[userId] = cloneProfile(profile)
	internal._loaded[userId] = false
	return {
		ok = true,
		profile = cloneProfile(profile),
		revision = result.revision,
		retried = retries,
	}
end

function ServiceModel.flushClose(self: DataService): { Result }
	local internal = serviceInternal(self)
	local results: { Result } = {}
	if internal._closed then
		return results
	end
	internal._closed = true
	for userId, loaded in pairs(internal._loaded) do
		if loaded then
			table.insert(results, self:release(userId))
		end
	end
	return results
end

function ServiceModel.tick(self: DataService): { Result }
	local internal = serviceInternal(self)
	local results: { Result } = {}
	if internal._closed then
		return results
	end
	local now = internal._clock:now()
	for userId, loaded in pairs(internal._loaded) do
		if loaded then
			if now >= (internal._nextRenewAt[userId] or 0) then
				table.insert(results, self:renew(userId))
			end
			if now >= (internal._nextAutosaveAt[userId] or 0) then
				table.insert(results, self:save(userId, nil))
			end
		end
	end
	return results
end

function ServiceModel.commerceHeadroom(
	self: DataService,
	userId: number,
	incomingReceipts: number?
): Result
	local internal = serviceInternal(self)
	local profile = loadCurrent(self, userId)
	if profile == nil then
		return { ok = false, reason = "PROFILE_NOT_LOADED" }
	end
	local incoming = incomingReceipts or 0
	if not isInteger(incoming) or incoming < 0 then
		return { ok = false, reason = "HEADROOM_INPUT_INVALID" }
	end
	local count = 0
	for _ in pairs(profile.processedReceiptIds) do
		count += 1
	end
	local available = internal._maxReceipts - count
	if count + incoming >= COMMERCE_HEADROOM_LIMIT then
		return { ok = false, reason = "COMMERCE_HEADROOM_LOW", profile = cloneProfile(profile) }
	end
	return { ok = true, profile = cloneProfile(profile), revision = available }
end

function ServiceModel.loadCommerceSafety(self: DataService, configVersion: string): Result
	if configVersion == "" then
		return { ok = false, reason = "CONFIG_VERSION_INVALID" }
	end
	local internal = serviceInternal(self)
	if internal._closed then
		return { ok = false, reason = "SERVICE_CLOSED" }
	end
	local transformReason: string? = nil
	local result = internal._backend:updateAsync(
		commerceSafetyKey(internal._environment),
		function(raw: unknown?, _revision: number): unknown?
			if raw == nil then
				return {
					schemaVersion = 1,
					reviewedConfigVersion = configVersion,
					disabledProductIds = {},
					conflictDigests = {},
					latestConflictDigest = nil,
				}
			end
			local safety = normalizeCommerceSafety(raw)
			if safety == nil then
				transformReason = "SAFETY_STATE_INVALID"
				return nil
			end
			return safety
		end,
		"commerce-safety-read"
	)
	if not result.ok or type(result.value) ~= "table" then
		return { ok = false, reason = transformReason or "SAFETY_STATE_UNAVAILABLE" }
	end
	local safety = normalizeCommerceSafety(result.value)
	if safety == nil then
		return { ok = false, reason = "SAFETY_STATE_INVALID" }
	end
	if safety.reviewedConfigVersion ~= configVersion then
		return { ok = false, reason = "CONFIG_VERSION_STALE", safety = safety }
	end
	return { ok = true, safety = safety }
end

function ServiceModel.canPromptProduct(
	self: DataService,
	userId: number,
	productId: string,
	configVersion: string,
	cooldownActive: boolean
): Result
	local safetyResult = self:loadCommerceSafety(configVersion)
	if not safetyResult.ok or safetyResult.safety == nil then
		return safetyResult
	end
	local internal = serviceInternal(self)
	if
		internal._localDisabledProductIds[productId] == true
		or safetyResult.safety.disabledProductIds[productId] == true
	then
		return { ok = false, reason = "PRODUCT_SAFETY_LATCHED", safety = safetyResult.safety }
	end
	local headroom = self:commerceHeadroom(userId, 1)
	if not headroom.ok then
		return headroom
	end
	if cooldownActive then
		return { ok = false, reason = "GADGET_COOLDOWN_ACTIVE", safety = safetyResult.safety }
	end
	return { ok = true, safety = safetyResult.safety }
end

function ServiceModel.exportSnapshot(self: DataService): unknown
	return serviceInternal(self)._backend:exportSnapshot()
end

local DataService = {}

function DataService.bindLifecycle(
	service: DataService,
	playerRemoving: PlayerRemovingSignal,
	bindToClose: (callback: () -> ()) -> ()
): LifecycleConnection
	local connection = playerRemoving:Connect(function(player: { UserId: number })
		service:release(player.UserId)
	end)
	bindToClose(function()
		service:flushClose()
		connection:Disconnect()
	end)
	return connection
end

function DataService.new(options: DataServiceOptions): DataService
	if options.backend == nil then
		error("DATA_BACKEND_REQUIRED")
	end
	local environment = options.environment or "studio"
	if environment == "" or string.find(environment, "[^%w_%-]") ~= nil then
		error("DATA_ENVIRONMENT_INVALID")
	end
	local ownerToken = options.ownerToken
	if ownerToken == nil then
		ownerToken = string.gsub(HttpService:GenerateGUID(false), "-", "")
	end
	if #ownerToken ~= 32 then
		error("DATA_OWNER_TOKEN_INVALID")
	end
	local backend = options.backend
	return setmetatable({
		_backend = backend,
		_clock = backend:clock(),
		_environment = environment,
		_keyspace = `FoodChainPlayer_v1_{environment}`,
		_ownerToken = ownerToken :: string,
		_profiles = {},
		_loaded = {},
		_nextRenewAt = {},
		_nextAutosaveAt = {},
		_maxReceipts = MAX_RECEIPTS,
		_localDisabledProductIds = {},
		_closed = false,
	}, ServiceModel) :: DataService
end

return table.freeze(DataService)
