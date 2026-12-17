package core

import "core:encoding/json"
import "core:os"

Block_Def :: struct {
	id:           u16    `json:"id"`,
	name:         string `json:"name"`,
	solid:        bool   `json:"solid"`,
	texture_tile: int    `json:"texture_tile"`,
}

Registry :: struct {
	blocks:  []Block_Def,
	by_id:   map[u16]int,
	by_name: map[string]int,
}

load_registry_from_bytes :: proc(data: []byte, allocator := context.allocator) -> (reg: Registry, ok: bool) {
	blocks: []Block_Def
	if json.unmarshal(data, &blocks, allocator = allocator) != nil {
		return reg, false
	}
	if len(blocks) == 0 {
		return reg, false
	}

	reg.blocks = blocks
	reg.by_id = make(map[u16]int, len(blocks), allocator)
	reg.by_name = make(map[string]int, len(blocks), allocator)

	for b, idx in blocks {
		if b.id in reg.by_id {
			destroy_registry(&reg)
			return {}, false
		}
		if b.name in reg.by_name {
			destroy_registry(&reg)
			return {}, false
		}
		reg.by_id[b.id] = idx
		reg.by_name[b.name] = idx
	}

	return reg, true
}

load_registry :: proc(path: string, allocator := context.allocator) -> (reg: Registry, ok: bool) {
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil {
		return reg, false
	}
	return load_registry_from_bytes(data, allocator)
}

find_block_by_id :: proc(reg: ^Registry, id: u16) -> (b: Block_Def, found: bool) {
	idx, ok := reg.by_id[id]
	if !ok do return b, false
	return reg.blocks[idx], true
}

find_block_by_name :: proc(reg: ^Registry, name: string) -> (b: Block_Def, found: bool) {
	idx, ok := reg.by_name[name]
	if !ok do return b, false
	return reg.blocks[idx], true
}

destroy_registry :: proc(reg: ^Registry) {
	for b in reg.blocks {
		delete(b.name)
	}
	delete(reg.blocks)
	delete(reg.by_id)
	delete(reg.by_name)
}
