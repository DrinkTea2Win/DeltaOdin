package registry_io

import "core:testing"
import core "../core"

@(test)
test_load_registry_basic :: proc(t: ^testing.T) {
	sample := `[{"id":1,"name":"stone","solid":true,"texture_tile":0},{"id":2,"name":"dirt","solid":true,"texture_tile":1},{"id":3,"name":"grass","solid":true,"texture_tile":2}]`
	reg, ok := load_registry_from_bytes(transmute([]byte)sample)
	defer core.destroy_registry(&reg)
	testing.expect(t, ok, "registry should load successfully")
	testing.expect_value(t, len(reg.blocks), 3)
	b, found := core.find_block_by_id(&reg, 2)
	testing.expect(t, found, "id=2 should exist")
	testing.expect_value(t, b.name, "dirt")
	b2, found2 := core.find_block_by_name(&reg, "grass")
	testing.expect(t, found2, "grass should exist")
	testing.expect_value(t, b2.id, u16(3))
}

@(test)
test_load_registry_rejects_duplicate_id :: proc(t: ^testing.T) {
	dup := `[{"id":1,"name":"stone","solid":true,"texture_tile":0},{"id":1,"name":"dirt","solid":true,"texture_tile":1}]`
	reg, ok := load_registry_from_bytes(transmute([]byte)dup)
	defer core.destroy_registry(&reg)
	testing.expect(t, !ok, "duplicate id must be rejected")
}
