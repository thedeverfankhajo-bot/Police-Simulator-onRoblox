# Metro Police: City Patrol

A mobile-friendly Roblox police roleplay / patrol simulator built from source with Rojo and published through GitHub Actions.

## Current game features

- City map with a police headquarters, lobby, interview room, evidence area, holding cells, equipment room, hospital, fire station, city hall, parking lot, roads, street lights, trees, and parked patrol cars.
- Three ordered patrol checkpoints and a community-assistance side call.
- Dispatch desk to start and end shifts.
- Server-owned cash, XP, ranks, patrol count, and an equipment upgrade.
- DataStore-backed progression with safe load/save handling.
- Mobile-friendly HUD and native ProximityPrompt touch interactions.
- Server-side distance, duty-state, route-order, and cooldown validation. Clients never choose their own rewards.
- Lighting, atmosphere, bloom, color grading, and sun rays.

## Roblox IDs

- Universe ID: `10739112529`
- Start Place ID: `123199887098670`

## Build and publish

Pushing to `main` builds a `.rbxlx` artifact. It does not automatically publish it to Roblox. Publishing is a separate manual workflow requiring `ROBLOX_API_KEY`.

The API key must be created under your Roblox user account with access to this universe and only the `universe:publish` operation for place publishing. Store it in GitHub repository Secrets as `ROBLOX_API_KEY`. Never commit the key.

Open Actions → **Publish to Roblox** → Run workflow → choose `PUBLISH` only after reviewing the changes. The workflow updates the configured Start Place.

## First-time access and game name

Publishing a place file does not rename the Experience or make it public automatically.

To rename it, open Creator Dashboard → this Experience → **Configure / Basic Info** and edit the Experience Name and Description. The initial name is managed as Experience metadata, separately from the Place file.

To let everyone play, open Creator Dashboard → this Experience → **Audience / Permissions** (or **Publish Settings → Manage Audience**) and set the audience to Public after completing Roblox's eligibility and content requirements. Roblox defaults new experiences to private or playtest-only access.

## Notes

- The map is authored statically in `default.project.json`, so the floor and city geometry exist even if a gameplay script later has a runtime error.
- DataStore calls are server-side and wrapped in `pcall`. When loading fails, the session stays playable but saving is skipped to avoid overwriting existing progress.
- Test with a separate test experience before enabling public access or making major live changes.
