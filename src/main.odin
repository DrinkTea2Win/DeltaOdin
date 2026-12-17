package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import core "core"

Profile :: struct {
	name:       string   `json:"name"`,
	atlas_path: string   `json:"atlas"`,
	mods:       []string `json:"mods"`,
}

main :: proc() {
	profile_data, p_err := os.read_entire_file("data/profile.json", context.temp_allocator)
	if p_err != nil {
		fmt.eprintln("error: failed to read data/profile.json")
		os.exit(1)
	}
	profile: Profile
	if json.unmarshal(profile_data, &profile, allocator = context.temp_allocator) != nil {
		fmt.eprintln("error: failed to parse data/profile.json")
		os.exit(1)
	}

	reg, r_ok := core.load_registry("data/blocks.json")
	if !r_ok {
		fmt.eprintln("error: failed to load data/blocks.json")
		os.exit(1)
	}
	defer core.destroy_registry(&reg)

	fmt.printfln("DeltaOdin | profile=%s | atlas=%s | mods=%d", profile.name, profile.atlas_path, len(profile.mods))
	fmt.printfln("Loaded %d blocks:", len(reg.blocks))
	for b in reg.blocks {
		fmt.printfln("  [%d] %s (solid=%v, tile=%d)", b.id, b.name, b.solid, b.texture_tile)
	}
}
