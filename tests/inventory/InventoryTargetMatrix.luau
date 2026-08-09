--!strict

-- Target-state rows are necessarily integration tests: InventoryModel alone
-- cannot observe whether a live world pickup was claimed, moved, expired, or
-- version-changed. InventoryStudioProductionCases executes all four through
-- InventoryService -> SpawnService and records the production actualReason,
-- byte-identical inventory state, serverSequenceBefore, and serverSequenceAfter.
-- Keeping this group empty prevents a model-only fixture from masquerading as
-- target revalidation evidence in the exhaustive property-matrix run.

return table.freeze({})
