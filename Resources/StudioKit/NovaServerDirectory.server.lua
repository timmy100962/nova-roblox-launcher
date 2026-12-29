-- Place in ServerScriptService in your own Roblox experience.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MemoryStoreService = game:GetService("MemoryStoreService")
local TeleportService = game:GetService("TeleportService")
local RunService = game:GetService("RunService")

-- Roblox does not expose the hosting region to this script. Set a label only
-- when your own deployment actually knows the region.
local REGION = "Unspecified"
local allowedRegions = { ["Unspecified"] = true, ["US East"] = true,
    ["US Central"] = true, ["US West"] = true, ["Europe"] = true,
    ["Asia"] = true, ["Oceania"] = true, ["South America"] = true }
if not allowedRegions[REGION] then REGION = "Unspecified" end

local folder = Instance.new("Folder")
folder.Name = "NovaHUD"
folder.Parent = ReplicatedStorage
local request = Instance.new("RemoteFunction")
request.Name = "Request"
request.Parent = folder
local directory = MemoryStoreService:GetSortedMap("NovaHUD_" .. game.PlaceId)
local public = not RunService:IsStudio() and game.JobId ~= "" and game.PrivateServerId == ""
local lastRequest = {}

local function publish()
    if not public then return end
    pcall(function()
        directory:SetAsync(game.JobId, {
            count = #Players:GetPlayers(), max = Players.MaxPlayers,
            region = REGION
        }, 60, #Players:GetPlayers())
    end)
end
task.spawn(function()
    while public do
        publish()
        task.wait(20)
    end
end)
game:BindToClose(function()
    if public then pcall(function() directory:RemoveAsync(game.JobId) end) end
end)
Players.PlayerRemoving:Connect(function(player) lastRequest[player] = nil end)

request.OnServerInvoke = function(player, action, value)
    if type(action) ~= "string" or type(value) ~= "string" then return nil, "Invalid request" end
    local now = os.clock()
    if now - (lastRequest[player] or -10) < 2 then return nil, "Please wait a moment" end
    lastRequest[player] = now
    if not public then return nil, "Server directory is available in published public servers" end
    if action == "list" then
        if value ~= "All" and not allowedRegions[value] then return nil, "Unknown region" end
        local ok, entries = pcall(function()
            return directory:GetRangeAsync(Enum.SortDirection.Descending, 100)
        end)
        if not ok then return nil, "Server directory unavailable" end
        local result = {}
        for _, entry in ipairs(entries) do
            local info = entry.value
            if type(info) == "table" and entry.key ~= game.JobId and
                (value == "All" or info.region == value) then
                table.insert(result, { id = entry.key, count = info.count,
                    max = info.max, region = info.region })
            end
        end
        return result
    elseif action == "join" then
        if #value ~= 36 or not value:match("^[%x%-]+$") or value == game.JobId then
            return nil, "Invalid server"
        end
        local ok, info = pcall(function() return directory:GetAsync(value) end)
        if not ok or type(info) ~= "table" or (info.count or 0) >= (info.max or 0) then
            return nil, "Server is unavailable or full"
        end
        local options = Instance.new("TeleportOptions")
        options.ServerInstanceId = value
        options:SetTeleportData({ novaPreviousServer = game.JobId })
        local sent = pcall(function()
            TeleportService:TeleportAsync(game.PlaceId, {player}, options)
        end)
        if not sent then return nil, "Could not start teleport" end
        return true
    end
    return nil, "Unknown action"
end
