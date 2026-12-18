--!strict
-- Shared definitions for server-authoritative patrol progression.

export type PatrolStop = {
    partName: string,
    label: string,
    reward: number,
    xp: number,
}

local MissionConfig = {
    Ranks = {
        {name = "Cadet", xp = 0},
        {name = "Officer", xp = 150},
        {name = "Senior Officer", xp = 400},
        {name = "Sergeant", xp = 850},
        {name = "Lieutenant", xp = 1500},
        {name = "Captain", xp = 2600},
        {name = "Chief", xp = 4200},
    },
    Patrol = {
        Id = "CITY_PATROL",
        BaseCash = 180,
        BaseXP = 75,
        Route = {
            {partName = "Checkpoint11", label = "North Bridge", reward = 60, xp = 25},
            {partName = "Checkpoint12", label = "Central Boulevard", reward = 60, xp = 25},
            {partName = "Checkpoint13", label = "South District", reward = 60, xp = 25},
        } :: {PatrolStop},
    },
    SupportCall = {
        Cash = 80,
        XP = 35,
        CooldownSeconds = 600,
    },
    Profile = {
        SchemaVersion = 4,
        SessionLockSeconds = 300,
    },
}

return MissionConfig
