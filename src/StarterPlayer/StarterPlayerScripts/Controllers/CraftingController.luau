--!strict

local CraftingController = {}
local requestRemote: RemoteEvent? = nil
local cancelRemote: RemoteEvent? = nil
local choiceRemote: RemoteEvent? = nil

export type CraftRequest = {
	recipeId: string,
	faceId: number,
	slotA: number,
	slotB: number,
	slotAVersion: number,
	slotBVersion: number,
	sequence: number,
}

function CraftingController.start(request: RemoteEvent, cancel: RemoteEvent, choice: RemoteEvent)
	requestRemote = request
	cancelRemote = cancel
	choiceRemote = choice
end

function CraftingController.choose(choice: "Active1" | "Active2" | "New", sequence: number)
	if choiceRemote == nil then
		error("CRAFTING_CONTROLLER_NOT_STARTED")
	end
	choiceRemote:FireServer({ choice = choice, sequence = sequence })
end

function CraftingController.request(payload: CraftRequest)
	if requestRemote == nil then
		error("CRAFTING_CONTROLLER_NOT_STARTED")
	end
	requestRemote:FireServer(payload)
end

function CraftingController.cancel()
	if cancelRemote == nil then
		error("CRAFTING_CONTROLLER_NOT_STARTED")
	end
	cancelRemote:FireServer()
end

function CraftingController.stop()
	requestRemote = nil
	cancelRemote = nil
	choiceRemote = nil
end

return table.freeze(CraftingController)
