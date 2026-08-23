--!strict

type ProfileData = {
	coins: number,
	wins: number?,
	matches: number?,
	placements: number?,
	namedStock: { [string]: number },
	lastCommittedEconomySeq: number,
	gadgetCooldowns: { [string]: number }?,
	pendingGadgetOps: { [string]: GadgetOperation }?,
	roundSettlements: { [string]: string }?,
}
type GadgetOperation = {
	opId: string,
	roundId: number,
	economySeq: number,
	gadgetId: string,
	stockBefore: number,
	cooldownBefore: number,
	cooldownAfter: number,
	status: "PENDING" | "FINALIZED" | "ABORT_REFUNDED",
}
type Snapshot = { revision: number, ownerToken: string, profile: ProfileData }
type Request = {
	key: string,
	expectedRevision: number,
	ownerToken: string,
	economySeq: number,
	coinDelta: number,
	winDelta: number?,
	matchDelta: number?,
	placementDelta: number?,
	stockDeltas: { [string]: number },
	gadgetMutation: (
		{ kind: "reserve", operation: GadgetOperation }
		| { kind: "abortOperation", opId: string }
		| { kind: "finalizeRound", roundId: number }
		| { kind: "reconcileAbort", roundId: number }
	)?,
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
	local pending: { [string]: GadgetOperation } = {}
	for opId, op in pairs(profile.pendingGadgetOps or {}) do
		pending[opId] = table.clone(op)
	end
	return {
		coins = profile.coins,
		wins = profile.wins or 0,
		matches = profile.matches or 0,
		placements = profile.placements or 0,
		namedStock = table.clone(profile.namedStock),
		lastCommittedEconomySeq = profile.lastCommittedEconomySeq,
		gadgetCooldowns = table.clone(profile.gadgetCooldowns or {}),
		pendingGadgetOps = pending,
		roundSettlements = table.clone(profile.roundSettlements or {}),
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
	local isAbort = request.gadgetMutation ~= nil
		and request.gadgetMutation.kind == "abortOperation"
	if request.economySeq == current.profile.lastCommittedEconomySeq and not isAbort then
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
	nextProfile.wins = (nextProfile.wins or 0) + (request.winDelta or 0)
	nextProfile.matches = (nextProfile.matches or 0) + (request.matchDelta or 0)
	nextProfile.placements = (nextProfile.placements or 0) + (request.placementDelta or 0)
	if
		not validWhole(request.winDelta or 0)
		or not validWhole(request.matchDelta or 0)
		or not validWhole(request.placementDelta or 0)
	then
		return rejected("MUTATION_REJECTED")
	end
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
	if not isAbort then
		nextProfile.lastCommittedEconomySeq = request.economySeq
	end
	local mutation = request.gadgetMutation
	if mutation ~= nil then
		local cooldowns = nextProfile.gadgetCooldowns :: { [string]: number }
		local pending = nextProfile.pendingGadgetOps :: { [string]: GadgetOperation }
		local settlements = nextProfile.roundSettlements :: { [string]: string }
		if mutation.kind == "reserve" then
			local op = mutation.operation
			if pending[op.opId] ~= nil or settlements[tostring(op.roundId)] == "FINALIZED" then
				return rejected("GADGET_OP_DUPLICATE")
			end
			cooldowns[op.gadgetId] = op.cooldownAfter
			pending[op.opId] = table.clone(op)
		elseif mutation.kind == "abortOperation" then
			local op = pending[mutation.opId]
			if op == nil or op.status ~= "PENDING" then
				return rejected("GADGET_OP_NOT_PENDING")
			end
			nextProfile.namedStock[op.gadgetId] = (nextProfile.namedStock[op.gadgetId] or 0) + 1
			cooldowns[op.gadgetId] = op.cooldownBefore
			op.status = "ABORT_REFUNDED"
		elseif mutation.kind == "finalizeRound" then
			for _, op in pairs(pending) do
				if op.roundId == mutation.roundId and op.status == "PENDING" then
					op.status = "FINALIZED"
				end
			end
			settlements[tostring(mutation.roundId)] = "FINALIZED"
		elseif mutation.kind == "reconcileAbort" then
			if settlements[tostring(mutation.roundId)] ~= "FINALIZED" then
				for _, op in pairs(pending) do
					if op.roundId == mutation.roundId and op.status == "PENDING" then
						nextProfile.namedStock[op.gadgetId] = (
							nextProfile.namedStock[op.gadgetId] or 0
						) + 1
						cooldowns[op.gadgetId] = op.cooldownBefore
						op.status = "ABORT_REFUNDED"
					end
				end
				settlements[tostring(mutation.roundId)] = "ABORT_REFUNDED"
			end
		end
	end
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
