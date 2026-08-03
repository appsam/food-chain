--!strict

type ProfileData = {
	coins: number,
	namedStock: { [string]: number },
	lastCommittedEconomySeq: number,
}
type Snapshot = { revision: number, ownerToken: string, profile: ProfileData }
type Request = {
	key: string,
	expectedRevision: number,
	ownerToken: string,
	economySeq: number,
	coinDelta: number,
	stockDeltas: { [string]: number },
	onCommitted: ((Snapshot) -> ())?,
}
type Result = { ok: boolean, reason: string?, snapshot: Snapshot? }
type StoreState = {
	_records: { [string]: Snapshot },
	_outage: boolean,
	_conflictOnce: boolean,
}

local VirtualProfileStore = {}
local Store = {}
Store.__index = Store

local function cloneProfile(profile: ProfileData): ProfileData
	return {
		coins = profile.coins,
		namedStock = table.clone(profile.namedStock),
		lastCommittedEconomySeq = profile.lastCommittedEconomySeq,
	}
end

local function cloneSnapshot(snapshot: Snapshot): Snapshot
	return {
		revision = snapshot.revision,
		ownerToken = snapshot.ownerToken,
		profile = cloneProfile(snapshot.profile),
	}
end

local function rejected(reason: string): Result
	return { ok = false, reason = reason }
end

local function validWhole(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge and value % 1 == 0
end

function VirtualProfileStore.new()
	return setmetatable({
		_records = {},
		_outage = false,
		_conflictOnce = false,
	}, Store)
end

function Store.seed(self: StoreState, key: string, ownerToken: string, profile: ProfileData)
	if self._records[key] ~= nil then
		error("PROFILE_ALREADY_SEEDED")
	end
	self._records[key] = { revision = 1, ownerToken = ownerToken, profile = cloneProfile(profile) }
end

function Store.read(self: StoreState, key: string): Snapshot?
	local snapshot = self._records[key]
	return if snapshot == nil then nil else cloneSnapshot(snapshot)
end

function Store.setOutage(self: StoreState, enabled: boolean)
	self._outage = enabled
end

function Store.injectConflictOnce(self: StoreState)
	self._conflictOnce = true
end

function Store.compareUpdate(self: StoreState, request: Request): Result
	if self._outage then
		return rejected("BACKEND_OUTAGE")
	end
	if self._conflictOnce then
		self._conflictOnce = false
		return rejected("CONFLICT")
	end
	local current = self._records[request.key]
	if current == nil or current.revision ~= request.expectedRevision then
		return rejected("CONFLICT")
	end
	if current.ownerToken ~= request.ownerToken then
		return rejected("OWNER_TOKEN_REJECTED")
	end
	if request.economySeq == current.profile.lastCommittedEconomySeq then
		return rejected("ECONOMY_SEQ_DUPLICATE")
	end
	if request.economySeq < current.profile.lastCommittedEconomySeq then
		return rejected("ECONOMY_SEQ_NON_MONOTONIC")
	end
	if not validWhole(request.economySeq) or not validWhole(request.coinDelta) then
		return rejected("MUTATION_REJECTED")
	end
	local nextProfile = cloneProfile(current.profile)
	nextProfile.coins += request.coinDelta
	if nextProfile.coins < 0 then
		return rejected("MUTATION_REJECTED")
	end
	for stockId, delta in pairs(request.stockDeltas) do
		if type(stockId) ~= "string" or not validWhole(delta) then
			return rejected("MUTATION_REJECTED")
		end
		local nextAmount = (nextProfile.namedStock[stockId] or 0) + delta
		if nextAmount < 0 then
			return rejected("MUTATION_REJECTED")
		end
		nextProfile.namedStock[stockId] = nextAmount
	end
	nextProfile.lastCommittedEconomySeq = request.economySeq
	local committed =
		{ revision = current.revision + 1, ownerToken = current.ownerToken, profile = nextProfile }
	self._records[request.key] = committed
	local resultSnapshot = cloneSnapshot(committed)
	if request.onCommitted then
		request.onCommitted(cloneSnapshot(committed))
	end
	return { ok = true, snapshot = resultSnapshot }
end

return table.freeze(VirtualProfileStore)
