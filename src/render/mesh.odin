package render

import core "../core"

Vertex :: struct {
	pos:    [3]f32,
	uv:     [2]f32,
	normal: [3]f32,
}

Mesh :: struct {
	vertices: [dynamic]Vertex,
	indices:  [dynamic]u32,
}

Face_Geometry :: struct {
	positions: [4][3]f32,
	normal:    [3]f32,
}

face_geometry :: proc(face: core.Face_Quad) -> Face_Geometry {
	x, y, z := f32(face.x), f32(face.y), f32(face.z)
	x1, y1, z1 := x + 1, y + 1, z + 1

	switch face.dir {
	case .Neg_X:
		return Face_Geometry{
			positions = {
				{x, y, z},
				{x, y, z1},
				{x, y1, z1},
				{x, y1, z},
			},
			normal = {-1, 0, 0},
		}
	case .Pos_X:
		return Face_Geometry{
			positions = {
				{x1, y, z1},
				{x1, y, z},
				{x1, y1, z},
				{x1, y1, z1},
			},
			normal = {1, 0, 0},
		}
	case .Neg_Y:
		return Face_Geometry{
			positions = {
				{x, y, z1},
				{x, y, z},
				{x1, y, z},
				{x1, y, z1},
			},
			normal = {0, -1, 0},
		}
	case .Pos_Y:
		return Face_Geometry{
			positions = {
				{x, y1, z},
				{x, y1, z1},
				{x1, y1, z1},
				{x1, y1, z},
			},
			normal = {0, 1, 0},
		}
	case .Neg_Z:
		return Face_Geometry{
			positions = {
				{x1, y, z},
				{x, y, z},
				{x, y1, z},
				{x1, y1, z},
			},
			normal = {0, 0, -1},
		}
	case .Pos_Z:
		return Face_Geometry{
			positions = {
				{x, y, z1},
				{x1, y, z1},
				{x1, y1, z1},
				{x, y1, z1},
			},
			normal = {0, 0, 1},
		}
	}

	return {}
}

build_mesh_from_faces :: proc(
	faces: []core.Face_Quad,
	reg: ^core.Registry,
	tile_count: int,
	allocator := context.allocator,
) -> Mesh {
	mesh := Mesh{
		vertices = make([dynamic]Vertex, 0, allocator),
		indices = make([dynamic]u32, 0, allocator),
	}

	if tile_count <= 0 do return mesh

	for face in faces {
		block, found := core.find_block_by_id(reg, face.block_id)
		if !found do continue
		if block.texture_tile < 0 || block.texture_tile >= tile_count do continue

		geometry := face_geometry(face)
		u0 := f32(block.texture_tile) / f32(tile_count)
		u1 := f32(block.texture_tile + 1) / f32(tile_count)
		uvs := [4][2]f32{
			{u0, 0},
			{u1, 0},
			{u1, 1},
			{u0, 1},
		}

		base := u32(len(mesh.vertices))
		for i in 0..<4 {
			append(&mesh.vertices, Vertex{
				pos = geometry.positions[i],
				uv = uvs[i],
				normal = geometry.normal,
			})
		}

		append(&mesh.indices, base)
		append(&mesh.indices, base + 1)
		append(&mesh.indices, base + 2)
		append(&mesh.indices, base)
		append(&mesh.indices, base + 2)
		append(&mesh.indices, base + 3)
	}

	return mesh
}

destroy_mesh :: proc(mesh: ^Mesh) {
	delete(mesh.vertices)
	delete(mesh.indices)
}
