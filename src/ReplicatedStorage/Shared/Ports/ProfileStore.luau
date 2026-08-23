--!strict

export type ProfileData = {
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

export type GadgetOperation = {
	opId: string,
	roundId: number,
	economySeq: number,
	gadgetId: string,
	stockBefore: number,
	cooldownBefore: number,
	cooldownAfter: number,
	status: "PENDING" | "FINALIZED" | "ABORT_REFUNDED",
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
	winDelta: number?,
	matchDelta: number?,
	placementDelta: number?,
	stockDeltas: { [string]: number },
	gadgetMutation: GadgetMutation?,
	onCommitted: ((Snapshot) -> ())?,
}

export type GadgetMutation =
	{ kind: "reserve", operation: GadgetOperation }
	| { kind: "abortOperation", opId: string }
	| { kind: "finalizeRound", roundId: number }
	| { kind: "reconcileAbort", roundId: number }

export type UpdateResult = { ok: boolean, reason: string?, snapshot: Snapshot? }

export type ProfileStore = {
	read: (self: ProfileStore, key: string) -> Snapshot?,
	compareUpdate: (self: ProfileStore, request: UpdateRequest) -> UpdateResult,
}

return table.freeze({})
