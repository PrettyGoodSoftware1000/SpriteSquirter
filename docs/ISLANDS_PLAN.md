# Islands plan: stacked islands, mini islands to land on, bridges

The owner's request (0.78): build maps from empty sky with a Place island
tool, place more islands higher or lower than the first (even hanging over
another), place mini islands anywhere, and join islands with large, wide
bridges no steeper than 45 degrees. The owner's answers:

- Islands may be **stacked or overlapping**: one can hang over another.
- **Everyone walks the bridges**: villagers, gooblins and walking creatures.
- A new map starts **blank**; a random island is optional.
- Mini islands have a **plain grass top**; the user adds trees, rocks and so on.
- A creature like the raven may fly up to a mini island and walk on it.
- The look of island undersides follows the owner's concept art (layered
  rock, roots, stalactites, a few long points).

## Stage 1 (0.78): done

- New editor maps are empty sky (`Terrain.generate_blank()`); "Random island"
  beside the new-map buttons gives the old start.
- **Place island** (`EditorMode.Tool.ISLAND`, `Terrain.stamp_island()`): an
  island like a random one (no rivers), diameter typed or Ctrl + wheel,
  default a small island's (174 m), with Generate hills / trees / rocks
  checkboxes (`WorldPopulator.populate_island()`). In stage 1 every island
  is put down at the standard level (its rim about 2.4 m), into the one
  heightmap; land already there stays.
- **Island undersides** (`IslandRock`): one under every separate piece of
  land (`Terrain._build_underside()` groups the land's edge into pieces),
  drawn with `Art.nature("underside")` (the cliff rock with a soft light of
  its own).
- **Place mini island** (`EditorMode.Tool.MINI`, `SkyIsland`): diameter
  (Ctrl + wheel or typed), height (typed, or Shift + drag, put down on
  letting go), a ghost to place it. Trees and rocks planted on one are
  `sky_trees` / `sky_rocks`: ghosts (nobody fells or burns them) until
  stage 2. Maps keep `sky_islands`, `sky_trees`, `sky_rocks` (MapData);
  saved games too. Random worlds' decorative islands are SkyIslands now.

## Stage 2 (0.79): done

- **Grounds.** `Ground` (`world/ground.gd`) is what every ground answers:
  heights, normals, water, land, a ray. The base `Terrain` is one; an
  island at another height is an *upper ground*: a `Terrain` of its own
  over the same map square, lifted to its `base_level` (`Game.add_ground()`;
  islands at the same height share one). Its heights and water are kept
  relative to its level, so it is built exactly like the base (chunks,
  skirt, underside, falls); every query and brush takes world heights. It
  has its own copies of the ground, grass and water materials
  (`Art.ground_copy()`, shaders' `base_level`), collision only where it has
  land (per chunk), and its own `PathGrid` (`Game.path_grid(ground)`).
  Grass is only drawn on chunks with land (every ground).
- **Mini islands** (`SkyIsland`) are Grounds too, for flyers.
- **Finding the ground.** `Game.ground_at(p)`: the ground whose surface is
  highest at p while no more than `GROUND_REACH` (2.5 m) above it; units ask
  the ground under their feet (`Villager._ground()`, `Creature._ground()`),
  falling and thrown things land on whatever is under them.
  `Game.terrain_at()` passes mini islands over; `Game.top_ground_at()` is
  the highest (the camera, bats). `Game.pick_ground()` picks the nearest
  land on any ground and says which (`Game.picked_ground`).
- **Editor.** Place island has a Height once there is land (typed, or
  Shift + drag, put down on letting go); its outline shows at that height
  with a fainter one on the land below, red if it would come within
  `EditorMode.MIN_ISLAND_GAP` (8 m) of land above or below. Every tool
  works on the ground under the pointer. Undo covers all grounds.
- **Maps and saved games** keep `grounds` (each an upper ground's
  `export_map()` with its `base_level`) and the height of every tree, rock,
  cave and start (`start_heights`); older maps load as before.
- **The raven** flies between grounds: over open sky (inside the map
  square) at its height, climbing over higher islands, landing on the
  ground of the place it was sent (an upper island or a mini island), and
  turning back to where it took off if tired over open sky.
- Without bridges, walkers (villagers, gooblins, walking creatures) stay on
  their own ground: a village founded up there lives up there.

## Stage 2 plan (as it was)

The game reads ground height in one heightmap (`Terrain.get_height(x, z)`,
about 90 call sites in 26 files) and finds ways on one 2D grid (`PathGrid`).
An island over another island cannot live in one heightmap. The plan:

1. **Grounds.** Keep the Terrain as the base ground and add *upper
   grounds*: each stacked island is its own `Ground` (a heightmap patch with
   its own origin, size, `island` mask, water, chunks, collision and
   underside), built with the same code as the Terrain (factor the shared
   parts out of terrain.gd). A mini island becomes a small Ground too, so
   it is walkable like any other.
2. **Height queries by level.** `Game.ground_height(x, z, near_y)` returns
   the surface under a point nearest below `near_y` (or the highest, for a
   point dropped from the sky). Units keep `ground` (the Ground they stand
   on) and ask it directly; only things changing level (bridges, falling,
   flying creatures landing) look up a new one. The ~90 `get_height` calls
   move to the unit's own ground, file by file, with the base Terrain as
   the default, so nothing changes until a second level exists.
3. **Paths across levels.** `PathGrid` gets one grid per Ground; bridges
   (stage 3) are links between grids. `find()` searches the grids with the
   links as edges (A* over cells plus link costs).
4. **Editor.** Place island for the second and later islands: a ghost
   outline of the island at its height (typed, or Shift + drag, as mini
   islands are now); the island is generated on letting go. An island whose
   outline overlaps land below at a different height becomes an upper
   Ground. Brushes work on the Ground under the cursor (picked by ray).
5. **Light and shade.** An upper island casts its shadow on the land below
   (it already does: it is a mesh). Rain, fire and grass use the Ground
   they fall on.
6. **Flying creatures** (the raven) can land on any Ground whose surface is
   under them: `RavenGiant._land()` looks the ground up instead of reading
   the Terrain. Walking creatures reach upper Grounds by bridges.
7. **Saving.** Maps and saved games keep a list of Grounds (each like
   today's terrain export), the base one first.

## Stage 3 (0.80): bridges, done

The owner's answers: bridges are **free and made only in the map editor**
for now; **everything that walks crosses them**; villagers **cannot get from
island to island without one**.

- **The bridge** (`IslandBridge`, `world/island_bridge.gd`): a wide plank
  deck on three beams, posts along both sides and two rope rails, between
  two points on land (two islands, or two places on one). It is a `Ground`:
  its deck height along it (a straight line with a little sag, less on a
  steep one so no part is over 45 degrees), `has_land` / `is_inside` over its
  width, never "steep", a ray for picking. `Game.bridges`; group
  `island_bridges` (the treehouse `RopeBridge`s keep the group `bridges`).
- **Standing on it.** `Game.ground_at()` counts bridges (`terrain_at()` and
  `top_ground_at()` do not): on its deck the deck is the ground, even where
  an island's sloping edge is up to `Game.BRIDGE_OVER` (3 m) above it, at
  its ends. Walkers look up the ground a step ahead (`Villager._ground_at()`,
  `Creature._ground_near()`), so they step on and off a bridge's ends; off
  an end onto a rock slope is allowed if the step itself is not too steep.
  Walking speed follows its slope as on the ground.
- **Ways across** (`Routes`, `world/routes.gd`; `Game.find_path()`): on one
  island the PathGrid's way as before; when the goal is on another ground,
  or cannot be reached on this one, the shortest way through the bridges'
  ends (Dijkstra; the PathGrid's ways between ends are kept for 15 s, and
  forgotten when a bridge comes or goes). Villagers, gooblins (who swim),
  creatures and the balrog all use it. Without bridges it is exactly the
  old way-finding. A goal whose height says nothing (not on the ground found
  there) is taken to be on the walker's own island.
- **Editor**: the **Bridge** tool: press on land, drag to land, let go.
  Width 4-16 m (8 at first), typed or Ctrl + wheel. Refused (outline red,
  and a message) if steeper than 45 degrees, shorter than 6 m, or an end
  is off the land or on a rock slope. Trees and rocks where the deck is
  near the ground are cleared. Right-click removes one. Undo covers it.
- **Saved** in maps and saved games as `bridges`: `{a, b, width}` each.
- In play, a building cannot go on a bridge; the pointer can send a unit
  onto one.
- PathGrid fix: each ground's grid now only walls off the buildings on that
  ground (it took every building on every ground before).
- Not yet: burning, breaking or repairing bridges, or villagers building
  them (the owner may want that later).
- **Gooblins on other islands** (0.81, the owner: gooblins cross bridges to
  higher or lower islands). A gooblin cave can be put on any island; its
  gooblins raid over the bridges. A gooblin path painted in the editor is
  flat (no heights), so `Routes` takes each of its points to be on the
  walker's own island if that has land there, else on the highest island
  that has; the editor draws paths on the island on top.
- **Gooblin paths over bridges** (0.82, the owner's design). A path drawn
  to a bridge's end waits there in its colour (`EditorMode._pending`); a
  stroke begun at the bridge's other end carries it on in that colour, to a
  start location, a cave or another bridge. The path keeps both bridge ends
  (`IslandBridge.joining()`), is drawn beside the bridge, not over it, and
  `GoblinRaids.lift_path()` gives each point its island's height. Removing a
  bridge removes the paths over it.
- **Bridge ends are forgiving** (0.82): within half the bridge's width plus
  `IslandBridge.END_CLEAR` (3 m) of an end, the PathGrid counts no rock
  slope, walkers (villagers, gooblins, creatures) step over slopes unless the
  step itself is too steep, the editor clears trees and rocks, and nothing is
  built (`Game.near_bridge_end()`). A walker already on a bridge takes its
  deck as the ground a step ahead while the deck runs under the step (an
  island's rim a little above the deck near its top end had looked like a
  cliff there and stopped some walkers going down).
- **Camera** (0.82): the view stays at the height of the map's first island
  (`RtsCamera.height`, the middle of its land heights); other islands no
  longer move it up or down; the player zooms.
- **Waterfalls** ignore shadows cast on them (0.82): an island's shadow
  across one made it look almost see-through.

## Island edges (0.83)

The owner found the big islands' edges too thick, with a grey band half
way down. The edge was a 10 m wall of rock (the terrain's "skirt", drawn
with the ground's rock texture), and the layered rock underside began 5 m
under the edge and no higher than 3 m, so its top showed through the wall.
Now, as on a mini island, the rock begins 1 m under the grass
(Terrain.ROCK_DROP) and the edge is a band of earth at least 1.6 m deep
(SKIRT_DEPTH), drawn with the underside's material, reaching down to a
little under where the rock begins: under a hill at the edge it is longer,
earth turning to rock (Terrain._skirt_floor()).

## Camera, starts and gooblin paths (0.84)

- The camera still looks along a level plane, so it does not bob over
  islands (0.82), but it measures the distance to the land in the middle of
  the view: that sets the pan speed, and the wheel first moves the plane to
  that land (the view does not move) and then zooms, so a low island can be
  zoomed in on as closely as any. It keeps 3 m above any land under it (an
  island more than 30 m above it counts as one it is under), and the plane
  rises with it over a higher island. `focus_on()` puts the plane at the
  point's height.
- A village on an island below the sea no longer raises its ground up to
  the sea: the first Storehouse (and neutral villages' buildings) keep
  above their own island's water (`base_level + WATER_LEVEL`).
- Gooblin paths are drawn in pieces between caves, starts and bridge ends,
  each put down on release; bridges join the pieces at their ends, and the
  ribbon runs over the deck. The map keeps the pieces (`path_pieces`) and
  the ways they make (`paths`, cave to start, as before); an older map's
  paths are cut at bridges into pieces.

## Creatures on bridges, gusts and loading (0.85)

- Each piece of land on a ground is an island of its own
  (`Terrain.island_at()`: stretches of land along each row, joined to those
  they touch). `Game.islands_at()` gives the islands something is on (for
  a bridge's deck, the islands at both its ends and the bridge itself).
- A walking creature fights, hunts, defends against and flees from only
  enemies on its islands (`Creature.fight_islands()`, `can_get_at()`); the
  raven sees them everywhere. It wanders along a bridge (towards one end or
  off it), wanders on its own island, and explores its own island and
  those a bridge from it leads to.
- On a bridge a creature's feet stand at the deck's height a little past
  its sides (through the rails: `IslandBridge.spans()`), and a step off the
  deck slides along it instead (`Creature._slide()`; on land, along the
  edge).
- A Wind Gust (the spell and the Storm Banshee's) knocks people right to
  the edge and over it: off the side of a bridge or off an island, they
  fall to their death (into the sky under the islands, they are gone).
  The spell now blows villagers about too, not only gooblins.
- main.gd builds a world a step at a time behind the loading screen
  (`LoadingScreen`, `Game.loading`); an upper ground is built once (it was
  built empty first), and chunks with no land are skipped, which made a
  six-level map load in a third of the time.

## Open questions for the owner (to ask as they come up)

- Should upper islands be buildable by villagers right away, or only once
  a bridge reaches them? (As it is: a village founded up there builds up
  there; the player's builders cross bridges to reach them.)
- Should bridges one day burn, break and be repaired, or be built by
  villagers?
