--!strict

local LogService = game:GetService("LogService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Fixtures = require(script.Parent.SpawnFixtures)

local READY_REMOTE_NAME = "FoodChainTodo8ClientReady"
local readyUsers: { [number]: boolean } = {}
local projectErrors: { string } = {}

local existing = ReplicatedStorage:FindFirstChild(READY_REMOTE_NAME)
if existing ~= nil and not existing:IsA("RemoteEvent") then
	error("TODO8_READY_REMOTE_TYPE_INVALID")
end
local readyRemote = if existing ~= nil and existing:IsA("RemoteEvent")
	then existing
	else Instance.new("RemoteEvent")
readyRemote.Name = READY_REMOTE_NAME
readyRemote.OnServerEvent:Connect(function(player: Player)
	if player.Parent == Players then
		readyUsers[player.UserId] = true
	end
end)
if readyRemote.Parent == nil then
	readyRemote.Parent = ReplicatedStorage
end

LogService.MessageOut:Connect(function(message: string, messageType: Enum.MessageType)
	if messageType == Enum.MessageType.MessageError then
		table.insert(projectErrors, message)
	end
end)

local Support = {}

function Support.waitUntil(label: string, timeoutSeconds: number, predicate: () -> boolean)
	local deadline = os.clock() + timeoutSeconds
	while not predicate() do
		if os.clock() >= deadline then
			error("TODO8_WAIT_TIMEOUT:" .. label)
		end
		task.wait()
	end
end

function Support.readyCount(): number
	local count = 0
	for _ in readyUsers do
		count += 1
	end
	return count
end

function Support.awaitSixClients(): { Player }
	Support.waitUntil("six authenticated clients", 60, function(): boolean
		return #Players:GetPlayers() == 6 and Support.readyCount() == 6
	end)
	local players = Players:GetPlayers()
	table.sort(players, function(left: Player, right: Player): boolean
		return left.UserId < right.UserId
	end)
	Fixtures.equal(#players, 6, "real Studio player count")
	Fixtures.equal(Support.readyCount(), 6, "real Studio client handshakes")
	return players
end

function Support.movePlayer(player: Player, position: Vector3): BasePart
	local root: BasePart? = nil
	Support.waitUntil("character root " .. tostring(player.UserId), 30, function(): boolean
		local character = player.Character
		local candidate = if character == nil
			then nil
			else character:FindFirstChild("HumanoidRootPart")
		if candidate ~= nil and candidate:IsA("BasePart") then
			root = candidate
			return true
		end
		return false
	end)
	if root == nil then
		error("TODO8_CHARACTER_ROOT_UNREACHABLE")
	end
	root.CFrame = CFrame.new(position)
	return root
end

function Support.projectErrors(): { string }
	return table.clone(projectErrors)
end

return table.freeze(Support)
