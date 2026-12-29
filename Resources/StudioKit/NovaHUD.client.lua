-- Place in StarterPlayer > StarterPlayerScripts in your own Roblox experience.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local SoundService = game:GetService("SoundService")
local TeleportService = game:GetService("TeleportService")
local player = Players.LocalPlayer

-- Edit these values in Studio. Use an audio asset ID you have permission to use.
local config = {
    position = "TopRight", -- TopRight, TopLeft, BottomRight, BottomLeft
    accent = Color3.fromRGB(155, 123, 255),
    background = Color3.fromRGB(23, 26, 43),
    transparency = 0.12,
    font = Enum.Font.Gotham,
    compact = false,
    initiallyExpanded = false,
    layout = "Tabs", -- Tabs or Stacked
    deathSoundId = "", -- e.g. "rbxassetid://123456789"
    backgroundImage = "", -- optional Roblox image asset ID
}
local regions = {"All", "US East", "US Central", "US West", "Europe", "Asia", "Oceania", "South America", "Unspecified"}
local request = ReplicatedStorage:WaitForChild("NovaHUD"):WaitForChild("Request")
local gui = Instance.new("ScreenGui")
gui.Name = "NovaHUD"; gui.ResetOnSpawn = false; gui.Parent = player:WaitForChild("PlayerGui")
local function make(class, props, parent)
    local obj = Instance.new(class)
    for key, value in pairs(props) do obj[key] = value end
    obj.Parent = parent
    return obj
end
local function round(obj, radius)
    make("UICorner", { CornerRadius = UDim.new(0, radius) }, obj)
end
local function label(parent, text, height)
    return make("TextLabel", { BackgroundTransparency = 1, Text = text, TextColor3 = Color3.new(1,1,1),
        Font = config.font, TextSize = 14, TextWrapped = true, Size = UDim2.new(1,0,0,height),
        TextXAlignment = Enum.TextXAlignment.Left }, parent)
end
local function button(parent, text, action)
    local b = make("TextButton", { Text = text, Font = config.font, TextSize = 14,
        TextColor3 = Color3.new(1,1,1), BackgroundColor3 = config.accent,
        BackgroundTransparency = 0.55, Size = UDim2.new(1,0,0,34) }, parent)
    round(b, 8); b.Activated:Connect(action); return b
end
local frame = make("Frame", { BackgroundColor3 = config.background,
    BackgroundTransparency = config.transparency, BorderSizePixel = 0,
    Size = UDim2.fromOffset(160, 40) }, gui)
round(frame, 14)
make("UIStroke", { Color = config.accent, Transparency = 0.4, Thickness = 1 }, frame)
if config.backgroundImage ~= "" then
    local image = make("ImageLabel", { BackgroundTransparency = 1, Image = config.backgroundImage,
        ImageTransparency = 0.55, ScaleType = Enum.ScaleType.Crop, Size = UDim2.fromScale(1,1),
        ZIndex = 0 }, frame)
    round(image, 14)
end
local function position()
    local right = config.position == "TopRight" or config.position == "BottomRight"
    local bottom = config.position == "BottomRight" or config.position == "BottomLeft"
    frame.AnchorPoint = Vector2.new(right and 1 or 0, bottom and 1 or 0)
    frame.Position = UDim2.new(right and 1 or 0, right and -12 or 12, bottom and 1 or 0, bottom and -12 or 12)
end
position()
local header = make("TextButton", { Text = "Nova HUD  ▾", Font = config.font, TextSize = 15,
    TextColor3 = Color3.new(1,1,1), BackgroundTransparency = 1, Size = UDim2.new(1,0,0,40) }, frame)
local body = make("ScrollingFrame", { Position = UDim2.fromOffset(10,44),
    Size = UDim2.new(1,-20,1,-54), BackgroundTransparency = 1, BorderSizePixel = 0,
    ScrollBarThickness = 4, AutomaticCanvasSize = Enum.AutomaticSize.Y,
    CanvasSize = UDim2.fromOffset(0,0), Visible = false }, frame)
make("UIListLayout", { Padding = UDim.new(0,7), SortOrder = Enum.SortOrder.LayoutOrder }, body)
local expanded = false
local nav
local function resize()
    frame.Size = expanded and UDim2.fromOffset(config.compact and 260 or 320, config.compact and 330 or 420)
        or UDim2.fromOffset(160,40)
    body.Visible = expanded
    if nav then
        nav.Visible = expanded and config.layout == "Tabs"
        body.Position = UDim2.fromOffset(10, nav.Visible and 82 or 44)
        body.Size = UDim2.new(1,-20,1,nav.Visible and -92 or -54)
    end
    header.Text = expanded and "Nova HUD  ▴" or "Nova HUD  ▾"
    position()
end
header.Activated:Connect(function() expanded = not expanded; resize() end)
local function clear()
    for _, child in ipairs(body:GetChildren()) do
        if not child:IsA("UIListLayout") then child:Destroy() end
    end
end
local previous = nil
pcall(function()
    local data = TeleportService:GetLocalPlayerTeleportData()
    if type(data) == "table" then previous = data.novaPreviousServer end
end)
local function call(action, value)
    local ok, result, err = pcall(function() return request:InvokeServer(action, value) end)
    if not ok then return nil, "Request failed" end
    return result, err
end
local function quick()
    clear()
    label(body, "Quick join", 24)
    if type(previous) == "string" then
        button(body, "Rejoin previous server", function()
            local _, err = call("join", previous)
            if err then label(body, err, 28) end
        end)
    else label(body, "Previous server appears after a Nova teleport.", 34) end
    button(body, "Find servers", function()
        -- The server list is opened by the button below.
        body:SetAttribute("OpenServers", not body:GetAttribute("OpenServers"))
    end)
    button(body, "Layout settings", function() body:SetAttribute("OpenSettings", not body:GetAttribute("OpenSettings")) end)
end
local selected = 1
local function servers()
    clear()
    label(body, "Server finder", 24)
    button(body, "Region: " .. regions[selected], function()
        selected = selected % #regions + 1; body:SetAttribute("OpenServers", not body:GetAttribute("OpenServers"))
    end)
    button(body, "Refresh servers", function()
        local list, err = call("list", regions[selected])
        if not list then label(body, err or "Unavailable", 30); return end
        if #list == 0 then label(body, "No matching servers", 30) end
        for _, server in ipairs(list) do
            local id = server.id
            button(body, tostring(server.region) .. " · " .. tostring(server.count) .. "/" .. tostring(server.max), function()
                local _, failure = call("join", id)
                if failure then label(body, failure, 30) end
            end)
        end
    end)
    button(body, "Back", function() body:SetAttribute("OpenQuick", not body:GetAttribute("OpenQuick")) end)
end
local positions = {"TopRight", "TopLeft", "BottomRight", "BottomLeft"}
local function settings()
    clear()
    label(body, "Layout settings", 24)
    local idx = table.find(positions, config.position) or 1
    button(body, "Position: " .. config.position, function()
        idx = idx % #positions + 1; config.position = positions[idx]; position()
        body:SetAttribute("OpenSettings", not body:GetAttribute("OpenSettings"))
    end)
    button(body, config.compact and "Size: Compact" or "Size: Large", function()
        config.compact = not config.compact; resize(); body:SetAttribute("OpenSettings", not body:GetAttribute("OpenSettings"))
    end)
    button(body, "Change accent", function()
        config.accent = config.accent == Color3.fromRGB(155,123,255) and Color3.fromRGB(63,224,174) or Color3.fromRGB(155,123,255)
        for _, child in ipairs(body:GetChildren()) do
            if child:IsA("TextButton") then child.BackgroundColor3 = config.accent end
        end
    end)
    button(body, config.layout == "Tabs" and "Layout: Tabs" or "Layout: Stacked", function()
        config.layout = config.layout == "Tabs" and "Stacked" or "Tabs"
        resize(); body:SetAttribute("OpenSettings", not body:GetAttribute("OpenSettings"))
    end)
    button(body, "Back", function() body:SetAttribute("OpenQuick", not body:GetAttribute("OpenQuick")) end)
end
nav = make("Frame", { Position = UDim2.fromOffset(10,42), Size = UDim2.new(1,-20,0,34),
    BackgroundTransparency = 1, Visible = false }, frame)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0,5) }, nav)
for _, item in ipairs({{"Quick", quick}, {"Servers", servers}, {"Settings", settings}}) do
    local b = button(nav, item[1], item[2])
    b.Size = UDim2.new(1/3,-4,1,0)
end
body:GetAttributeChangedSignal("OpenServers"):Connect(function() servers() end)
body:GetAttributeChangedSignal("OpenSettings"):Connect(function() settings() end)
body:GetAttributeChangedSignal("OpenQuick"):Connect(function() quick() end)
quick()
expanded = config.initiallyExpanded
resize()
local function bindDeath(character)
    local humanoid = character:WaitForChild("Humanoid", 10)
    if humanoid then humanoid.Died:Connect(function()
        if config.deathSoundId == "" then return end
        local sound = Instance.new("Sound")
        sound.SoundId = config.deathSoundId; sound.Volume = 0.7; sound.Parent = SoundService
        sound.Ended:Once(function() sound:Destroy() end)
        sound:Play(); game:GetService("Debris"):AddItem(sound, 15)
    end) end
end
player.CharacterAdded:Connect(bindDeath)
if player.Character then task.spawn(bindDeath, player.Character) end
