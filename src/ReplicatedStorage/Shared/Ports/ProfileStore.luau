--!strict

export type ProfileData = {
	coins: number,
	namedStock: { [string]: number },
	lastCommittedEconomySeq: number,
}

export type Snapshot = {
	revision: number,
	ownerToken: string,
	profile: ProfileData,
}

export type UpdateRequest = {
	key: string,
	expectedRevision: number,
	ownerToken: string,
	economySeq: number,
	coinDelta: number,
	stockDeltas: { [string]: number },
	onCommitted: ((Snapshot) -> ())?,
}

export type UpdateResult = { ok: boolean, reason: string?, snapshot: Snapshot? }

export type ProfileStore = {
	read: (self: ProfileStore, key: string) -> Snapshot?,
	compareUpdate: (self: ProfileStore, request: UpdateRequest) -> UpdateResult,
}

return table.freeze({})
