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

## Stage 3: bridges

- A wide plank bridge (rope rails, like the concept art) between two
  points on two Grounds (or two places on one), placed in the editor by
  dragging from one edge to another. Width chosen (default about 8 m,
  room for a giant).
- No steeper than **45 degrees**: the editor refuses (shows red) a bridge
  whose rise over its run is more than 1. (Walking speed on it follows the
  slope as on ground: `Villager._slope_speed()`.)
- A bridge is a walkable surface: a path-grid link with its own height
  along it; units on it take their height from it. Villagers, gooblins and
  walking creatures use it (the owner's choice); it can burn and be broken
  like the existing `RopeBridge`, and villagers repair it.
- Saved in maps and saved games as its two ends and width.

## Open questions for the owner (to ask as they come up)

- Should upper islands be buildable by villagers right away, or only once
  a bridge reaches them?
- Can gooblin caves be put on upper islands?
- Do bridges cost the player anything, or are they only made in the editor?
