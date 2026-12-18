--!strict
-- Executable Luau regression tests for ProfileStore.
-- Run with: luau tests/ProfileStore.spec.lua

local ProfileStore = require("../src/ServerScriptService/Services/ProfileStore")

local function createProfileStore(fakeStore: any, httpService: any, serverId: string)
    return ProfileStore.new(fakeStore, httpService, serverId, 300, function(_seconds)
        -- Deterministic retries: no wall-clock delay in this test.
    end)
end

local function expect(condition: boolean, message: string)
    if not condition then
        error("ProfileStore test failed: " .. message, 2)
    end
end

local function equal(actual: any, expected: any, message: string)
    expect(actual == expected, message .. " (expected " .. tostring(expected) .. ", got " .. tostring(actual) .. ")")
end

local function newFakeStore(initialValues: {[string]: any}?)
    local fake = {
        values = initialValues or {},
        failAfterCommitOnce = false,
    }

    function fake:UpdateAsync(key: string, transform: (any) -> any)
        local updated = transform(self.values[key])
        if updated == nil then
            return nil
        end

        self.values[key] = updated
        if self.failAfterCommitOnce then
            self.failAfterCommitOnce = false
            error("simulated response lost after successful commit")
        end
        return updated
    end

    return fake
end

local function newHttpService()
    local nextId = 0
    return {
        GenerateGUID = function(_self, _wrap)
            nextId += 1
            return "test-session-" .. tostring(nextId)
        end,
    }
end

-- Migration preserves every established field and legacy timestamp alias.
do
    local legacy = ProfileStore.normalizeProfile({
        Cash = 742,
        XP = 310,
        Patrols = 9,
        RadioUpgrade = true,
        DailyClaimAt = 1700000000,
        ProcessedReceipts = {
            ["receipt-previously-granted"] = true,
            ["invalid-receipt"] = "yes",
        },
    })

    equal(legacy.Cash, 742, "legacy cash is preserved")
    equal(legacy.XP, 310, "legacy XP is preserved")
    equal(legacy.Patrols, 9, "legacy patrol count is preserved")
    equal(legacy.RadioUpgrade, true, "legacy radio upgrade is preserved")
    equal(legacy.LastDailyClaim, 1700000000, "legacy daily reward timestamp is migrated")
    equal(legacy.ProcessedReceipts["receipt-previously-granted"], true, "processed purchase receipt is preserved")
    equal(legacy.ProcessedReceipts["invalid-receipt"], nil, "invalid receipt marker is discarded")
    equal(legacy.SchemaVersion, 4, "profile schema is upgraded")
end

-- A second server cannot acquire an unexpired profile lock.
do
    local fakeStore = newFakeStore()
    local httpService = newHttpService()
    local serverA = createProfileStore(fakeStore, httpService, "server-A")
    local serverB = createProfileStore(fakeStore, httpService, "server-B")

    local profile, token = serverA:Load(12345)
    expect(profile ~= nil and token ~= nil, "first server acquires a profile")
    equal(profile.Cash, 500, "new profile receives the established starting balance")

    local busyProfile, busyToken, status = serverB:Load(12345)
    equal(busyProfile, nil, "second server does not receive a writable busy profile")
    equal(busyToken, nil, "second server does not receive a lock token")
    equal(status, "BUSY", "second server gets BUSY status")

    local released = serverA:Update(12345, token, function(current)
        return current, "RELEASED"
    end, true)
    expect(released ~= nil, "first server can release its lock")

    local reloaded, newToken = serverB:Load(12345)
    expect(reloaded ~= nil and newToken ~= nil, "second server can load after lock release")
end

-- An ambiguous DataStore response must not duplicate a mission reward.
do
    local fakeStore = newFakeStore()
    local profileStore = createProfileStore(fakeStore, newHttpService(), "server-retry")
    local profile, token = profileStore:Load(67890)
    expect(profile ~= nil and token ~= nil, "retry test profile loads")

    fakeStore.failAfterCommitOnce = true
    local updated, status = profileStore:Update(67890, token, function(current)
        if current.ProcessedMissionRewards["mission-unique-001"] ~= nil then
            return current, "DUPLICATE"
        end
        current.Cash += 225
        current.XP += 80
        current.Patrols += 1
        current.ProcessedMissionRewards["mission-unique-001"] = os.time()
        return current, "REWARDED"
    end)

    expect(updated ~= nil, "retry returns the committed profile")
    equal(status, "DUPLICATE", "retry recognizes the already-committed mission token")
    equal(updated.Cash, 725, "mission cash is granted exactly once")
    equal(updated.XP, 80, "mission XP is granted exactly once")
    equal(updated.Patrols, 1, "patrol completion count is incremented exactly once")
end

-- Old session tokens cannot mutate a profile after another session owns it.
do
    local fakeStore = newFakeStore()
    local httpService = newHttpService()
    local oldServer = createProfileStore(fakeStore, httpService, "server-old")
    local newServer = createProfileStore(fakeStore, httpService, "server-new")
    local oldProfile, oldToken = oldServer:Load(99901)
    expect(oldProfile ~= nil and oldToken ~= nil, "old server acquires test profile")

    local stolenProfile = oldServer:Update(99901, oldToken, function(current)
        return current, "SHOULD_NOT_COMMIT"
    end)
    expect(stolenProfile ~= nil, "current owner can update before lock expires")

    local lockData = fakeStore.values["Player_99901"]
    lockData.SessionLockOwner = "server-new"
    lockData.SessionLockToken = "new-token"
    lockData.SessionLockExpiresAt = os.time() + 300

    local staleResult, staleStatus = oldServer:Update(99901, oldToken, function(current)
        current.Cash += 100000
        return current, "INVALID"
    end)
    equal(staleResult, nil, "stale session cannot return a writable profile")
    equal(staleStatus, "LOCK_LOST", "stale session receives lock-lost status")
    equal(fakeStore.values["Player_99901"].Cash, lockData.Cash, "stale session does not change cash")
end

print("ProfileStore tests passed: legacy migration, session locks, idempotent retry, and stale-session protection.")
