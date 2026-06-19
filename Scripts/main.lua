local MOD = "KalomTakesCartographySeriously"
local VERSION = "1.0.0"
local LOG_PATH = "KalomTakesCartographySeriously.log"
local QUEST_CLASS_PREFIX = "Quest_SwampCamp_SCCHAPTER2_CORKALOM_BRINGMCQBALLS"
local QUEST_CLASS_NAMES = {
    QUEST_CLASS_PREFIX,
    QUEST_CLASS_PREFIX .. "_CORKALOM_BRINGMCQBALLS_MAP",
    QUEST_CLASS_PREFIX .. "_CORKALOM_BRINGMCQBALLS_OBJ_ANGAR",
    QUEST_CLASS_PREFIX .. "_CORKALOM_BRINGMCQBALLS_OBJ_DIEGO",
    QUEST_CLASS_PREFIX .. "_CORKALOM_BRINGMCQBALLS_OBJ_FIGHT",
    QUEST_CLASS_PREFIX .. "_CORKALOM_BRINGMCQBALLS_OBJ_FINDLESTER",
    QUEST_CLASS_PREFIX .. "_CORKALOM_BRINGMCQBALLS_OBJ_FOURFRIENDS",
    QUEST_CLASS_PREFIX .. "_CORKALOM_BRINGMCQBALLS_OBJ_GATHER",
    QUEST_CLASS_PREFIX .. "_CORKALOM_BRINGMCQBALLS_OBJ_IAN",
    QUEST_CLASS_PREFIX .. "_CORKALOM_BRINGMCQBALLS_OBJ_NEST",
    QUEST_CLASS_PREFIX .. "_CORKALOM_BRINGMCQBALLS_OBJ_RETURN",
    QUEST_CLASS_PREFIX .. "_CORKALOM_BRINGMCQBALLS_OBJ_TUNNEL",
}
local MAP_CLASS_PATH = "/Script/Angelscript.ItWr_Map_OldMineSC"
local CONFLICTING_MAP_CLASS_PATH = "/Script/Angelscript.ItWr_Map_OldMine"
local CHAPTER2_QUEST_CLASS_NAME = "Quest_SwampCamp_SCCHAPTER2"
local load_generation = 0
local WATCH_INTERVAL_MS = 2000
local DRY_RUN = false

local function log(message)
    local line = string.format("[%s] [%s] %s", os.date("%Y-%m-%d %H:%M:%S"), MOD, message)
    local file = io.open(LOG_PATH, "a")
    if file then
        file:write(line .. "\n")
        file:close()
    end
    print(line .. "\n")
end

local log_file = io.open(LOG_PATH, "w")
if log_file then
    log_file:write(string.format("%s v%s process log\n", MOD, VERSION))
    log_file:close()
end

local function unwrap(value)
    if value == nil then return nil end
    local ok, unwrapped = pcall(function() return value:get() end)
    if ok and unwrapped ~= nil then return unwrapped end
    return value
end

local function is_valid(object)
    object = unwrap(object)
    if object == nil then return false end
    local ok, valid = pcall(function() return object:IsValid() end)
    return not ok or valid == true
end

local function full_name(object)
    object = unwrap(object)
    if object == nil then return "" end
    local ok, name = pcall(function() return object:GetFullName() end)
    if ok and name ~= nil then return tostring(name) end
    return ""
end

local function class_name(object)
    object = unwrap(object)
    if object == nil then return "" end
    local ok, name = pcall(function() return object:GetClass():GetName() end)
    if ok and name ~= nil then return tostring(name) end
    return ""
end

local function is_target_quest(quest)
    if not is_valid(quest) then return false end
    return string.find(class_name(quest), QUEST_CLASS_PREFIX, 1, true) == 1
end

local function get_old_mine_map_class()
    local ok, item_class = pcall(function() return StaticFindObject(MAP_CLASS_PATH) end)
    if ok and is_valid(item_class) then return item_class end
    log("Old Mine map class lookup failed: " .. tostring(item_class))
    return nil
end

local function get_player()
    -- FindFirstOf avoids UEHelpers.GetPlayerController(), which enumerates a
    -- controller TArray that can be transiently corrupt immediately after load.
    local ok_controller, controller = pcall(function()
        return FindFirstOf("PlayerController")
    end)
    if not ok_controller or not is_valid(controller) then return nil end

    local ok_pawn, pawn = pcall(function() return controller.Pawn end)
    if ok_pawn and is_valid(pawn) then return pawn end

    ok_pawn, pawn = pcall(function() return controller.AcknowledgedPawn end)
    if ok_pawn and is_valid(pawn) then return pawn end
    return nil
end

local function get_inventory_library()
    local ok, library = pcall(function()
        return StaticFindObject("/Script/G1R.Default__AIInventoryLibrary")
    end)
    if ok and is_valid(library) then return library end
    return nil
end

local function inventory_item_count(player, library, item_class)
    local ok, result = pcall(function()
        return library:GetCountOfItem(player, item_class)
    end)
    if ok then return tonumber(result) end
    log("Inventory count lookup failed: " .. tostring(result))
    return nil
end

local function quest_state_details(quest)
    local ok_direct, direct_state = pcall(function() return quest.State end)
    local direct_text = ok_direct and tostring(direct_state) or tostring(direct_state)
    local direct_number = ok_direct and tonumber(direct_state) or nil
    local direct_running = ok_direct and (
        direct_number == 2
        or direct_text == "2"
        or string.find(string.lower(direct_text), "running", 1, true) ~= nil
    )
    local direct_succeeded = ok_direct and (
        direct_number == 4
        or direct_text == "4"
        or string.find(string.lower(direct_text), "succeeded", 1, true) ~= nil
    )
    local state_names = {
        [0] = "None",
        [1] = "Available",
        [2] = "Running",
        [3] = "Failed",
        [4] = "Succeeded",
    }
    return {
        direct_state = ok_direct and direct_state or "read_failed: " .. tostring(direct_state),
        state_name = direct_number and state_names[direct_number] or "Unknown",
        direct_running = direct_running,
        direct_succeeded = direct_succeeded,
        qualifies = direct_running or direct_succeeded,
    }
end

local function get_quest_by_name(subsystem, quest_class_name)
    local ok, quest = pcall(function()
        local quest_class = StaticFindObject("/Script/Angelscript." .. quest_class_name)
        if not is_valid(quest_class) then return nil end
        return subsystem:GetQuestByClass(quest_class)
    end)
    if ok and is_valid(quest) then return quest end
    return nil
end

local function grant_missing_map(reason)
    log("Checking map reward; reason=" .. tostring(reason))
    local item_class = get_old_mine_map_class()
    local player = get_player()
    local library = get_inventory_library()
    if item_class == nil or not is_valid(player) or library == nil then
        log("Map check deferred because required game objects are not ready")
        return false
    end

    local count = inventory_item_count(player, library, item_class)
    if count == nil then return false end
    log("Current Cor Kalom Old Mine map (ItWr_Map_OldMineSC) count=" .. tostring(count))
    if count > 0 then
        log("Cor Kalom's Old Mine map is already present; no inventory change made")
        return true
    end

    log("Cor Kalom's Old Mine map is missing; attempting grant ("
        .. tostring(reason) .. ")")
    if DRY_RUN then
        log("DRY RUN: item would be granted, but inventory changes are disabled")
        return true
    end

    local ok, result = pcall(function()
        return library:AddItem(player, item_class, 1)
    end)
    if not ok then
        log("Map grant call failed: " .. tostring(result))
        return false
    end

    local after_count = inventory_item_count(player, library, item_class)
    if after_count ~= nil and after_count > count then
        log("Map granted successfully; count " .. tostring(count)
            .. " -> " .. tostring(after_count))
        return true
    end

    log("Map grant did not validate; count after call=" .. tostring(after_count))
    return false
end

local function repair_active_quest()
    log("========== Quest/map detection started ==========")
    -- Main-menu worlds have no playable pawn/inventory. Do not enumerate quests
    -- until an actual save has finished loading.
    if not is_valid(get_player()) or get_inventory_library() == nil then
        log("Player or inventory library is not ready")
        log("========== Quest/map detection finished ==========")
        return
    end

    log("Running existing-save repair check after game load")
    local ok_lookup, subsystem = pcall(function()
        local subsystem = FindFirstOf("QuestSubsystem")
        if not is_valid(subsystem) then return nil end
        return subsystem
    end)

    if not ok_lookup or not is_valid(subsystem) then
        log("Quest subsystem lookup failed or runtime is not ready: " .. tostring(subsystem))
        log("========== Quest/map detection finished ==========")
        return
    end
    log("Quest subsystem=" .. full_name(subsystem))
    log("Player=" .. full_name(get_player()))
    log("Inventory library=" .. full_name(get_inventory_library()))

    local quest_qualifies = false
    local found_count = 0
    for _, quest_class_name in ipairs(QUEST_CLASS_NAMES) do
        local quest = get_quest_by_name(subsystem, quest_class_name)

        if is_valid(quest) then
            found_count = found_count + 1
            local details = quest_state_details(quest)
            log("Affected quest-family state: class=" .. quest_class_name
                .. ", object=" .. full_name(quest)
                .. ", direct_state=" .. tostring(details.direct_state)
                .. ", state_name=" .. tostring(details.state_name)
                .. ", direct_running=" .. tostring(details.direct_running)
                .. ", direct_succeeded=" .. tostring(details.direct_succeeded)
                .. ", qualifies=" .. tostring(details.qualifies))
            if details.qualifies then quest_qualifies = true end
        else
            log("Affected quest-family lookup returned no valid object: class="
                .. quest_class_name)
        end
    end

    log("Found " .. tostring(found_count) .. " affected quest-family object(s)")
    if quest_qualifies then
        grant_missing_map("running or completed parent/child quest repair")
    else
        -- The base-game bug can prevent the Cor Kalom branch from starting at
        -- all. Detect that circular failure through its active Chapter 2 parent
        -- and the ordinary Old Mine map that incorrectly blocks the SC reward.
        local chapter2_quest = get_quest_by_name(subsystem, CHAPTER2_QUEST_CLASS_NAME)
        local chapter2_details = nil
        local chapter2_active = false
        if is_valid(chapter2_quest) then
            chapter2_details = quest_state_details(chapter2_quest)
            chapter2_active = chapter2_details.qualifies
            log("Chapter 2 parent state: object=" .. full_name(chapter2_quest)
                .. ", direct_state=" .. tostring(chapter2_details.direct_state)
                .. ", state_name=" .. tostring(chapter2_details.state_name)
                .. ", direct_running=" .. tostring(chapter2_details.direct_running)
                .. ", direct_succeeded=" .. tostring(chapter2_details.direct_succeeded)
                .. ", qualifies=" .. tostring(chapter2_details.qualifies))
        else
            log("Chapter 2 parent lookup returned no valid object")
        end
        local player = get_player()
        local library = get_inventory_library()
        local conflicting_map = nil
        local reward_map = get_old_mine_map_class()
        pcall(function() conflicting_map = StaticFindObject(CONFLICTING_MAP_CLASS_PATH) end)
        local conflicting_count = nil
        local reward_count = nil
        if is_valid(player) and library ~= nil and is_valid(conflicting_map) then
            conflicting_count = inventory_item_count(player, library, conflicting_map)
        end
        if is_valid(player) and library ~= nil and is_valid(reward_map) then
            reward_count = inventory_item_count(player, library, reward_map)
        end
        log("Reward map class=" .. full_name(reward_map)
            .. ", count=" .. tostring(reward_count))
        log("Conflicting map class=" .. full_name(conflicting_map))
        log("Circular-bug fallback: chapter2_active=" .. tostring(chapter2_active)
            .. ", ordinary_old_mine_map_count=" .. tostring(conflicting_count)
            .. ", reward_map_count=" .. tostring(reward_count))

        if chapter2_active and conflicting_count ~= nil and conflicting_count > 0 then
            grant_missing_map("Chapter 2 active with conflicting ordinary Old Mine map")
        else
            log("Detection conditions were not met; no inventory change made")
        end
    end
    log("========== Quest/map detection finished ==========")
end

local function schedule_load_repair(reason)
    load_generation = load_generation + 1
    local generation = load_generation
    log("Scheduled game-load repair in 5 seconds; reason=" .. tostring(reason)
        .. ", generation=" .. tostring(generation))
    ExecuteWithDelay(5000, function()
        if generation ~= load_generation then
            log("Cancelled stale game-load repair; generation=" .. tostring(generation))
            return
        end
        ExecuteInGameThread(repair_active_quest)
    end)
end

local function start_quest_state_watcher(generation)
    local previous_state = nil
    local initialized = false
    local watched_subsystem = nil
    local watched_quest = nil

    local function scan()
        if generation ~= load_generation then
            log("Stopped stale quest-state watcher; generation=" .. tostring(generation))
            return
        end

        ExecuteInGameThread(function()
            if generation ~= load_generation then return end

            if not is_valid(watched_subsystem) then
                local ok, subsystem = pcall(function() return FindFirstOf("QuestSubsystem") end)
                if ok and is_valid(subsystem) then watched_subsystem = subsystem end
            end
            if is_valid(watched_subsystem) and not is_valid(watched_quest) then
                watched_quest = get_quest_by_name(watched_subsystem, QUEST_CLASS_PREFIX)
            end

            if is_valid(watched_quest) then
                local details = quest_state_details(watched_quest)
                local current = tonumber(details.direct_state)

                if initialized and current ~= previous_state then
                    log("Quest state transition: class=" .. QUEST_CLASS_PREFIX
                        .. ", previous=" .. tostring(previous_state)
                        .. ", current=" .. tostring(current)
                        .. ", state_name=" .. tostring(details.state_name))

                    if current == 2 then
                        grant_missing_map("affected quest entered Running state")
                    elseif current == 4 then
                        grant_missing_map("affected quest entered Succeeded state")
                    end
                end

                previous_state = current
                if not initialized then
                    initialized = true
                    log("Quest-state watcher baseline captured for main affected quest"
                        .. "; generation=" .. tostring(generation))
                end
            elseif initialized then
                initialized = false
                previous_state = nil
            end
        end)

        ExecuteWithDelay(WATCH_INTERVAL_MS, scan)
    end

    log("Starting direct quest-state watcher; interval="
        .. tostring(WATCH_INTERVAL_MS) .. "ms, generation=" .. tostring(generation))
    scan()
end

local function register_load_hook()
    local ok, err = pcall(function()
        RegisterLoadMapPostHook(function()
            schedule_load_repair("map loaded")
            local generation = load_generation
            ExecuteWithDelay(5000, function()
                if generation == load_generation then
                    start_quest_state_watcher(generation)
                end
            end)
        end)
    end)
    if ok then
        log("Game-load repair hook registered")
    else
        log("Game-load repair hook registration failed: " .. tostring(err))
    end
end

log("Loaded v" .. VERSION)
register_load_hook()
if is_valid(get_player()) and get_inventory_library() ~= nil then
    schedule_load_repair("mod loaded during gameplay")
    local generation = load_generation
    ExecuteWithDelay(5000, function()
        if generation == load_generation then start_quest_state_watcher(generation) end
    end)
end
log("Automatic game-load and direct quest-state checks enabled; inventory repair is active")
