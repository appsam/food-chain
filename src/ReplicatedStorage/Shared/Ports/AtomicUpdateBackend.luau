--!strict

export type AtomicResult<T> = { ok: boolean, reason: string?, value: T? }

export type AtomicUpdateBackend<T> = {
	read: (self: AtomicUpdateBackend<T>, key: string) -> T?,
	compareUpdate: (
		self: AtomicUpdateBackend<T>,
		key: string,
		expectedRevision: number,
		transform: (T) -> T
	) -> AtomicResult<T>,
}

return table.freeze({})
