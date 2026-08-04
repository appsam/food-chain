--!strict

export type Gate = {
	begin: (contactId: string) -> boolean,
	finish: (contactId: string) -> (),
	reset: () -> (),
	count: () -> number,
}

local function new(limit: number): Gate
	local contacts: { [string]: boolean } = {}
	local contactCount = 0
	local gate: Gate
	gate = {
		begin = function(contactId: string): boolean
			if contacts[contactId] then
				return true
			end
			if contactCount >= limit then
				return false
			end
			contacts[contactId] = true
			contactCount += 1
			return true
		end,
		finish = function(contactId: string)
			if contacts[contactId] then
				contacts[contactId] = nil
				contactCount -= 1
			end
		end,
		reset = function()
			table.clear(contacts)
			contactCount = 0
		end,
		count = function(): number
			return contactCount
		end,
	}
	return gate
end

return table.freeze({ new = new })
