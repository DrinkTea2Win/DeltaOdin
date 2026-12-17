package render

import "core:testing"
import core "../core"

test_mesh_registry :: proc() -> (reg: core.Registry) {
	sample := `[{"id":1,"name":"stone","solid":true,"texture_tile":0},{"id":2,"name":"dirt","solid":true,"texture_tile":1},{"id":3,"name":"grass","solid":true,"texture_tile":2}]`
	reg, _ = core.load_registry_from_bytes(transmute([]byte)sample)
	return
}

mesh_uvs_are_in_unit_range :: proc(t: ^testing.T, mesh: Mesh) {
	for vertex in mesh.vertices {
		testing.expect(t, vertex.uv[0] >= 0 && vertex.uv[0] <= 1, "U coordinate must be in [0, 1]")
		testing.expect(t, vertex.uv[1] >= 0 && vertex.uv[1] <= 1, "V coordinate must be in [0, 1]")
	}
}

@(test)
test_mesh_one_face_generates_four_vertices_and_six_indices :: proc(t: ^testing.T) {
	reg := test_mesh_registry()
	defer core.destroy_registry(&reg)

	faces := [?]core.Face_Quad{
		{x = 2, y = 3, z = 4, dir = .Pos_Y, block_id = 1},
	}
	mesh := build_mesh_from_faces(faces[:], &reg, 3)
	defer destroy_mesh(&mesh)

	testing.expect_value(t, len(mesh.vertices), 4)
	testing.expect_value(t, len(mesh.indices), 6)
	mesh_uvs_are_in_unit_range(t, mesh)
}

@(test)
test_mesh_four_cube_generates_expected_buffer_sizes :: proc(t: ^testing.T) {
	reg := test_mesh_registry()
	defer core.destroy_registry(&reg)

	chunk: core.Chunk_Section
	for y in 0..<4 {
		id: u16
		switch y {
		case 0, 1: id = 1
		case 2: id = 2
		case 3: id = 3
		}
		for z in 0..<4 {
			for x in 0..<4 {
				core.chunk_set(&chunk, x, y, z, id)
			}
		}
	}

	faces := core.build_section_faces(&chunk, &reg)
	defer delete(faces)

	testing.expect_value(t, len(faces), 96)

	mesh := build_mesh_from_faces(faces[:], &reg, 3)
	defer destroy_mesh(&mesh)

	testing.expect_value(t, len(mesh.vertices), 384)
	testing.expect_value(t, len(mesh.indices), 576)
	mesh_uvs_are_in_unit_range(t, mesh)
}
