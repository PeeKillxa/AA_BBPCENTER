# AA_BBPCENTER

Standalone Anime Adventures automation suite (`AutoPlacement` + `AutoMain` + `Dark Control Center UI` + `JSON Config` + `Teleport Auto-Reload`).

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
| `AutoHub_AllInOne.luau` | Single-file self-contained `loadstring` bundle (recommended) |
| `AutoPlacement.luau` | Spatial grid placement, upgrades, target priority, wave sell, buffs, 3D preview |
| `AutoMain.luau` | Lobby Auto Join (Story/Legend/Raid/Mansion/Challenge/Portal/Artifact) + End-Match loop |
| `AutoPlacement_UI.luau` | Standalone 5-tab Dark Control Center + JSON profile persistence |
| `AutoHub_Loader.luau` | Multi-file loader (`readfile` local -> `AA_BBPCENTER` GitHub fallback) |
| `AutoHub_PartyAutoexec.luau` | Nexus Cloud party check + Watchdog heartbeat autoexec bridge |
| `build_autohub_bundle.mjs` | Rebuilds `AutoHub_AllInOne.luau` from source modules |
