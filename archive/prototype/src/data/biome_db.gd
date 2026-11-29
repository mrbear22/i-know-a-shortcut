class_name BiomeDB extends RefCounted
## Biome parameters consumed by MapGen/MapBuilder. A new biome = a new entry
## (+ new decor builders in Decor.gd if it needs new props).

const DEFS := {
	"jungle": {
		"name": "Тропічні джунглі",
		"grid": 120,            # cells per side
		"cell": 2.0,            # metres per cell -> 240 m map
		"water_level": 0.0,
		"hill_amp": 4.5,
		"rim_height": 16.0,
		"plateau_height": 9.0,
		"ponds": [2, 3],
		"monkey_groves": [2, 3],
		"cass_territories": [1, 2],
		"croc_count": [3, 4],
		"monkeys_per_grove": [4, 6],
		"colors": {
			"grass": Color("5e9a3a"), "grass2": Color("79b143"), "dark": Color("3f7a33"),
			"dirt": Color("c48a52"), "sand": Color("dcc28a"), "rock": Color("9a8a78"),
			"stone": Color("8f8a7a"), "mud": Color("6d5a3e"),
		},
		# decor type -> relative weight in "normal" and "thicket" zones
		"decor_normal": {"tree_big": 2.0, "palm": 1.2, "tree_small": 1.5, "bush": 3.0, "fern": 4.0, "flower": 1.2, "rock": 0.6, "log": 0.25},
		"decor_thicket": {"tree_big": 3.0, "palm": 0.6, "tree_small": 2.5, "bush": 5.0, "fern": 5.0, "flower": 0.5, "rock": 0.3, "log": 0.4},
		"decor_clearing": {"fern": 1.0, "flower": 2.0, "rock": 0.4, "bush": 0.6},
	},
}
