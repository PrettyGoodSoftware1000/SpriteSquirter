class_name BuffBook
extends RefCounted
## Creature buffs: researched at the Shrines (the Singing rocks) like the
## spells, then cast from the buff bar over the creature's health bar.
## A buff lasts Balance "buff_seconds_<id>", costs "buff_cost_<id>" animus,
## cannot be cast while it is on, and after it wears off waits
## "buff_cooldown_<id>" seconds before it can be cast again (one cooldown
## for the village, however many Shrines it has). The first buff costs
## "buff_research_first" animus to research and each one after
## "buff_research_step" more; each takes "buff_research_seconds".
## The effects live in Creature (start_buff(), buff_on()).
##
## A "toggle" buff (Flag Bearer) is on until it is clicked off: raising it
## costs "buff_cost_<id>" animus every time, and keeping it up costs
## "buff_upkeep_<id>" animus every "buff_upkeep_seconds_<id>" (PlayMode).
##
## The tooltips below are only the built-in ones: balancing_buildings.txt
## sets "buff_<id>_tooltip" (see hint()).

const BUFFS := [
	{"id": "growth", "name": "Creature Growth",
		"hint": "Your creature grows {faster}% faster for {minutes} minutes, shedding yellow sparkles."},
	{"id": "aura", "name": "Flaming Aura",
		"hint": "Flames fall from your creature for {seconds} seconds, burning every enemy within {radius} metres."},
	{"id": "hasty", "name": "Hasty",
		"hint": "Your creature moves at {speed}% of its speed for {seconds} seconds, wind streaming off it."},
	{"id": "storm_shield", "name": "Storm Shield",
		"hint": "For {seconds} seconds arrows and other blows from afar do your creature {share}% of the harm; little white trails swirl round it."},
	{"id": "flag", "name": "Flag Bearer", "toggle": true,
		"hint": "Your fighters march on the nearest gooblin cave, fighting every gooblin and gooblin building on the way. {cost} animus to raise the flag, then {upkeep} every {upkeep_minutes} minutes; click again to lower it."},
]
## How many buttons the buff bar has room for.
const SLOTS := 5


static func find(id: String) -> Dictionary:
	for buff in BUFFS:
		if buff.id == id:
			return buff
	return {}


## The built-in tooltips for Balance: "buff_<id>_tooltip".
static func text_defaults() -> Dictionary:
	var all := {}
	for buff: Dictionary in BUFFS:
		all["buff_%s_tooltip" % buff.id] = buff.hint
	return all


## What buff `id` does, as the balancing files have it, with its numbers
## filled in: {seconds}, {minutes}, {cost}, and Growth's {faster}, Flaming
## Aura's {radius} and {damage}, Hasty's {speed}, Storm Shield's {share},
## Flag Bearer's {upkeep} and {upkeep_minutes}.
static func hint(id: String) -> String:
	var text := Balance.text("buff_%s_tooltip" % id)
	if text == "":
		text = str(find(id).get("hint", ""))
	return text.format({
		"seconds": _n(seconds(id)), "minutes": _n(seconds(id) / 60.0), "cost": _n(cost(id)),
		"faster": _n(Balance.num("growth_buff_speed") * 100.0),
		"radius": _n(Balance.num("aura_radius")), "damage": _n(Balance.num("aura_damage")),
		"speed": _n(Balance.num("hasty_speed") * 100.0),
		"share": _n(Balance.num("storm_shield_ranged_share") * 100.0),
		"upkeep": _n(Balance.num("buff_upkeep_" + id)), "upkeep_minutes": _n(Balance.num("buff_upkeep_seconds_" + id) / 60.0),
	})


## A number for a tooltip: "2", "2.5" (no ".0").
static func _n(value: float) -> String:
	return ("%.1f" % value).trim_suffix(".0")


static func index_of(id: String) -> int:
	for k in BUFFS.size():
		if BUFFS[k].id == id:
			return k
	return -1


## True for a buff that stays on until it is turned off (see the top).
static func is_toggle(id: String) -> bool:
	return bool(find(id).get("toggle", false))


static func cost(id: String) -> int:
	return roundi(Balance.num("buff_cost_" + id))


static func seconds(id: String) -> float:
	return Balance.num("buff_seconds_" + id)


static func cooldown(id: String) -> float:
	return Balance.num("buff_cooldown_" + id)


## What the next buff costs to research, with `known` already researched
## (or being researched).
static func research_cost(known: int) -> Dictionary:
	return {"animus": roundi(Balance.num("buff_research_first") + Balance.num("buff_research_step") * known)}
