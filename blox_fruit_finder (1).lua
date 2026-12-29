--[[
    Fruit Finder cho Blox Fruits: ESP + thông báo + tự cất vào kho
    Executor mục tiêu: Delta X
    Trạng thái: CHƯA chạy thử trong game.
    Tên remote/attribute lấy từ script cộng đồng, có thể đổi sau mỗi bản cập nhật.
]]

-- ===== CONFIG (mọi giá trị phụ thuộc phiên bản game; nil = chưa biết) =====
local CONFIG = {
    TARGET_VERSION    = "Blox Fruits, tra cứu 12/2026, chưa kiểm chứng trong game",
    KNOWN_PLACE_IDS   = { [2753915549] = "Sea 1", [4442272183] = "Sea 2", [7449423635] = "Sea 3" },
    REMOTES_FOLDER    = "Remotes",       -- ReplicatedStorage.Remotes
    COMM_REMOTE       = "CommF_",        -- RemoteFunction
    STORE_ACTION      = "StoreFruit",    -- InvokeServer(action, originalName, tool)
    NAME_ATTRIBUTE    = "OriginalName",  -- attribute trên Tool trái
    FRUIT_KEYWORD     = "Fruit",
    HANDLE_NAME       = "Handle",

    SCAN_INTERVAL      = 1,   -- giây
    STORE_INTERVAL     = 3,
    MAX_STORE_ATTEMPTS = 2,   -- mỗi trái, tránh spam khi kho đã có loại đó
}

-- ===== SERVICES =====
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local StarterGui = game:GetService("StarterGui")

if not game:IsLoaded() then game.Loaded:Wait() end
local player = Players.LocalPlayer

-- ===== CHẠY LẠI SCRIPT: tắt bản cũ trước =====
local env = (type(getgenv) == "function") and getgenv() or _G
if env.FruitFinder and env.FruitFinder.stop then pcall(env.FruitFinder.stop) end

local state = { alive = true, esp = true, notify = true, store = false }
local connections = {}
local markers = {}                                     -- [fruit] = {billboard, highlight, label}
local seen = setmetatable({}, { __mode = "k" })        -- trái đã thông báo
local attempts = setmetatable({}, { __mode = "k" })    -- số lần cất mỗi tool

local function notify(title, text)
    pcall(function()
        StarterGui:SetCore("SendNotification", { Title = title, Text = text, Duration = 6 })
    end)
end

local function getGuiRoot()
    if type(gethui) == "function" then
        local ok, ui = pcall(gethui)
        if ok and ui then return ui end
    end
    local ok, core = pcall(function() return game:GetService("CoreGui") end)
    if ok and core then
        local probe = Instance.new("Folder")
        local writable = pcall(function() probe.Parent = core end)
        probe:Destroy()
        if writable then return core end
    end
    return player:WaitForChild("PlayerGui")
end

local guiRoot = getGuiRoot()
local espFolder = Instance.new("Folder")
espFolder.Name = "FruitFinderESP"
espFolder.Parent = guiRoot

-- ===== PHÁT HIỆN TRÁI =====
local function nameIsFruit(name)
    return string.find(name, CONFIG.FRUIT_KEYWORD, 1, true) ~= nil
end

local function getHandle(obj)
    local handle = obj:FindFirstChild(CONFIG.HANDLE_NAME)
    if handle and handle:IsA("BasePart") then return handle end
    return nil
end

local function isWorldFruit(obj)
    if not (obj:IsA("Tool") or obj:IsA("Model")) then return false end
    if not nameIsFruit(obj.Name) then return false end
    if obj:FindFirstChildOfClass("Humanoid") then return false end  -- NPC bán trái
    if Players:GetPlayerFromCharacter(obj) then return false end
    return getHandle(obj) ~= nil
end

local function distanceTo(part)
    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root then return nil end
    return math.floor((root.Position - part.Position).Magnitude)
end

-- ===== ESP =====
local function removeMarker(fruit)
    local marker = markers[fruit]
    if not marker then return end
    marker.billboard:Destroy()
    marker.highlight:Destroy()
    markers[fruit] = nil
end

local function createMarker(fruit, handle)
    local billboard = Instance.new("BillboardGui")
    billboard.Adornee = handle
    billboard.AlwaysOnTop = true
    billboard.Size = UDim2.fromOffset(180, 36)
    billboard.StudsOffset = Vector3.new(0, 3, 0)

    local label = Instance.new("TextLabel")
    label.Size = UDim2.fromScale(1, 1)
    label.BackgroundTransparency = 1
    label.TextColor3 = Color3.fromRGB(255, 220, 60)
    label.TextStrokeTransparency = 0
    label.Font = Enum.Font.GothamBold
    label.TextSize = 14
    label.Parent = billboard

    local highlight = Instance.new("Highlight")
    highlight.Adornee = fruit
    highlight.FillColor = Color3.fromRGB(255, 180, 0)
    highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop

    billboard.Parent = espFolder
    highlight.Parent = espFolder
    markers[fruit] = { billboard = billboard, highlight = highlight, label = label }
end

local statusLabel  -- tạo ở phần UI

local function scan()
    local count, nearestName, nearestDist = 0, nil, nil
    local current = {}

    for _, obj in ipairs(workspace:GetChildren()) do
        if isWorldFruit(obj) then
            current[obj] = true
            count = count + 1
            local handle = getHandle(obj)
            local dist = distanceTo(handle)

            if dist and (not nearestDist or dist < nearestDist) then
                nearestName, nearestDist = obj.Name, dist
            end
            if state.notify and not seen[obj] then
                seen[obj] = true
                notify("Phát hiện trái!", obj.Name .. (dist and (" - " .. dist .. " studs") or ""))
            end
            if state.esp then
                if not markers[obj] then createMarker(obj, handle) end
                local marker = markers[obj]
                marker.billboard.Adornee = handle
                marker.label.Text = obj.Name .. "\n" .. (dist and (dist .. " studs") or "?")
            end
        end
    end

    for fruit in pairs(markers) do
        if not state.esp or not current[fruit] then removeMarker(fruit) end
    end

    if statusLabel then
        statusLabel.Text = "Trái trên map: " .. count
            .. (nearestName and ("\nGần nhất: " .. nearestName .. " (" .. nearestDist .. ")") or "")
    end
end

-- ===== TỰ CẤT VÀO KHO =====
local function getCommRemote()
    if not (CONFIG.REMOTES_FOLDER and CONFIG.COMM_REMOTE and CONFIG.STORE_ACTION and CONFIG.NAME_ATTRIBUTE) then
        return nil, "config còn thiếu"
    end
    local folder = ReplicatedStorage:FindFirstChild(CONFIG.REMOTES_FOLDER)
    local remote = folder and folder:FindFirstChild(CONFIG.COMM_REMOTE)
    if not (remote and remote:IsA("RemoteFunction")) then
        return nil, "không thấy remote " .. CONFIG.COMM_REMOTE
    end
    return remote
end

local function getOwnedFruits()
    local list = {}
    local containers = { player:FindFirstChildOfClass("Backpack"), player.Character }
    for i = 1, 2 do
        local container = containers[i]
        if container then
            for _, tool in ipairs(container:GetChildren()) do
                if tool:IsA("Tool") and nameIsFruit(tool.Name) then
                    table.insert(list, tool)
                end
            end
        end
    end
    return list
end

local function storeFruit(remote, tool)
    local tries = attempts[tool] or 0
    if tries >= CONFIG.MAX_STORE_ATTEMPTS then return end
    attempts[tool] = tries + 1

    local originalName = tool:GetAttribute(CONFIG.NAME_ATTRIBUTE)
    if type(originalName) ~= "string" or originalName == "" then
        attempts[tool] = CONFIG.MAX_STORE_ATTEMPTS
        notify("Không cất được", tool.Name .. ": thiếu attribute " .. CONFIG.NAME_ATTRIBUTE)
        return
    end

    local ok, result = pcall(function()
        return remote:InvokeServer(CONFIG.STORE_ACTION, originalName, tool)
    end)
    task.wait(0.5)

    local parent = tool.Parent
    local stillOwned = parent ~= nil
        and (parent == player.Character or parent == player:FindFirstChildOfClass("Backpack"))

    if ok and not stillOwned then
        notify("Đã cất vào kho", tool.Name)
    else
        warn("[FruitFinder] StoreFruit:", tool.Name, ok, tostring(result))
        if attempts[tool] >= CONFIG.MAX_STORE_ATTEMPTS then
            notify("Không cất được", tool.Name .. " (kho đầy / đã có / remote đổi)")
        end
    end
end

-- ===== DEBUG: dùng khi ESP không thấy trái =====
local function debugDump()
    print("[FruitFinder] PlaceId:", game.PlaceId)
    for _, obj in ipairs(workspace:GetChildren()) do
        if nameIsFruit(obj.Name) then
            print("  workspace:", obj.Name, obj.ClassName, "Handle=", getHandle(obj) ~= nil)
        end
    end
    for _, tool in ipairs(getOwnedFruits()) do
        print("  owned:", tool.Name, CONFIG.NAME_ATTRIBUTE, "=", tostring(tool:GetAttribute(CONFIG.NAME_ATTRIBUTE)))
    end
    local _, err = getCommRemote()
    print("  remote:", err or "OK")
    notify("Debug", "Đã in ra console (F9 hoặc /console)")
end

-- ===== UI (kéo được bằng chuột hoặc ngón tay) =====
local screen = Instance.new("ScreenGui")
screen.Name = "FruitFinderUI"
screen.ResetOnSpawn = false

local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(210, 232)
frame.Position = UDim2.new(0, 20, 0.25, 0)
frame.BackgroundColor3 = Color3.fromRGB(28, 28, 34)
frame.ClipsDescendants = true
frame.Parent = screen
Instance.new("UICorner").Parent = frame

local function makeButton(text, x, y, width, onClick)
    local button = Instance.new("TextButton")
    button.Position = UDim2.fromOffset(x, y)
    button.Size = UDim2.fromOffset(width, 30)
    button.BackgroundColor3 = Color3.fromRGB(55, 55, 66)
    button.TextColor3 = Color3.new(1, 1, 1)
    button.Font = Enum.Font.Gotham
    button.TextSize = 14
    button.Text = text
    button.Parent = frame
    Instance.new("UICorner").Parent = button
    button.Activated:Connect(function() onClick(button) end)
    return button
end

local title = Instance.new("TextLabel")
title.Size = UDim2.fromOffset(134, 30)
title.Position = UDim2.fromOffset(8, 2)
title.BackgroundTransparency = 1
title.TextColor3 = Color3.new(1, 1, 1)
title.Font = Enum.Font.GothamBold
title.TextSize = 14
title.TextXAlignment = Enum.TextXAlignment.Left
title.Text = "Fruit Finder"
title.Active = true
title.Parent = frame

local function makeToggle(text, key, y, canEnable)
    local function caption() return text .. ": " .. (state[key] and "BẬT" or "TẮT") end
    makeButton(caption(), 8, y, 194, function(button)
        if not state[key] and canEnable then
            local ok, err = canEnable()
            if not ok then notify("Không bật được", err) return end
        end
        state[key] = not state[key]
        button.Text = caption()
        if key == "store" and state.store then attempts = setmetatable({}, { __mode = "k" }) end
    end)
end

makeToggle("ESP trái", "esp", 36)
makeToggle("Thông báo", "notify", 70)
makeToggle("Tự cất kho", "store", 104, function()
    local remote, err = getCommRemote()
    return remote ~= nil, err
end)
makeButton("Debug", 8, 138, 194, debugDump)

statusLabel = Instance.new("TextLabel")
statusLabel.Position = UDim2.fromOffset(8, 174)
statusLabel.Size = UDim2.fromOffset(194, 52)
statusLabel.BackgroundTransparency = 1
statusLabel.TextColor3 = Color3.fromRGB(200, 200, 200)
statusLabel.Font = Enum.Font.Gotham
statusLabel.TextSize = 12
statusLabel.TextWrapped = true
statusLabel.Text = "Đang quét..."
statusLabel.Parent = frame

local collapsed = false
makeButton("–", 144, 2, 28, function()
    collapsed = not collapsed
    frame.Size = UDim2.fromOffset(210, collapsed and 34 or 232)
end)

local function stop()
    state.alive = false
    for _, connection in ipairs(connections) do connection:Disconnect() end
    screen:Destroy()
    espFolder:Destroy()
    markers = {}
    env.FruitFinder = nil
end
makeButton("X", 176, 2, 28, stop)

local dragInput, dragStart, startPos
table.insert(connections, title.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
        dragInput, dragStart, startPos = input, input.Position, frame.Position
    end
end))
table.insert(connections, UserInputService.InputChanged:Connect(function(input)
    if not dragInput then return end
    local isMouse = dragInput.UserInputType == Enum.UserInputType.MouseButton1
        and input.UserInputType == Enum.UserInputType.MouseMovement
    if input == dragInput or isMouse then
        local delta = input.Position - dragStart
        frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X,
            startPos.Y.Scale, startPos.Y.Offset + delta.Y)
    end
end))
table.insert(connections, UserInputService.InputEnded:Connect(function(input)
    if input == dragInput or input.UserInputType == Enum.UserInputType.MouseButton1 then
        dragInput = nil
    end
end))

screen.Parent = guiRoot
env.FruitFinder = { stop = stop }

-- ===== VÒNG LẶP =====
task.spawn(function()
    while state.alive do
        local ok, err = pcall(scan)
        if not ok then warn("[FruitFinder] scan:", err) end
        task.wait(CONFIG.SCAN_INTERVAL)
    end
end)

task.spawn(function()
    while state.alive do
        if state.store then
            local remote = getCommRemote()
            if remote then
                for _, tool in ipairs(getOwnedFruits()) do
                    if not (state.alive and state.store) then break end
                    local ok, err = pcall(storeFruit, remote, tool)
                    if not ok then warn("[FruitFinder] store:", err) end
                end
            end
        end
        task.wait(CONFIG.STORE_INTERVAL)
    end
end)

if not CONFIG.KNOWN_PLACE_IDS[game.PlaceId] then
    notify("Lưu ý", "PlaceId " .. game.PlaceId .. " không có trong danh sách đã biết")
end
notify("Fruit Finder", "Đã tải. Tự cất kho đang TẮT.")
