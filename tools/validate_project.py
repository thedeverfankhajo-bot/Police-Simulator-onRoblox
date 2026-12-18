#!/usr/bin/env python3
"""Static sanity checks for the Rojo manifest and required city interactions."""
from __future__ import annotations
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
PROJECT_PATH = ROOT / "default.project.json"
README_PATH = ROOT / "README.md"
PUBLISH_PATH = ROOT / ".github" / "workflows" / "publish.yml"
SERVER_PATH = ROOT / "src" / "ServerScriptService" / "PoliceSimulator.server.lua"
PROFILE_STORE_PATH = ROOT / "src" / "ServerScriptService" / "Services" / "ProfileStore.lua"
MISSION_CONFIG_PATH = ROOT / "src" / "ReplicatedStorage" / "Shared" / "MissionConfig.lua"
MONETIZATION_PATH = ROOT / "src" / "ReplicatedStorage" / "MonetizationConfig.lua"
TEST_PATH = ROOT / "tests" / "ProfileStore.spec.lua"
BUILD_PATH = ROOT / ".github" / "workflows" / "build.yml"


def require(condition: bool, message: str) -> None:
    if not condition:
        raise SystemExit(f"Project validation failed: {message}")


def node_at(root: dict, *names: str) -> dict:
    current = root
    for name in names:
        child = current.get(name)
        require(isinstance(child, dict), f"missing Rojo node: {'.'.join(names)}")
        current = child
    return current


def walk(node: dict):
    for name, child in node.items():
        if name.startswith("$") or not isinstance(child, dict):
            continue
        if "$className" in child:
            yield name, child
            yield from walk(child)


def main() -> None:
    require(PROJECT_PATH.is_file(), "default.project.json is missing")
    project = json.loads(PROJECT_PATH.read_text(encoding="utf-8"))
    require(project.get("name") == "MetroPoliceCity", "Rojo place name changed")
    tree = project.get("tree")
    require(isinstance(tree, dict), "Rojo tree is missing")

    workspace = node_at(tree, "Workspace")
    props = workspace.get("$properties", {})
    require(props.get("StreamingEnabled") is True, "Workspace StreamingEnabled must remain enabled")
    require(props.get("StreamingMinRadius") == 64, "unexpected StreamingMinRadius")
    require(props.get("StreamingTargetRadius") == 256, "unexpected StreamingTargetRadius")

    city = node_at(workspace, "PoliceCity")
    required_nodes = [
        ("PoliceHeadquarters", "ShiftDesk"),
        ("PoliceHeadquarters", "EvidenceCabinet1"),
        ("PoliceHeadquarters", "EvidenceCabinet2"),
        ("PoliceHeadquarters", "UpgradeLocker"),
        ("PoliceHeadquarters", "FirstAidStation"),
        ("PoliceHeadquarters", "BriefingBoard"),
        ("PoliceHeadquarters", "DailyRewardStand"),
        ("PatrolRoute", "Checkpoint11"),
        ("PatrolRoute", "Checkpoint12"),
        ("PatrolRoute", "Checkpoint13"),
        ("PatrolRoute", "SupportCall"),
        ("CrimeScene", "SuspectDetainPoint"),
    ]
    for path in required_nodes:
        node_at(city, *path)

    spawn = node_at(workspace, "PoliceStationSpawn")
    require(spawn.get("$className") == "SpawnLocation", "PoliceStationSpawn must remain a SpawnLocation")
    city_nodes = [child for _, child in walk(city)]
    part_count = sum(1 for child in city_nodes if child.get("$className") == "Part")
    require(500 <= part_count <= 800, f"city part count changed unexpectedly ({part_count})")
    require(node_at(city, "PatrolVehicles", "PatrolCarA").get("$className") == "Model", "PatrolCarA template missing")
    require(node_at(city, "PatrolVehicles", "PatrolCarB").get("$className") == "Model", "PatrolCarB template missing")

    for path in (SERVER_PATH, PROFILE_STORE_PATH, MISSION_CONFIG_PATH, MONETIZATION_PATH):
        require(path.is_file(), f"required source file missing: {path.relative_to(ROOT)}")

    server = SERVER_PATH.read_text(encoding="utf-8")
    profile = PROFILE_STORE_PATH.read_text(encoding="utf-8")
    mission = MISSION_CONFIG_PATH.read_text(encoding="utf-8")
    require("profileStore:Load(player.UserId)" in server, "session-lock loader is not used")
    require("profileStore:Update" in server, "atomic profile updates are not used")
    require("SessionLockToken" in profile and "UpdateAsync" in profile, "session lock implementation is missing")
    require("MAX_TIMESTAMP = 10000000000" in profile and "boundedTimestamp(raw.SessionLockExpiresAt" in profile, "timestamp bounds must support current Unix time")
    require("profile.LastDailyClaim = boundedTimestamp" in profile, "daily-reward timestamps must not be clamped as currency")
    require("SchemaVersion = 4" in profile and "SchemaVersion = 4" in mission, "profile schema v4 is not consistently declared")
    require("ProcessedMissionRewards" in profile and "MAX_PROCESSED_MISSIONS = 128" in profile, "bounded mission reward idempotency is missing")
    require("LastSupportCallId" in profile and "LastSupportCallId" in server, "support-call idempotency is missing")
    require(server.count("local function acquireProfileOperation") == 1, "profile operation mutex is missing or duplicated")
    require(server.count("local function updateProfileAtomically") == 1, "atomic profile mutation helper is missing or duplicated")
    require(server.count("saving[player] = true") == 1, "profile operation lock must have one acquisition point")
    require("waitForDataLock" not in server, "non-atomic wait-then-lock helper must not be used")
    require("ProcessedMissionRewards[missionId]" in server, "patrol reward idempotency is not enforced")
    require(TEST_PATH.is_file(), "ProfileStore regression tests are missing")
    require("Build place" in BUILD_PATH.read_text(encoding="utf-8"), "Rojo build step is missing")
    require("CooldownSeconds = 600" in mission, "support-call cooldown config is missing")
    require("Checkpoint11" in mission and "Checkpoint13" in mission, "patrol route config is incomplete")

    readme = README_PATH.read_text(encoding="utf-8")
    publish = PUBLISH_PATH.read_text(encoding="utf-8")
    require("10739112529" in readme, "Universe ID changed or is undocumented")
    require("123199887098670" in readme and 'ROBLOX_PLACE_ID: "123199887098670"' in publish, "Start Place ID changed")
    require("workflow_dispatch:" in publish and "PUBLISH" in publish, "manual publish confirmation was removed")
    require("on:\n  push:" not in publish, "publish workflow must not run on push")

    print(
        "Project validation passed: "
        f"{part_count} city Parts, all required patrol/interaction nodes, "
        "Streaming settings, profile lock sources, and preserved Roblox IDs."
    )


if __name__ == "__main__":
    try:
        main()
    except json.JSONDecodeError as error:
        print(f"Invalid default.project.json: {error}", file=sys.stderr)
        raise
