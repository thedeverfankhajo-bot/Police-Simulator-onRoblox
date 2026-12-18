--!strict
-- Atomic profile persistence with schema migration and cross-server session locks.
-- No caller receives a writable default profile when cloud loading fails.

local ProfileStore = {}
ProfileStore.__index = ProfileStore

local MAX_STAT = 1000000000
local MAX_TIMESTAMP = 10000000000
local MAX_PROCESSED_MISSIONS = 128
local MISSION_REWARD_RETENTION_SECONDS = 30 * 24 * 60 * 60

local function boundedInteger(value: any, defaultValue: number): number
    if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
        return defaultValue
    end
    return math.clamp(math.floor(value), 0, MAX_STAT)
end

local function boundedTimestamp(value: any, defaultValue: number): number
    if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
        return defaultValue
    end
    return math.clamp(math.floor(value), 0, MAX_TIMESTAMP)
end

local function normalizeProfile(raw: any): {[string]: any}
    if type(raw) ~= "table" then
        raw = {}
    end

    local profile: {[string]: any} = {
        Cash = boundedInteger(raw.Cash, 500),
        XP = boundedInteger(raw.XP, 0),
        Patrols = boundedInteger(raw.Patrols, 0),
        RadioUpgrade = raw.RadioUpgrade == true,
        LastDailyClaim = 0,
        LastSupportCallAt = boundedTimestamp(raw.LastSupportCallAt, 0),
        LastSupportCallId = type(raw.LastSupportCallId) == "string" and #raw.LastSupportCallId <= 64 and raw.LastSupportCallId or nil,
        ProcessedReceipts = {},
        ProcessedMissionRewards = {},
        SchemaVersion = 4,
        SessionLockExpiresAt = boundedTimestamp(raw.SessionLockExpiresAt, 0),
    }

    local legacyDailyClaim = raw.LastDailyClaim
    if type(legacyDailyClaim) ~= "number" then
        legacyDailyClaim = raw.DailyClaimAt
    end
    profile.LastDailyClaim = boundedTimestamp(legacyDailyClaim, 0)

    if type(raw.ProcessedReceipts) == "table" then
        for receiptId, processed in pairs(raw.ProcessedReceipts) do
            if type(receiptId) == "string" and #receiptId <= 128 and processed == true then
                profile.ProcessedReceipts[receiptId] = true
            end
        end
    end

    local oldestRetainedReward = os.time() - MISSION_REWARD_RETENTION_SECONDS
    local missionRewards: {[string]: number} = {}
    if type(raw.ProcessedMissionRewards) == "table" then
        for missionId, processedAt in pairs(raw.ProcessedMissionRewards) do
            if type(missionId) == "string" and #missionId <= 64 and type(processedAt) == "number" then
                local timestamp = boundedTimestamp(processedAt, 0)
                if timestamp >= oldestRetainedReward then
                    missionRewards[missionId] = timestamp
                end
            end
        end
    end

    local rewardEntries = {}
    for missionId, timestamp in pairs(missionRewards) do
        table.insert(rewardEntries, {id = missionId, timestamp = timestamp})
    end
    table.sort(rewardEntries, function(a, b)
        return a.timestamp < b.timestamp
    end)
    for index = 1, math.max(0, #rewardEntries - MAX_PROCESSED_MISSIONS) do
        missionRewards[rewardEntries[index].id] = nil
    end
    profile.ProcessedMissionRewards = missionRewards

    profile.SessionLockOwner = type(raw.SessionLockOwner) == "string" and raw.SessionLockOwner or nil
    profile.SessionLockToken = type(raw.SessionLockToken) == "string" and raw.SessionLockToken or nil
    return profile
end

function ProfileStore.new(dataStore: any, httpService: any, serverId: string, lockDuration: number?, waitFn: any?): any
    local self = setmetatable({}, ProfileStore)
    self._dataStore = dataStore
    self._httpService = httpService
    self._serverId = serverId
    self._lockDuration = math.max(90, math.floor(lockDuration or 300))
    self._wait = waitFn or function(seconds)
        task.wait(seconds)
    end
    return self
end

function ProfileStore:_key(userId: number): string
    return "Player_" .. tostring(userId)
end

function ProfileStore:_ownsLock(profile: {[string]: any}, token: string): boolean
    return profile.SessionLockOwner == self._serverId and profile.SessionLockToken == token
end

function ProfileStore:_retry(callback: () -> any, attempts: number): (boolean, any)
    local lastError: any = nil
    for attempt = 1, attempts do
        local ok, result = pcall(callback)
        if ok then
            return true, result
        end
        lastError = result
        if attempt < attempts then
            self._wait(math.min(2 ^ (attempt - 1), 8) + math.random() * 0.5)
        end
    end
    return false, lastError
end

function ProfileStore:Load(userId: number): (any?, string?, string?, any?)
    local token = self._httpService:GenerateGUID(false)
    local sawBusy = false
    local lastError: any = nil

    for attempt = 1, 5 do
        local callbackStatus: string? = nil
        local ok, profile = self:_retry(function()
            callbackStatus = nil
            return self._dataStore:UpdateAsync(self:_key(userId), function(raw)
                local current = normalizeProfile(raw)
                local now = os.time()
                local lockOwner = current.SessionLockOwner
                local lockExpiry = current.SessionLockExpiresAt or 0

                if lockOwner ~= nil and lockOwner ~= self._serverId and lockExpiry > now then
                    callbackStatus = "BUSY"
                    return nil
                end

                current.SessionLockOwner = self._serverId
                current.SessionLockToken = token
                current.SessionLockExpiresAt = now + self._lockDuration
                callbackStatus = "ACQUIRED"
                return current
            end)
        end, 3)

        if ok and type(profile) == "table" and self:_ownsLock(profile, token) then
            return profile, token, nil, nil
        end
        if ok and callbackStatus == "BUSY" then
            sawBusy = true
        elseif not ok then
            lastError = profile
        else
            lastError = "Profile lock acquisition returned no owned profile"
        end
        if attempt < 5 then
            self._wait(1 + math.random() * 1.5)
        end
    end

    if sawBusy then
        return nil, nil, "BUSY", lastError
    end
    return nil, nil, "UNAVAILABLE", lastError
end

function ProfileStore:Update(
    userId: number,
    token: string,
    transform: ({[string]: any}) -> ({[string]: any}?, string?),
    releaseLock: boolean?
): (any?, string?, any?)
    local callbackStatus: string? = nil
    local ok, result = self:_retry(function()
        callbackStatus = nil
        return self._dataStore:UpdateAsync(self:_key(userId), function(raw)
            local current = normalizeProfile(raw)
            if not self:_ownsLock(current, token) then
                callbackStatus = "LOCK_LOST"
                return nil
            end

            local updated, status = transform(current)
            if type(updated) ~= "table" then
                updated = current
            end
            if releaseLock == true then
                updated.SessionLockOwner = nil
                updated.SessionLockToken = nil
                updated.SessionLockExpiresAt = 0
            else
                updated.SessionLockExpiresAt = os.time() + self._lockDuration
            end

            callbackStatus = status or (releaseLock == true and "RELEASED" or "UPDATED")
            return updated
        end)
    end, 4)

    if not ok then
        return nil, "ERROR", result
    end
    if type(result) ~= "table" then
        return nil, callbackStatus or "LOCK_LOST", nil
    end
    if callbackStatus == "LOCK_LOST" then
        return nil, "LOCK_LOST", nil
    end
    return result, callbackStatus or "UPDATED", nil
end

function ProfileStore:Save(
    userId: number,
    token: string,
    fields: {[string]: any},
    releaseLock: boolean?
): (any?, string?, any?)
    return self:Update(userId, token, function(profile)
        for key, value in pairs(fields) do
            profile[key] = value
        end
        return profile, "SAVED"
    end, releaseLock)
end

ProfileStore.normalizeProfile = normalizeProfile
return ProfileStore
