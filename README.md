# Metro Police: City Patrol

A mobile-first Roblox police roleplay and patrol simulator. The experience is developed from text source files with Rojo and built by GitHub Actions.

## Current project scope

- Static city scene with a Police Headquarters, lobby, dispatch desk, interview/evidence areas, holding cells, equipment area, parking, roads, street lighting, trees, hospital, fire station, city hall, and display patrol cars.
- A guaranteed headquarters SpawnLocation inside the map.
- Three sequential patrol checkpoints, a community-assistance call, first aid, a daily reward, a shift briefing, evidence collection/logging, and a nonviolent incident-resolution objective.
- Server-authoritative dispatch, patrol progression, cash, XP, ranks, in-game radio upgrade, briefing completion, evidence handling, and incident resolution.
- Profile persistence with retry handling, safe session-only fallback when cloud storage is unavailable, and cloud-save status in the HUD.
- Proximity interactions with server-side distance, life-state, cooldown, duty, and route-order checks.
- A mobile HUD with stats, objectives, notices, profile-save state, and a store interface.
- Monetization integration points for a VIP Game Pass and two repeatable cash Developer Products.
- Developer Product receipts are processed server-side with receipt IDs recorded in the player's profile to prevent duplicate grants.
- Lighting, atmosphere, bloom, color correction, and sun rays.

## Roblox identifiers

- Universe ID: `10739112529`
- Start Place ID: `123199887098670`

## Android-first development

Edit Lua files in GitHub's mobile website. Commit changes to `main`; GitHub Actions compiles the Luau scripts, builds `MetroPoliceCity.rbxlx`, verifies the static map/spawn, and saves a downloadable artifact.

## Publishing

Pushing to `main` runs the build only. It does not publish automatically to the live Roblox place.

To publish a reviewed build:

1. Open Actions → **Publish to Roblox** → Run workflow.
2. Choose `PUBLISH` only after reviewing the current files. This replaces the configured Start Place.
3. The workflow builds the place, checks for the static map and safe spawn, uploads it to Roblox Open Cloud, and waits for Roblox to confirm the new revision.

The repository secret `ROBLOX_API_KEY` must hold an API key created under the owner's Roblox user account with only the required `universe:publish` permission for Universe `10739112529`. Never put that key in source code.

## Monetization setup still required

The in-game store is implemented but inactive until real product IDs are added. The placeholders are in `src/ReplicatedStorage/MonetizationConfig.lua`:

- `GamePasses.VIP`: create a one-time VIP Pass. The current VIP benefit is a 20% cash bonus on patrol rewards.
- `DeveloperProducts.Cash2500`: create a repeatable 2,500 cash product.
- `DeveloperProducts.Cash10000`: create a repeatable 10,000 cash product.

Create the items under Creator Dashboard → Monetization, copy each real ID, and replace the corresponding zero in `MonetizationConfig.lua`. Do not invent IDs or set a product ID until the dashboard item exists. Developer product receipts are acknowledged only after the server successfully updates the player's persistent profile.

## Release requirements outside the repository

- Rename the Experience separately in Creator Dashboard; place publishing does not change the Experience's display name.
- Set Manage Audience to Public if the experience is intended for all eligible players. The repository cannot change account-level publishing eligibility or audience settings.
- Complete the Roblox Content Maturity / IARC questionnaire accurately.
- Create a proper game icon and thumbnails in Creator Dashboard.
- Test the current release in the Roblox client on mobile before advertising or charging for access.

## Important limitations

This repository currently delivers a stylized block-built starter city and a functional patrol progression loop. It is not yet a full-scale simulator: the displayed patrol cars are decorative and do not have driving physics; there is no NPC traffic, arrest system, multiplayer police/civilian roles, crime AI, or detailed mission cinematics. The incident scene is currently a static visual stand-in with a proximity interaction, not an AI-driven suspect system. Those larger systems should be built and playtested in staged releases rather than advertised as already available.
