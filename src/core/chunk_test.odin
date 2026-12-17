package core

import "core:testing"

test_chunk_registry :: proc() -> (reg: Registry) {
	sample := `[{"id":1,"name":"stone","solid":true,"texture_tile":0},{"id":2,"name":"dirt","solid":true,"texture_tile":1},{"id":3,"name":"grass","solid":true,"texture_tile":2}]`
	reg, _ = load_registry_from_bytes(transmute([]byte)sample)
	return
}

@(test)
test_chunk_single_block_has_six_faces :: proc(t: ^testing.T) {
	reg := test_chunk_registry()
	defer destroy_registry(&reg)

	chunk: Chunk_Section
	testing.expect(t, chunk_set(&chunk, 4, 5, 6, 1), "block should fit in section")
	faces := build_section_faces(&chunk, &reg)
	defer delete(faces)

	testing.expect_value(t, len(faces), 6)
}

@(test)
test_chunk_two_adjacent_blocks_have_ten_faces :: proc(t: ^testing.T) {
	reg := test_chunk_registry()
	defer destroy_registry(&reg)

	chunk: Chunk_Section
	testing.expect(t, chunk_set(&chunk, 4, 5, 6, 1), "first block should fit")
	testing.expect(t, chunk_set(&chunk, 5, 5, 6, 1), "second block should fit")
	faces := build_section_faces(&chunk, &reg)
	defer delete(faces)

	testing.expect_value(t, len(faces), 10)
}

@(test)
test_chunk_full_solid_section_has_1536_faces :: proc(t: ^testing.T) {
	reg := test_chunk_registry()
	defer destroy_registry(&reg)

	chunk: Chunk_Section
	for y in 0..<CHUNK_SIZE {
		for z in 0..<CHUNK_SIZE {
			for x in 0..<CHUNK_SIZE {
				chunk_set(&chunk, x, y, z, 1)
			}
		}
	}

	faces := build_section_faces(&chunk, &reg)
	defer delete(faces)

	testing.expect_value(t, len(faces), 1536)
}
