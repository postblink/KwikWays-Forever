# Changelog

Changes to the KwikWays for WoW: Forever source in this repository. The
packaged release is still pending an upgrade and reload check in the game
client (see the README), so the entries below describe the published source,
not a downloadable build.

## Unreleased

- Repository: added a luacheck configuration and a lint workflow that runs
  on pull requests (no addon files changed).
- Fixed: `/kw route <uiMapID> <x> <y>` raised a Lua error when a coordinate
  was not a number (for example `1.2.3` or a lone `.`); it now reports an
  unknown destination.
- Fixed: the `/kw walkpath` help and usage lines escape the pipe before
  `retry`, so the client no longer reads `|r` as a colour reset and prints
  `statusetry`.
- Fixed: with both the Polestar arrow and experimental walking paths on, the
  arrow stayed on "waypoint has no valid map coordinates" for destinations
  that did not come from the live map (recorded NPCs, trainers, vendors,
  entrances and flight points). Path points are now projected on the
  destination's map.

## 1.0.0 (source snapshot)

- 2026-11-29: First public source snapshot for WoW: Forever 1.60.1
  (interface `16001`). Features, optional integrations and current limits
  are described in [`KwikWays/Quickstart.md`](KwikWays/Quickstart.md).
- 2026-12-04: Long waypoint details now wrap inside the HUD instead of
  overflowing it.
