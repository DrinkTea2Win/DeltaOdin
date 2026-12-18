package platform

import "base:runtime"
import core "../core"

@(export)
odineyes_demo_face_count :: proc "c" () -> i32 {
	context = runtime.default_context()
	blocks := [?]core.Block_Def{
		{id = 1, name = "stone", solid = true, texture_tile = 0},
		{id = 2, name = "dirt", solid = true, texture_tile = 1},
		{id = 3, name = "grass", solid = true, texture_tile = 2},
	}
	reg := core.Registry{blocks = blocks[:]}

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
	return i32(len(faces))
}
