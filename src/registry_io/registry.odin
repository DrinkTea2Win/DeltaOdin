package registry_io

import "core:encoding/json"
import "core:os"
import core "../core"

load_registry_from_bytes :: proc(data: []byte, allocator := context.allocator) -> (reg: core.Registry, ok: bool) {
	blocks: []core.Block_Def
	if json.unmarshal(data, &blocks, allocator = allocator) != nil {
		return reg, false
	}
	if len(blocks) == 0 {
		return reg, false
	}
	for i in 0..<len(blocks) {
		for j in 0..<i {
			if blocks[i].id == blocks[j].id || blocks[i].name == blocks[j].name {
				reg.blocks = blocks
				core.destroy_registry(&reg)
				return {}, false
			}
		}
	}
	reg.blocks = blocks
	return reg, true
}

load_registry :: proc(path: string, allocator := context.allocator) -> (reg: core.Registry, ok: bool) {
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil do return reg, false
	return load_registry_from_bytes(data, allocator)
}
