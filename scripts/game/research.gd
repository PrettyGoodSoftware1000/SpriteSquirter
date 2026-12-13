class_name Research
extends RefCounted
## What the village can research, and where: at a Blacksmith ("smith") or
## at a Wizardry tower ("wizard") or at a Necromancer tower ("necro") or at
## a Lumber mill ("mill");
## click the building for its menu. Each
## building researches one thing at a time; it is paid for up front and
## takes `seconds` while such a building stands. An item with `needs`
## waits until that one is done (the tool tiers go 1, 2, 3).
## The effects live where they apply: PlayerVillage (gathering rates,
## wheelbarrows, archers), Villager (sword damage) and PlayMode (Overcast).
##
## The costs, times and tooltips below are only the built-in ones: the
## balancing files (balancing_buildings.txt, balancing_spells.txt) set
## "research_<id>_<resource>" (lumber, stone, food, bones or animus),
## "research_<id>_seconds" and "research_<id>_tooltip". A tooltip can use
## {bonus}, {after}, {resource} (the tool tiers) and {boost} (Bloodier
## Sacrifice); see describe().

const ITEMS := [
	{"id": "swords", "place": "smith", "name": "Sharper swords", "seconds": 300.0, "cost": {"lumber": 30, "stone": 60},
		"desc": "Warriors do {bonus}% more damage"},
	{"id": "wheelbarrows", "place": "smith", "name": "Wheelbarrows", "seconds": 120.0, "cost": {"lumber": 60, "stone": 20},
		"desc": "Workers carry three times as much home"},
	{"id": "pitchforks_1", "place": "smith", "name": "Pitchforks I", "seconds": 60.0, "cost": {"lumber": 15, "stone": 5},
		"desc": "+{bonus}% of base {resource} gathering speed ({after}% of base after this tier)"},
	{"id": "pitchforks_2", "place": "smith", "name": "Pitchforks II", "seconds": 80.0, "cost": {"lumber": 25, "stone": 10}, "needs": "pitchforks_1",
		"desc": "+{bonus}% of base {resource} gathering speed ({after}% of base after this tier)"},
	{"id": "pitchforks_3", "place": "smith", "name": "Pitchforks III", "seconds": 100.0, "cost": {"lumber": 35, "stone": 15}, "needs": "pitchforks_2",
		"desc": "+{bonus}% of base {resource} gathering speed ({after}% of base after this tier)"},
	{"id": "picks_1", "place": "smith", "name": "Mining picks I", "seconds": 60.0, "cost": {"lumber": 10, "stone": 10},
		"desc": "+{bonus}% of base {resource} gathering speed ({after}% of base after this tier)"},
	{"id": "picks_2", "place": "smith", "name": "Mining picks II", "seconds": 80.0, "cost": {"lumber": 15, "stone": 20}, "needs": "picks_1",
		"desc": "+{bonus}% of base {resource} gathering speed ({after}% of base after this tier)"},
	{"id": "picks_3", "place": "smith", "name": "Mining picks III", "seconds": 100.0, "cost": {"lumber": 20, "stone": 30}, "needs": "picks_2",
		"desc": "+{bonus}% of base {resource} gathering speed ({after}% of base after this tier)"},
	{"id": "axes_1", "place": "smith", "name": "Axes I", "seconds": 60.0, "cost": {"lumber": 10, "stone": 10},
		"desc": "+{bonus}% of base {resource} gathering speed ({after}% of base after this tier)"},
	{"id": "axes_2", "place": "smith", "name": "Axes II", "seconds": 80.0, "cost": {"lumber": 15, "stone": 20}, "needs": "axes_1",
		"desc": "+{bonus}% of base {resource} gathering speed ({after}% of base after this tier)"},
	{"id": "axes_3", "place": "smith", "name": "Axes III", "seconds": 100.0, "cost": {"lumber": 20, "stone": 30}, "needs": "axes_2",
		"desc": "+{bonus}% of base {resource} gathering speed ({after}% of base after this tier)"},
	{"id": "overcast", "place": "wizard", "name": "Overcast", "seconds": 60.0, "cost": {"animus": 10},
		"desc": "Cast a spell once while it cools down, for twice the magicko"},
	{"id": "fancy_arrows", "place": "mill", "name": "The Fancy Arrows", "seconds": 120.0, "cost": {"lumber": 60, "stone": 20},
		"desc": "Archers' and Fey Archers' arrows do {bonus}% more damage"},
	{"id": "blood_x3", "place": "necro", "name": "Bloodier Sacrifice", "seconds": 60.0, "cost": {"animus": 10},
		"desc": "Blood Sacrifice makes magicko come in {boost} times as fast"},
]
## Which research speeds up which resource (in tiers: "<name>_1", "_2", "_3").
const TOOLS := {"food": "pitchforks", "stone": "picks", "lumber": "axes"}
const TIERS := 3


## The resources a research cost can be in.
const RESOURCES := ["lumber", "stone", "food", "bones", "animus"]


## The built-in numbers for Balance: "research_<id>_<resource>" and
## "research_<id>_seconds" for every item.
static func balance_defaults() -> Dictionary:
	var all := {}
	for item: Dictionary in ITEMS:
		all["research_%s_seconds" % item.id] = float(item.seconds)
		for res: String in item.cost:
			all["research_%s_%s" % [item.id, res]] = float(item.cost[res])
	return all


## The built-in tooltips for Balance: "research_<id>_tooltip".
static func text_defaults() -> Dictionary:
	var all := {}
	for item: Dictionary in ITEMS:
		all["research_%s_tooltip" % item.id] = item.desc
	return all


## Every item as the balancing files have it (see find()).
static func items() -> Array[Dictionary]:
	var all: Array[Dictionary] = []
	for item: Dictionary in ITEMS:
		all.append(find(item.id))
	return all


## What the menu says an item does: its tooltip from the balancing files,
## with the numbers filled in. A gathering tool's tier says how much it
## adds to the base gathering speed ({bonus}), and where that leaves it
## ({after}).
static func describe(item: Dictionary) -> String:
	var id: String = item.id
	var fill := {}
	for kind: String in TOOLS:
		if id.begins_with(TOOLS[kind] + "_"):
			var tier := int(id.get_slice("_", 1))
			var bonus := Balance.num("tool_tier_bonus") * 100.0
			fill = {"bonus": _pct(bonus), "after": _pct(100.0 + bonus * tier), "resource": kind}
	if id == "swords":
		fill = {"bonus": _pct((Balance.num("sharper_swords_bonus") - 1.0) * 100.0)}
	if id == "fancy_arrows":
		fill = {"bonus": _pct((Balance.num("fancy_arrows_damage") - 1.0) * 100.0)}
	if id == "blood_x3":
		fill = {"boost": _pct(Balance.num("blood_sacrifice_upgraded_boost"))}
	var text := Balance.text("research_%s_tooltip" % id)
	if text == "":
		text = str(item.get("desc", ""))
	return text.format(fill)


static func _pct(value: float) -> String:
	var text := "%.1f" % value
	return text.trim_suffix(".0")


## Item `id` with its cost and time from the balancing files
## ("research_<id>_<resource>", "research_<id>_seconds"); a resource set to
## 0 is left out of the cost. {} if there is no such item.
static func find(id: String) -> Dictionary:
	for item: Dictionary in ITEMS:
		if item.id == id:
			var found := item.duplicate(true)
			found.seconds = Balance.num("research_%s_seconds" % id)
			var cost := {}
			for res: String in RESOURCES:
				var amount := roundi(Balance.num("research_%s_%s" % [id, res]))
				if amount > 0:
					cost[res] = amount
			found.cost = cost
			return found
	return {}
