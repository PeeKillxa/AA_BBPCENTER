# AA_BBPCENTER

Standalone Anime Adventures automation suite with the BBP Center interface, JSON profiles, and teleport reload.

## Quick Load (`loadstring`)

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/PeeKillxa/AA_BBPCENTER/main/AutoHub_AllInOne.luau"))()
```

CDN fallback (jsDelivr):

```lua
loadstring(game:HttpGet("https://cdn.jsdelivr.net/gh/PeeKillxa/AA_BBPCENTER@main/AutoHub_AllInOne.luau"))()
```

AutoExec Party Sync + Watchdog bridge:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/PeeKillxa/AA_BBPCENTER/main/AutoHub_PartyAutoexec.luau"))()
```

## Repository Files

| File | Description |
|---|---|
| `AutoHub_AllInOne.luau` | Single-file `loadstring` bundle with the BBP Center logo (recommended) |
| `AutoPlacement.luau` | Spatial grid placement, upgrades, target priority, wave sell, buffs, 3D preview |
| `AutoMain.luau` | Lobby Auto Join (Story/Legend/Raid/Mansion/Challenge/Portal/Artifact) + End-Match loop |
| `AutoPlacement_UI.luau` | Standalone BBP Center UI with grouped settings and JSON profile persistence |
| `assets/bbp-center.png` | BBP Center logo used in the window header |
| `AutoHub_Loader.luau` | Multi-file loader (`readfile` local -> `AA_BBPCENTER` GitHub fallback) |
| `AutoHub_PartyAutoexec.luau` | Nexus Cloud party check + Watchdog heartbeat autoexec bridge |
| `build_autohub_bundle.mjs` | Rebuilds `AutoHub_AllInOne.luau` from source modules |
