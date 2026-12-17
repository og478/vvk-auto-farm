-- DRILL CITY ALL-IN-ONE INSTALLER
-- Paste this whole file into Studio's Command Bar (View > Command Bar), press Enter once.
-- Do this while NOT in Play mode.

local function install(className, name, parent, source)
	local old = parent:FindFirstChild(name)
	if old then old:Destroy() end
	local s = Instance.new(className)
	s.Name = name
	s.Source = source
	s.Parent = parent
end

install("Script", "DrillCityJobs", game:GetService("ServerScriptService"), [==[
-- Script in ServerScriptService. Replaces the old one (don't run both).
-- Saving needs a published place and Studio Access to API Services.

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")

local MIXTAPE_PAY = 150
local REGULAR_PAY = 2600
local GOLDEN_PAY = 3600
local ORDER_PAY = 300

-- seconds after dropping the batch
local REGULAR_AT = 40
local GOLDEN_AT = 55
local BURNT_AT = 75

local storeOk, store = pcall(function()
	return DataStoreService:GetDataStore("CashV1")
end)
if not storeOk then
	warn("Saving is off: " .. tostring(store))
	store = nil
end

local loaded = {}
local carrying = {} -- [player] = { item = "mixtape" | "potatoes" | "frying" | "fries" }

-- shows the player what they're holding
local function setItem(player, item, label)
	carrying[player] = item and { item = item } or nil

	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	if not head then return end

	local old = head:FindFirstChild("CarryTag")
	if old then old:Destroy() end
	if not item then return end

	local gui = Instance.new("BillboardGui")
	gui.Name = "CarryTag"
	gui.Size = UDim2.fromOffset(160, 30)
	gui.StudsOffset = Vector3.new(0, 2.5, 0)

	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.TextColor3 = Color3.new(1, 1, 1)
	text.TextStrokeTransparency = 0
	text.TextScaled = true
	text.Text = label
	text.Parent = gui
	gui.Parent = head
end

local function holding(player)
	return carrying[player] and carrying[player].item
end

local function pay(player, amount)
	local stats = player:FindFirstChild("leaderstats")
	if not stats then return false end
	stats.Cash.Value += amount
	return true
end

local stations = {}

local function makeStation(name, position, color, actionText, onUse)
	local part = Instance.new("Part")
	part.Name = name
	part.Size = Vector3.new(6, 4, 6)
	part.Position = position
	part.Color = color
	part.Anchored = true
	part.CanCollide = false -- so auto farm can't get stuck on a block
	part.Parent = workspace

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = actionText
	prompt.ObjectText = name
	prompt.HoldDuration = 1
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
	prompt.Triggered:Connect(onUse)
	stations[name] = { part = part, use = onUse }
end

-- mixtape job
makeStation("Studio", Vector3.new(20, 2, 0), Color3.fromRGB(200, 30, 30), "Pick up mixtape", function(player)
	if holding(player) then return end
	setItem(player, "mixtape", "Mixtape")
end)

makeStation("Record Shop", Vector3.new(-60, 2, 0), Color3.fromRGB(30, 30, 30), "Deliver mixtape", function(player)
	if holding(player) == "mixtape" and pay(player, MIXTAPE_PAY) then
		setItem(player, nil)
	end
end)

-- fry job: potatoes -> fryer -> counter
makeStation("Potato Crate", Vector3.new(20, 2, 30), Color3.fromRGB(150, 110, 60), "Grab potatoes", function(player)
	if holding(player) then return end
	setItem(player, "potatoes", "Potatoes")
end)

local function setLabel(player, label)
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	local tag = head and head:FindFirstChild("CarryTag")
	local text = tag and tag:FindFirstChildOfClass("TextLabel")
	if text then text.Text = label end
end

makeStation("Fryer", Vector3.new(0, 2, 30), Color3.fromRGB(120, 120, 130), "Drop / pull fries", function(player)
	local item = holding(player)

	if item == "potatoes" then
		setItem(player, "frying", "Oil: pale")
		local batch = carrying[player]
		batch.started = os.clock()

		local function stage(delaySeconds, label)
			task.delay(delaySeconds, function()
				if carrying[player] == batch then setLabel(player, label) end
			end)
		end
		stage(REGULAR_AT, "Fries ready (light yellow)")
		stage(GOLDEN_AT, "GOLDEN! Pull now (dark yellow)")
		stage(BURNT_AT, "Burnt")

	elseif item == "frying" then
		local elapsed = os.clock() - carrying[player].started
		if elapsed < REGULAR_AT then return end -- still raw, keep cooking

		if elapsed >= BURNT_AT then
			setItem(player, nil) -- batch ruined
		elseif elapsed >= GOLDEN_AT then
			setItem(player, "golden", "Golden Fries")
		else
			setItem(player, "fries", "Regular Fries")
		end
	end
end)

makeStation("Fry Counter", Vector3.new(-20, 2, 30), Color3.fromRGB(230, 190, 40), "Sell fries", function(player)
	local item = holding(player)
	local amount = (item == "golden" and GOLDEN_PAY) or (item == "fries" and REGULAR_PAY)
	if amount and pay(player, amount) then
		setItem(player, nil)
	end
end)

-- chicken shop job: take order -> get meal -> serve
makeStation("Customer", Vector3.new(20, 2, 60), Color3.fromRGB(60, 120, 220), "Take order / serve", function(player)
	local item = holding(player)
	if not item then
		setItem(player, "order", "Order: chicken meal")
	elseif item == "meal" and pay(player, ORDER_PAY) then
		setItem(player, nil)
	end
end)

makeStation("Chicken Kitchen", Vector3.new(-10, 2, 60), Color3.fromRGB(220, 60, 60), "Make meal", function(player)
	if holding(player) ~= "order" then return end
	setItem(player, "meal", "Chicken meal")
end)

-- auto fry farm (toggled by the TTK GUI)
local remote = Instance.new("RemoteEvent")
remote.Name = "AutoFryToggle"
remote.Parent = game:GetService("ReplicatedStorage")

local farming = {} -- [player] = token for the running loop

local function walkAndUse(player, token, name)
	local station = stations[name]
	while farming[player] == token do
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not (humanoid and root) or humanoid.Health <= 0 then return false end

		local offset = root.Position - station.part.Position
		if Vector3.new(offset.X, 0, offset.Z).Magnitude <= 5 then
			station.use(player)
			return true
		end
		humanoid:MoveTo(station.part.Position)
		task.wait(0.2)
	end
	return false
end

local function farmCycle(player, token)
	setItem(player, nil)
	if not walkAndUse(player, token, "Potato Crate") then return end
	if not walkAndUse(player, token, "Fryer") then return end

	local batch = carrying[player]
	if not batch or batch.item ~= "frying" then return end
	while os.clock() - batch.started < GOLDEN_AT + 1 do
		if farming[player] ~= token or carrying[player] ~= batch then return end
		task.wait(0.5)
	end

	if not walkAndUse(player, token, "Fryer") then return end
	walkAndUse(player, token, "Fry Counter")
end

remote.OnServerEvent:Connect(function(player, on)
	if on ~= true then
		farming[player] = nil
		return
	end
	if farming[player] then return end

	local token = {}
	farming[player] = token
	task.spawn(function()
		while farming[player] == token and player.Parent do
			farmCycle(player, token)
			task.wait(1)
		end
	end)
end)

-- player data
local function onJoin(player)
	player.CharacterRemoving:Connect(function()
		carrying[player] = nil
	end)

	local ok, saved = false, nil
	if store then
		ok, saved = pcall(function()
			return store:GetAsync(tostring(player.UserId))
		end)
		if not ok then warn("Cash load failed for " .. player.Name .. ": " .. tostring(saved)) end
	end
	if not player.Parent then return end -- left while loading

	local stats = Instance.new("Folder")
	stats.Name = "leaderstats"

	local cash = Instance.new("IntValue")
	cash.Name = "Cash"
	cash.Value = (ok and saved) or 0
	cash.Parent = stats
	stats.Parent = player

	-- never save over data that failed to load
	loaded[player] = ok or nil
end

local function save(player)
	if not loaded[player] then return end
	local ok, err = pcall(function()
		store:SetAsync(tostring(player.UserId), player.leaderstats.Cash.Value)
	end)
	if not ok then warn("Cash save failed: " .. tostring(err)) end
end

Players.PlayerAdded:Connect(onJoin)
for _, player in Players:GetPlayers() do
	task.spawn(onJoin, player)
end

Players.PlayerRemoving:Connect(function(player)
	save(player)
	farming[player] = nil
	loaded[player] = nil
	carrying[player] = nil
end)

game:BindToClose(function()
	for _, player in Players:GetPlayers() do
		save(player)
	end
end)
]==])

install("LocalScript", "TTKFryAutoFarm", game:GetService("StarterPlayer").StarterPlayerScripts, [==[
-- TTK FRY AUTO FARM
-- LocalScript in StarterPlayer > StarterPlayerScripts

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer
local remote = ReplicatedStorage:WaitForChild("AutoFryToggle")

local gui = Instance.new("ScreenGui")
gui.Name = "TTKFryAutoFarm"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(300, 220)
frame.Position = UDim2.new(0.5, -150, 0.5, -110)
frame.BackgroundColor3 = Color3.fromRGB(15, 15, 18)
frame.Parent = gui
Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 12)

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(255, 20, 45)
stroke.Thickness = 2
stroke.Parent = frame

local function makeLabel(text, y, height, color, size, font)
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 0, height)
	label.Position = UDim2.fromOffset(0, y)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = color
	label.TextSize = size
	label.Font = font
	label.Parent = frame
	return label
end

makeLabel("TTK | FRY AUTO FARM", 0, 45, Color3.fromRGB(255, 30, 50), 19, Enum.Font.GothamBold)
local status = makeLabel("Status: STOPPED", 55, 35, Color3.new(1, 1, 1), 15, Enum.Font.Gotham)

local function makeButton(name, y, color)
	local button = Instance.new("TextButton")
	button.Size = UDim2.new(0.8, 0, 0, 40)
	button.Position = UDim2.new(0.1, 0, 0, y)
	button.BackgroundColor3 = color
	button.Text = name
	button.TextColor3 = Color3.new(1, 1, 1)
	button.TextSize = 15
	button.Font = Enum.Font.GothamBold
	button.Parent = frame
	Instance.new("UICorner", button).CornerRadius = UDim.new(0, 8)
	return button
end

local start = makeButton("START FARM", 105, Color3.fromRGB(180, 15, 35))
local stop = makeButton("STOP FARM", 155, Color3.fromRGB(45, 45, 50))

start.Activated:Connect(function()
	remote:FireServer(true)
	status.Text = "Status: FARMING"
end)

stop.Activated:Connect(function()
	remote:FireServer(false)
	status.Text = "Status: STOPPED"
end)
]==])

print("Drill City installed")
