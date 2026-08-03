--!strict

type ProfileData = {
	coins: number,
	namedStock: { [string]: number },
	lastCommittedEconomySeq: number,
}
type Snapshot = { revision: number, ownerToken: string, profile: ProfileData }
type Result = { ok: boolean, reason: string?, snapshot: Snapshot? }
type Request = {
	key: string,
	expectedRevision: number,
	ownerToken: string,
	economySeq: number,
	coinDelta: number,
	stockDeltas: { [string]: number },
	onCommitted: ((Snapshot) -> ())?,
}
type Store = {
	seed: (self: Store, key: string, ownerToken: string, profile: ProfileData) -> (),
	read: (self: Store, key: string) -> Snapshot?,
	compareUpdate: (self: Store, request: Request) -> Result,
	setOutage: (self: Store, enabled: boolean) -> (),
	injectConflictOnce: (self: Store) -> (),
}

local ServerScriptService = game:GetService("ServerScriptService")
local Tests = ServerScriptService:FindFirstChild("Tests")
local Support = if Tests then Tests:FindFirstChild("Support") else nil
local moduleScript = if Support then Support:FindFirstChild("VirtualProfileStore") else nil
if moduleScript == nil or not moduleScript:IsA("ModuleScript") then
	error("CONTRACT_MODULE_MISSING: VirtualProfileStore")
end
local VirtualProfileStore = require(moduleScript) :: { new: () -> Store }

local function expectEqual(actual: unknown, expected: unknown, label: string)
	if actual ~= expected then
		error(`{label}: expected={tostring(expected)} actual={tostring(actual)}`)
	end
end

local function newStore(): Store
	local store = VirtualProfileStore.new()
	store:seed("player:101", "owner-A", {
		coins = 100,
		namedStock = { SealCharm = 2, ThiefGlove = 1, DecoyOffering = 0, PushPlate = 0 },
		lastCommittedEconomySeq = 0,
	})
	return store
end

local function request(
	expectedRevision: number,
	ownerToken: string,
	economySeq: number,
	coinDelta: number,
	stockDeltas: { [string]: number }
): Request
	return {
		key = "player:101",
		expectedRevision = expectedRevision,
		ownerToken = ownerToken,
		economySeq = economySeq,
		coinDelta = coinDelta,
		stockDeltas = stockDeltas,
		onCommitted = nil,
	}
end

local function signature(snapshot: Snapshot?): string
	if snapshot == nil then
		return "nil"
	end
	return table.concat({
		tostring(snapshot.revision),
		snapshot.ownerToken,
		tostring(snapshot.profile.coins),
		tostring(snapshot.profile.lastCommittedEconomySeq),
		tostring(snapshot.profile.namedStock.SealCharm),
		tostring(snapshot.profile.namedStock.ThiefGlove),
	}, "|")
end

local function rejectWithoutMutation(store: Store, update: Request, reason: string): unknown
	local before = signature(store:read(update.key))
	local downstreamCalls = 0
	update.onCommitted = function(_snapshot: Snapshot)
		downstreamCalls += 1
	end
	local result = store:compareUpdate(update)
	local after = signature(store:read(update.key))
	if result.ok or result.reason ~= reason then
		error(`STORE_REJECTION_MISMATCH: expected={reason} actual={tostring(result.reason)}`)
	end
	expectEqual(after, before, `{reason} mutation`)
	expectEqual(downstreamCalls, 0, `{reason} downstream`)
	return {
		reason = result.reason,
		before = before,
		after = after,
		downstreamCalls = downstreamCalls,
	}
end

local tests = {
	{
		name = "atomic-update-and-deterministic-readback",
		class = "happy",
		run = function(_seed: number): unknown
			local store = newStore()
			local downstreamCalls = 0
			local update = request(1, "owner-A", 1, -10, { SealCharm = -1 })
			update.onCommitted = function(_snapshot: Snapshot)
				downstreamCalls += 1
			end
			local result = store:compareUpdate(update)
			if not result.ok or result.snapshot == nil then
				error(`STORE_SUCCESS_REJECTED: {tostring(result.reason)}`)
			end
			expectEqual(result.snapshot.revision, 2, "revision")
			expectEqual(result.snapshot.profile.coins, 90, "coins")
			expectEqual(result.snapshot.profile.namedStock.SealCharm, 1, "stock")
			expectEqual(result.snapshot.profile.lastCommittedEconomySeq, 1, "seq")
			expectEqual(downstreamCalls, 1, "downstream")
			local first = store:read("player:101")
			local second = store:read("player:101")
			expectEqual(signature(first), signature(second), "repeat read")
			if first == nil then
				error("STORE_READ_MISSING")
			end
			first.profile.coins = 9999
			expectEqual(
				if store:read("player:101")
					then (store:read("player:101") :: Snapshot).profile.coins
					else nil,
				90,
				"defensive copy"
			)
			return { revision = 2, coins = 90, stock = 1, economySeq = 1, downstreamCalls = 1 }
		end,
	},
	{
		name = "conflict-outage-and-owner-rejections-are-atomic",
		class = "failure",
		run = function(_seed: number): unknown
			local conflict = rejectWithoutMutation(
				newStore(),
				request(0, "owner-A", 1, -10, { SealCharm = -1 }),
				"CONFLICT"
			)
			local injectedStore = newStore()
			injectedStore:injectConflictOnce()
			local injected = rejectWithoutMutation(
				injectedStore,
				request(1, "owner-A", 1, -10, { SealCharm = -1 }),
				"CONFLICT"
			)
			local outageStore = newStore()
			outageStore:setOutage(true)
			local outage = rejectWithoutMutation(
				outageStore,
				request(1, "owner-A", 1, -10, { SealCharm = -1 }),
				"BACKEND_OUTAGE"
			)
			local foreign = rejectWithoutMutation(
				newStore(),
				request(1, "owner-B", 1, -10, { SealCharm = -1 }),
				"OWNER_TOKEN_REJECTED"
			)
			local stale = rejectWithoutMutation(
				newStore(),
				request(1, "owner-stale", 1, -10, { SealCharm = -1 }),
				"OWNER_TOKEN_REJECTED"
			)
			return {
				conflict = conflict,
				injected = injected,
				outage = outage,
				foreign = foreign,
				stale = stale,
			}
		end,
	},
	{
		name = "economy-sequence-and-partial-mutation-rejections-are-atomic",
		class = "failure",
		run = function(_seed: number): unknown
			local duplicateStore = newStore()
			if
				not duplicateStore:compareUpdate(request(1, "owner-A", 1, -10, { SealCharm = -1 })).ok
			then
				error("STORE_SETUP_FAILED")
			end
			local duplicate = rejectWithoutMutation(
				duplicateStore,
				request(2, "owner-A", 1, 0, {}),
				"ECONOMY_SEQ_DUPLICATE"
			)
			local oldStore = newStore()
			if not oldStore:compareUpdate(request(1, "owner-A", 2, 0, {})).ok then
				error("STORE_SETUP_SEQ_FAILED")
			end
			local old = rejectWithoutMutation(
				oldStore,
				request(2, "owner-A", 1, 0, {}),
				"ECONOMY_SEQ_NON_MONOTONIC"
			)
			local underflow = rejectWithoutMutation(
				newStore(),
				request(1, "owner-A", 1, -1000, { SealCharm = -3 }),
				"MUTATION_REJECTED"
			)
			return { duplicate = duplicate, nonMonotonic = old, underflow = underflow }
		end,
	},
}

return table.freeze({ name = "profile-store", tests = table.freeze(tests) })
