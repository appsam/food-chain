--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Gadgets = require(ReplicatedStorage.Shared.Config.Gadgets)
local GadgetModel = require(ReplicatedStorage.Shared.Gadgets.GadgetModel)
local RoundService = require(script.Parent.RoundService)

type Runtime = {
	model: GadgetModel.Harness,
	store: any,
	roundId: number,
	remote: RemoteEvent,
	result: RemoteEvent,
	connections: { RBXScriptConnection },
	roundDisconnect: (() -> ())?,
}

local GadgetService = {}
local active: Runtime? = nil
local REQUEST_REMOTE = "FoodChainGadgetRequest"
local RESULT_REMOTE = "FoodChainGadgetResult"

local function ownedRemote(name: string): RemoteEvent
	local found = ReplicatedStorage:FindFirstChild(name)
	if found ~= nil then
		if not found:IsA("RemoteEvent") then
			error(`GADGET_REMOTE_INVALID:{name}`)
		end
		return found
	end
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote.Parent = ReplicatedStorage
	return remote
end

local function memoryStore()
	local records: { [string]: any } = {}
	local store = {}
	function store:seed(key: string, token: string, stock: { [string]: number })
		records[key] = {
			revision = 1,
			ownerToken = token,
			profile = {
				coins = 0,
				namedStock = table.clone(stock),
				lastCommittedEconomySeq = 0,
				gadgetCooldowns = {},
				pendingGadgetOps = {},
				roundSettlements = {},
			},
		}
	end
	function store:read(key: string): any?
		local value = records[key]
		return if value then table.clone(value) else nil
	end
	function store:compareUpdate(request: any): any
		local value = records[request.key]
		if value == nil or value.revision ~= request.expectedRevision then
			return { ok = false, reason = "CONFLICT" }
		end
		if value.ownerToken ~= request.ownerToken then
			return { ok = false, reason = "OWNER_TOKEN_REJECTED" }
		end
		local profile = value.profile
		if request.economySeq <= profile.lastCommittedEconomySeq then
			return { ok = false, reason = "ECONOMY_SEQ_NON_MONOTONIC" }
		end
		for id, delta in request.stockDeltas do
			local nextStock = (profile.namedStock[id] or 0) + delta
			if nextStock < 0 then
				return { ok = false, reason = "MUTATION_REJECTED" }
			end
			profile.namedStock[id] = nextStock
		end
		local mutation = request.gadgetMutation
		if mutation.kind == "reserve" then
			local op = mutation.operation
			profile.gadgetCooldowns[op.gadgetId] = op.cooldownAfter
			profile.pendingGadgetOps[op.opId] = table.clone(op)
		else
			local roundKey = tostring(mutation.roundId)
			if mutation.kind == "finalizeRound" then
				for _, op in profile.pendingGadgetOps do
					if op.roundId == mutation.roundId and op.status == "PENDING" then
						op.status = "FINALIZED"
					end
				end
				profile.roundSettlements[roundKey] = "FINALIZED"
			elseif profile.roundSettlements[roundKey] ~= "FINALIZED" then
				for _, op in profile.pendingGadgetOps do
					if op.roundId == mutation.roundId and op.status == "PENDING" then
						profile.namedStock[op.gadgetId] += 1
						profile.gadgetCooldowns[op.gadgetId] = op.cooldownBefore
						op.status = "ABORT_REFUNDED"
					end
				end
				profile.roundSettlements[roundKey] = "ABORT_REFUNDED"
			end
		end
		profile.lastCommittedEconomySeq = request.economySeq
		value.revision += 1
		return { ok = true, snapshot = self:read(request.key) }
	end
	return store
end

local function equippedFor(player: Player): string
	local explicit = player:GetAttribute("FoodChainGadgetType")
	if type(explicit) == "string" then
		for _, cfg in Gadgets.Catalog do
			if cfg.Id == explicit then
				return explicit
			end
		end
	end
	return "VineSnare"
end

local function nearestTarget(player: Player): number?
	local root = if player.Character
		then player.Character:FindFirstChild("HumanoidRootPart")
		else nil
	if root == nil or not root:IsA("BasePart") then
		return nil
	end
	local best: Player? = nil
	local bestDistance = math.huge
	for _, candidate in Players:GetPlayers() do
		local candidateRoot = if candidate.Character
			then candidate.Character:FindFirstChild("HumanoidRootPart")
			else nil
		if candidate ~= player and candidateRoot ~= nil and candidateRoot:IsA("BasePart") then
			local distance = (candidateRoot.Position - root.Position).Magnitude
			if
				distance < bestDistance
				or (distance == bestDistance and best ~= nil and candidate.UserId < best.UserId)
			then
				best = candidate
				bestDistance = distance
			end
		end
	end
	return if bestDistance <= 12 and best ~= nil then best.UserId else nil
end

local function decode(raw: unknown, player: Player): GadgetModel.ActivateRequest?
	if type(raw) ~= "table" then
		return nil
	end
	local value = raw :: { [any]: any }
	if type(value.gadgetId) ~= "string" or type(value.economySeq) ~= "number" then
		return nil
	end
	return {
		userId = player.UserId,
		gadgetId = value.gadgetId,
		economySeq = value.economySeq,
		nowTick = math.floor(Workspace:GetServerTimeNow() * 60),
		targetUserId = nearestTarget(player),
		selectedItemId = if type(value.selectedItemId) == "string"
			then value.selectedItemId
			else nil,
		placementSafe = value.placementSafe == true,
		pushDistance = 8,
		destinationSafe = value.destinationSafe == true,
	}
end

local function seedPlayer(runtime: Runtime, player: Player)
	local key = tostring(player.UserId)
	local token = `session:{runtime.roundId}:{player.UserId}`
	local stock = { SealCharm = 3, ThiefGlove = 3, DecoyOffering = 3, PushPlate = 3 }
	runtime.store:seed(key, token, stock)
	runtime.model.seedPlayer(player.UserId, key, token, equippedFor(player), {})
end

local function start()
	if active ~= nil then
		return
	end
	local store = memoryStore()
	local model = GadgetModel.new(store, 1)
	local runtime: Runtime = {
		model = model,
		store = store,
		roundId = 1,
		remote = ownedRemote(REQUEST_REMOTE),
		result = ownedRemote(RESULT_REMOTE),
		connections = {},
		roundDisconnect = nil,
	}
	active = runtime
	for _, player in Players:GetPlayers() do
		seedPlayer(runtime, player)
	end
	table.insert(
		runtime.connections,
		Players.PlayerAdded:Connect(function(player)
			seedPlayer(runtime, player)
		end)
	)
	table.insert(
		runtime.connections,
		runtime.remote.OnServerEvent:Connect(function(player, raw)
			local request = decode(raw, player)
			local result = if request
				then runtime.model.activate(request)
				else { ok = false, reason = "GADGET_REQUEST_INVALID" }
			if RunService:IsStudio() then
				player:SetAttribute("Todo11GadgetReady", true)
				player:SetAttribute(
					"Todo11GadgetResult",
					if result.ok then "OK" else tostring(result.reason)
				)
			end
			runtime.result:FireClient(player, result)
			ReplicatedStorage:SetAttribute(
				"FoodChainGadgetBoundaryCalls",
				(ReplicatedStorage:GetAttribute("FoodChainGadgetBoundaryCalls") or 0) + 1
			)
		end)
	)
	runtime.roundDisconnect = RoundService.observe(function(snapshot)
		if active ~= runtime then
			return
		end
		runtime.model.setPhase(snapshot.phase, math.floor(Workspace:GetServerTimeNow() * 60))
		if snapshot.phase == "Results" then
			runtime.model.finalizeRound(runtime.roundId, 1000000 + snapshot.roundId, false)
		end
	end)
end

local function stop()
	local runtime = active
	active = nil
	if runtime == nil then
		return
	end
	if runtime.roundDisconnect then
		runtime.roundDisconnect()
	end
	for _, connection in runtime.connections do
		connection:Disconnect()
	end
end

GadgetService.newHarness = GadgetModel.new
GadgetService.start = start
GadgetService.stop = stop
GadgetService.getActiveHarnessForStudioTests = function(): GadgetModel.Harness?
	return if active then active.model else nil
end

return table.freeze(GadgetService)
