# Police Simulator (Roblox)

A phone-friendly, file-based Roblox project. The source of truth is this repository; Rojo builds an `.rbxlx` place file in GitHub Actions.

## IDs

- Universe ID: `10739112529`
- Place ID: `123199887098670`

## Important before publishing

Publishing this project replaces the contents of the configured Roblox Place with the place generated from this repository. The starter project creates a simple police station, road, patrol checkpoint, and basic player stats. It does **not** import or preserve the existing 3D map from Roblox Studio. Do not run the publish workflow unless you are ready to replace the current place.

The publish workflow is manual only. A normal push to `main` builds an artifact but does not publish to Roblox.

## Add the Roblox API key

1. Open Creator Dashboard → your account's Open Cloud API keys.
2. Create a key under your **user account**, not a group.
3. In Access Permissions, add the `universe` resource, select Universe `10739112529`, and grant only `universe:publish`.
4. Copy the key once.
5. In this GitHub repository, open Settings → Secrets and variables → Actions → New repository secret.
6. Name it `ROBLOX_API_KEY` and paste the key as its value. Never commit the key to a file.

## Build

Every push to `main` (and pull request targeting `main`) runs the Build workflow. It creates `build/PoliceSimulator.rbxlx` and uploads it as an Actions artifact.

## Publish manually

1. Add the `ROBLOX_API_KEY` repository secret.
2. Open the Actions tab → **Publish to Roblox** → Run workflow.
3. Select `PUBLISH` only after reviewing the warning above.
4. The workflow uploads the generated place to Place `123199887098670` and waits for Roblox to confirm the publish operation.

## Edit from Android

Use GitHub in your mobile browser. Edit Lua files under `src/` and commit to `main`. GitHub Actions builds the new place automatically. To publish it, run the manual workflow.

Rojo documentation: https://rojo.space/docs/v7/
Roblox publishing guide: https://create.roblox.com/docs/cloud/guides/usage-place-publishing
