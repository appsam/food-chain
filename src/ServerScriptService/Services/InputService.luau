--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local StudioTestService = game:GetService("StudioTestService")

local InputIntentContract = require(ReplicatedStorage.Shared.Net.InputIntentContract)
local SecurityBoundary = require(ReplicatedStorage.Shared.Net.SecurityBoundary)

local REMOTE_NAME = "FoodChainInputIntent"
local PHASE_ATTRIBUTE = "FoodChainPhase"

type Intent = InputIntentContract.Intent
type Result = { ok: boolean, reason: string?, intent: Intent? }
type ValidatedIntentHandler = (Player, Intent) -> ()
type IntentResultHandler = (Player, Result, { unknown }) -> ()
export type Harness = {
	handle: (playerKey: string, tuple: { unknown }, now: number?) -> Result,
	resetPlayer: (playerKey: string) -> (),
	resetAll: () -> (),
	diagnostics: () -> SecurityBoundary.Diagnostics,
}
export type RemoteIngressWitness = {
	remoteName: string,
	handlerInvocations: number,
	admitted: boolean,
	reason: string?,
	mutationBefore: number,
	mutationAfter: number,
}

local activeRemote: RemoteEvent? = nil
local activeHarness: Harness? = nil
local connections: { RBXScriptConnection } = {}
local ownsRemote = false
local validatedIntentHandler: ValidatedIntentHandler? = nil
local intentResultHandler: IntentResultHandler? = nil
local handleRemoteIngress: (Player, { unknown }) -> RemoteIngressWitness

local function recordAdmission(result: Result)
	local attribute = if result.ok then "FoodChainSecurityAccepted" else "FoodChainSecurityDenied"
	local current = ReplicatedStorage:GetAttribute(attribute)
	ReplicatedStorage:SetAttribute(
		attribute,
		(if type(current) == "number" then current else 0) + 1
	)
end

local function securityMutationCount(): number
	local accepted = ReplicatedStorage:GetAttribute("FoodChainSecurityAccepted")
	local denied = ReplicatedStorage:GetAttribute("FoodChainSecurityDenied")
	return (if type(accepted) == "number" then accepted else 0)
		+ (if type(denied) == "number" then denied else 0)
end

local function todo21StudioAccessAllowed(): boolean
	local rawArgs: unknown = StudioTestService:GetTestArgs()
	return RunService:IsStudio()
		and type(rawArgs) == "string"
		and string.sub(rawArgs, 1, 7) == "todo21:"
end

local function newHarness(getPhase: (string) -> string): Harness
	local boundary = SecurityBoundary.newIngressBoundary()
	local harness: Harness
	harness = {
		handle = function(playerKey: string, tuple: { unknown }, observedNow: number?): Result
			local admission = boundary:admit(playerKey, tuple, tuple[3], observedNow)
			if not admission.ok then
				local reason = admission.reason
				if reason == "REMOTE_SHAPE_REJECTED" then
					reason = "INTENT_SHAPE"
				elseif reason == "REMOTE_SEQUENCE_INVALID" then
					reason = "INTENT_SEQUENCE"
				elseif reason == "REMOTE_SEQUENCE_STALE" then
					reason = "INTENT_SEQUENCE_STALE"
				end
				return { ok = false, reason = reason }
			end
			local decoded = InputIntentContract.decode(tuple)
			if not decoded.ok then
				return { ok = false, reason = decoded.reason }
			end
			local intent = decoded.value
			local authoritativePhase = getPhase(playerKey)
			if intent.phase ~= authoritativePhase then
				return { ok = false, reason = "INTENT_PHASE_FORGED" }
			end
			if intent.command == "Jump" and authoritativePhase ~= "Phase1" then
				return { ok = false, reason = "JUMP_PHASE_REJECTED" }
			end
			return { ok = true, intent = intent }
		end,
		resetPlayer = function(playerKey: string)
			boundary:resetPlayer(playerKey)
		end,
		resetAll = function()
			boundary:resetAll()
		end,
		diagnostics = function(): SecurityBoundary.Diagnostics
			return boundary:diagnostics()
		end,
	}
	return harness
end

local function phase(): string
	local current = ReplicatedStorage:GetAttribute(PHASE_ATTRIBUTE)
	return if current == "Phase1" or current == "Phase2" then current else "Lobby"
end

local function stop()
	local harness = activeHarness
	if harness ~= nil then
		harness.resetAll()
	end
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	local remote = activeRemote
	if ownsRemote and remote ~= nil then
		remote:Destroy()
	end
	activeRemote = nil
	activeHarness = nil
	ownsRemote = false
end

local function start(): RemoteEvent
	local current = activeRemote
	if current ~= nil and current.Parent == ReplicatedStorage then
		return current
	end
	stop()
	if ReplicatedStorage:GetAttribute(PHASE_ATTRIBUTE) == nil then
		ReplicatedStorage:SetAttribute(PHASE_ATTRIBUTE, "Lobby")
	end

	local existing = ReplicatedStorage:FindFirstChild(REMOTE_NAME)
	if existing ~= nil and not existing:IsA("RemoteEvent") then
		error("INPUT_REMOTE_TYPE_INVALID")
	end
	local remote: RemoteEvent
	if existing == nil then
		remote = Instance.new("RemoteEvent")
	elseif existing:IsA("RemoteEvent") then
		remote = existing
	else
		error("INPUT_REMOTE_TYPE_INVALID")
	end
	if existing == nil then
		remote.Name = REMOTE_NAME
		remote:SetAttribute("OwnedBy", "FoodChainInputService")
		remote.Parent = ReplicatedStorage
		ownsRemote = true
	end

	local harness = newHarness(function(_playerKey: string): string
		return phase()
	end)
	activeRemote = remote
	activeHarness = harness
	table.insert(
		connections,
		remote.OnServerEvent:Connect(function(player: Player, ...: unknown)
			handleRemoteIngress(player, { ... })
		end)
	)
	table.insert(
		connections,
		Players.PlayerRemoving:Connect(function(player: Player)
			local mounted = activeHarness
			if mounted ~= nil then
				mounted.resetPlayer(tostring(player.UserId))
			end
		end)
	)
	return remote
end

local function setValidatedIntentHandler(handler: ValidatedIntentHandler?)
	validatedIntentHandler = handler
end

local function setIntentResultHandler(handler: IntentResultHandler?)
	intentResultHandler = handler
end

handleRemoteIngress = function(player: Player, tuple: { unknown }): RemoteIngressWitness
	local mutationBefore = securityMutationCount()
	local mounted = activeHarness
	if mounted == nil then
		return {
			remoteName = REMOTE_NAME,
			handlerInvocations = 0,
			admitted = false,
			reason = "INPUT_SERVICE_INACTIVE",
			mutationBefore = mutationBefore,
			mutationAfter = mutationBefore,
		}
	end
	local result = mounted.handle(tostring(player.UserId), tuple)
	recordAdmission(result)
	local resultHandler = intentResultHandler
	if resultHandler ~= nil then
		resultHandler(player, result, tuple)
	end
	local handler = validatedIntentHandler
	if result.ok and result.intent ~= nil and handler ~= nil then
		handler(player, result.intent)
	end
	return {
		remoteName = REMOTE_NAME,
		handlerInvocations = 1,
		admitted = result.ok,
		reason = result.reason,
		mutationBefore = mutationBefore,
		mutationAfter = securityMutationCount(),
	}
end

local function invokeRemoteIngressForStudioTests(
	player: Player,
	tuple: { unknown }
): RemoteIngressWitness
	if not todo21StudioAccessAllowed() then
		error("TODO21_INPUT_INGRESS_ACCESS_DENIED")
	end
	return handleRemoteIngress(player, tuple)
end

return table.freeze({
	newHarness = newHarness,
	start = start,
	stop = stop,
	setValidatedIntentHandler = setValidatedIntentHandler,
	setIntentResultHandler = setIntentResultHandler,
	invokeRemoteIngressForStudioTests = invokeRemoteIngressForStudioTests,
})
