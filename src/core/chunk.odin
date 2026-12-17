package core

CHUNK_SIZE :: 16
CHUNK_VOLUME :: CHUNK_SIZE * CHUNK_SIZE * CHUNK_SIZE

Chunk_Section :: struct {
	blocks: [CHUNK_VOLUME]u16,
}

chunk_index :: proc(x, y, z: int) -> int {
	return y * CHUNK_SIZE * CHUNK_SIZE + z * CHUNK_SIZE + x
}

chunk_get :: proc(c: ^Chunk_Section, x, y, z: int) -> u16 {
	if x < 0 || x >= CHUNK_SIZE ||
	   y < 0 || y >= CHUNK_SIZE ||
	   z < 0 || z >= CHUNK_SIZE {
		return 0
	}
	return c.blocks[chunk_index(x, y, z)]
}

chunk_set :: proc(c: ^Chunk_Section, x, y, z: int, id: u16) -> bool {
	if x < 0 || x >= CHUNK_SIZE ||
	   y < 0 || y >= CHUNK_SIZE ||
	   z < 0 || z >= CHUNK_SIZE {
		return false
	}
	c.blocks[chunk_index(x, y, z)] = id
	return true
}

Face_Dir :: enum {
	Neg_X,
	Pos_X,
	Neg_Y,
	Pos_Y,
	Neg_Z,
	Pos_Z,
}

Face_Quad :: struct {
	x, y, z: u8,
	dir: Face_Dir,
	block_id: u16,
}

build_section_faces :: proc(
	c: ^Chunk_Section,
	reg: ^Registry,
	allocator := context.allocator,
) -> [dynamic]Face_Quad {
	faces := make([dynamic]Face_Quad, 0, allocator)

	directions := [?]Face_Dir{
		.Neg_X, .Pos_X, .Neg_Y, .Pos_Y, .Neg_Z, .Pos_Z,
	}

	for y in 0..<CHUNK_SIZE {
		for z in 0..<CHUNK_SIZE {
			for x in 0..<CHUNK_SIZE {
				id := chunk_get(c, x, y, z)
				if id == 0 do continue

				_, block_found := find_block_by_id(reg, id)
				if !block_found do continue

				for dir in directions {
					nx, ny, nz := x, y, z
					switch dir {
					case .Neg_X: nx -= 1
					case .Pos_X: nx += 1
					case .Neg_Y: ny -= 1
					case .Pos_Y: ny += 1
					case .Neg_Z: nz -= 1
					case .Pos_Z: nz += 1
					}

					visible := true
					if nx >= 0 && nx < CHUNK_SIZE &&
					   ny >= 0 && ny < CHUNK_SIZE &&
					   nz >= 0 && nz < CHUNK_SIZE {
						neighbor_id := chunk_get(c, nx, ny, nz)
						if neighbor_id != 0 {
							neighbor, neighbor_found := find_block_by_id(reg, neighbor_id)
							if neighbor_found && neighbor.solid {
								visible = false
							}
						}
					}

					if visible {
						append(&faces, Face_Quad{
							x = u8(x),
							y = u8(y),
							z = u8(z),
							dir = dir,
							block_id = id,
						})
					}
				}
			}
		}
	}

	return faces
}
