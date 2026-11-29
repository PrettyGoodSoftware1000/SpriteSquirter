class_name TalentBook
extends RefCounted
## The creatures' talents (0.67). A creature gets a talent point for every
## tenth of its growth (Creature.talent_points()), and spends Balance
## "talent_cost" of them to unlock one of its kind's talents in the
## Creature menu (the paw by the spell bar). The effects live in Creature
## (and Villager, for the Treants):
##
##   Forest Fraternity (squirrel)  hurt, it calls the nearest trees to life
##                                 as Treants that go for whatever hurt it
##                                 (no more often than
##                                 "fraternity_seconds")
##   Demon Eye (raven)             it learns at once any spell it sees cast
##                                 near it ("demon_eye_range"), even an
##                                 enemy's
##   Shell Shock (tortoise)        every "shell_shock_damage" of blows on its
##                                 shell, it lets go chain lightning at the
##                                 nearest enemy (the count starts again
##                                 each time it comes out)

const TALENTS := [
	{"id": "forest_fraternity", "kind": "squirrel", "name": "Forest Fraternity",
		"desc": "When it is hurt (at most every 2 minutes), the nearest trees come alive as Treants and rush to fight whatever hurt it."},
	{"id": "demon_eye", "kind": "raven", "name": "Demon Eye",
		"desc": "It learns at once any spell it sees cast near it, even by its enemies."},
	{"id": "shell_shock", "kind": "tortoise", "name": "Shell Shock",
		"desc": "For every 1000 damage that lands on its shell while it hides, it lets go chain lightning at the nearest enemy."},
]


static func find(id: String) -> Dictionary:
	for talent in TALENTS:
		if talent.id == id:
			return talent
	return {}


## The talents creatures of `kind` can have.
static func for_kind(kind: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for talent: Dictionary in TALENTS:
		if talent.kind == kind:
			out.append(talent)
	return out


## Talent points a talent costs.
static func cost(_id: String) -> int:
	return maxi(1, roundi(Balance.num("talent_cost")))
