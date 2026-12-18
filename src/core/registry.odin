package core

Block_Def :: struct {
	id:           u16    `json:"id"`,
	name:         string `json:"name"`,
	solid:        bool   `json:"solid"`,
	texture_tile: int    `json:"texture_tile"`,
}

Registry :: struct {
	blocks: []Block_Def,
}

find_block_by_id :: proc(reg: ^Registry, id: u16) -> (b: Block_Def, found: bool) {
	for block in reg.blocks {
		if block.id == id do return block, true
	}
	return b, false
}

find_block_by_name :: proc(reg: ^Registry, name: string) -> (b: Block_Def, found: bool) {
	for block in reg.blocks {
		if block.name == name do return block, true
	}
	return b, false
}

destroy_registry :: proc(reg: ^Registry) {
	for b in reg.blocks {
		delete(b.name)
	}
	delete(reg.blocks)
}
