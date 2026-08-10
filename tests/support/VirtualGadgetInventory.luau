--!strict

local VirtualGadgetInventory = {}

type RawItem = { itemId: string, sealedUntil: number?, reserved: boolean? }
type State = {
	items: { [number]: { RawItem } },
	immunity: { [number]: number },
	prepared: { [string]: any },
	rejectNext: { [string]: string },
}

local function key(request: any): string
	return `{request.userId}:{request.economySeq}`
end

function VirtualGadgetInventory.new(): any
	local state: State = { items = {}, immunity = {}, prepared = {}, rejectNext = {} }
	local adapter = {}

	function adapter.seed(userId: number, items: { RawItem })
		local copy: { RawItem } = {}
		for _, item in items do
			table.insert(copy, table.clone(item))
		end
		state.items[userId] = copy
	end

	function adapter.rejectNext(gadgetId: string, reason: string)
		state.rejectNext[gadgetId] = reason
	end

	function adapter.snapshot(): any
		return table.clone(state)
	end

	adapter.port = {
		prepare = function(request: any): any
			local actorItems = state.items[request.userId]
			if actorItems == nil then
				return { ok = false, reason = "GADGET_INVENTORY_ACTOR_MISSING" }
			end
			if request.gadgetId == "SealCharm" then
				for _, item in actorItems do
					if
						(request.selectedItemId == nil or item.itemId == request.selectedItemId)
						and not item.reserved
						and (item.sealedUntil or 0) <= request.nowTick
					then
						state.prepared[key(request)] = { kind = "SealCharm", item = item }
						return { ok = true, itemId = item.itemId }
					end
				end
				return { ok = false, reason = "SEAL_TARGET_INVALID" }
			end
			local targetId = request.targetUserId
			local targetItems = if targetId then state.items[targetId] else nil
			if
				targetId == nil
				or targetItems == nil
				or #targetItems < 3
				or (state.immunity[targetId] or 0) > request.nowTick
			then
				return { ok = false, reason = "THEFT_TARGET_INVALID" }
			end
			local candidates: { RawItem } = {}
			for _, item in targetItems do
				if not item.reserved and (item.sealedUntil or 0) <= request.nowTick then
					table.insert(candidates, item)
				end
			end
			table.sort(candidates, function(left, right)
				return left.itemId < right.itemId
			end)
			if candidates[1] == nil then
				return { ok = false, reason = "THEFT_NO_ELIGIBLE_ITEM" }
			end
			state.prepared[key(request)] = {
				kind = "ThiefGlove",
				item = candidates[1],
				targetUserId = targetId,
			}
			return { ok = true, itemId = candidates[1].itemId, targetUserId = targetId }
		end,
		commit = function(request: any): any
			local prepared = state.prepared[key(request)]
			state.prepared[key(request)] = nil
			local rejected = state.rejectNext[request.gadgetId]
			state.rejectNext[request.gadgetId] = nil
			if rejected ~= nil then
				return { ok = false, reason = rejected }
			end
			if prepared == nil then
				return { ok = false, reason = "GADGET_INVENTORY_PREPARATION_STALE" }
			end
			if prepared.kind == "SealCharm" then
				prepared.item.sealedUntil = request.nowTick + 2700
				return { ok = true, itemId = prepared.item.itemId }
			end
			local targetItems = state.items[prepared.targetUserId]
			for index, item in targetItems do
				if item == prepared.item then
					table.remove(targetItems, index)
					break
				end
			end
			table.insert(state.items[request.userId], prepared.item)
			state.immunity[prepared.targetUserId] = request.nowTick + 1800
			return {
				ok = true,
				itemId = prepared.item.itemId,
				targetUserId = prepared.targetUserId,
			}
		end,
	}

	return adapter
end

return table.freeze(VirtualGadgetInventory)
