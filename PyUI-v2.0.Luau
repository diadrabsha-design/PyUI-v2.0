--====================================================================
-- PyUI v2.0 | High-Control, Mobile-First, Stealth & Physics UI Engine
--====================================================================

-- [1] طبقة العزل والأمان (أسلوب Rayfield - بدون hooks أو namecall أو _G)
local function optional(fn)
	return (typeof(fn) == "function") and fn or nil
end

local cloneRef = optional(cloneref)
local getHui = optional(gethui)
local getEnv = optional(getgenv)

local function getService(name)
	local s = game:GetService(name)
	return cloneRef and cloneRef(s) or s
end

local Players = getService("Players")
local TweenService = getService("TweenService")
local UserInputService = getService("UserInputService")
local CoreGui = getService("CoreGui")
local RunService = getService("RunService")
local Workspace = getService("Workspace")

local function RandomString(len)
	local chars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
	local buf = table.create(len)
	for i = 1, len do
		local r = math.random(1, #chars)
		buf[i] = string.sub(chars, r, r)
	end
	return table.concat(buf)
end

local function CreateMaid()
	local tasks = {}
	return {
		Give = function(_, item)
			if item ~= nil then
				table.insert(tasks, item)
			end
			return item
		end,
		Clean = function(_)
			for i = #tasks, 1, -1 do
				local item = tasks[i]
				tasks[i] = nil
				if typeof(item) == "RBXScriptConnection" then
					if item.Connected then item:Disconnect() end
				elseif typeof(item) == "Instance" then
					pcall(item.Destroy, item)
				elseif typeof(item) == "Tween" then
					pcall(item.Cancel, item)
				elseif typeof(item) == "function" then
					pcall(item)
				end
			end
		end,
	}
end

-- تثبيت الواجهة بأمان (يدعم AutoExec و Delta و Studio)
local function MountSecureUI(screenGui)
	if not game:IsLoaded() then
		pcall(function() game.Loaded:Wait() end)
	end

	if not RunService:IsStudio() then
		if getHui then
			local ok, hui = pcall(getHui)
			if ok and typeof(hui) == "Instance" then
				screenGui.Parent = hui
				return
			end
		end
		local protectGui = (typeof(syn) == "table" and optional(syn.protect_gui)) or optional(protect_gui)
		if protectGui then
			pcall(protectGui, screenGui)
		end
		local ok = pcall(function()
			screenGui.Parent = CoreGui:FindFirstChild("RobloxGui") or CoreGui
		end)
		if ok then return end
	end

	local lp = Players.LocalPlayer
	if not lp then
		local ok = pcall(function()
			Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
		end)
		if ok then lp = Players.LocalPlayer end
	end
	if lp then
		screenGui.Parent = lp:WaitForChild("PlayerGui")
	end
end

-- [2] الثيم الافتراضي (Python Slate / CustomTkinter / Qt)
local DefaultTheme = {
	Bg = Color3.fromHex("#0F1117"),
	Surface = Color3.fromHex("#161922"),
	Elevated = Color3.fromHex("#1E222D"),
	Border = Color3.fromHex("#2B3140"),
	Accent = Color3.fromHex("#3B82F6"),
	Success = Color3.fromHex("#10B981"),
	Warning = Color3.fromHex("#F59E0B"),
	Danger = Color3.fromHex("#EF4444"),
	Text = Color3.fromHex("#E2E8F0"),
	Muted = Color3.fromHex("#64748B"),
	Font = Enum.Font.RobotoMono,
	FontBody = Enum.Font.GothamMedium,
	Radius = 6,
}

local PyUI = {}
local WidgetRegistry = {}

-- جدول ضعيف لربط العناصر بغلاف الظل الخاص بها دون إرجاع الغلاف للمستخدم
local WrapperOf = setmetatable({}, { __mode = "k" })

-- [3] محرك الفيزياء عند الطلب (جداول مرجعية ضعيفة = صفر تصادم + صفر استهلاك في الخمول)
local ActiveSprings = setmetatable({}, { __mode = "k" })
local SpringConn = nil

local function stepNumber(cur, tgt, vel, stiff, damp, dt)
	local force = -stiff * (cur - tgt) - damp * vel
	local newVel = vel + force * dt
	local newCur = cur + newVel * dt
	if math.abs(tgt - newCur) < 0.004 and math.abs(newVel) < 0.004 then
		return tgt, 0, true
	end
	return newCur, newVel, false
end

local function ensureSpringLoop()
	if SpringConn then return end
	SpringConn = RunService.RenderStepped:Connect(function(dt)
		local cdt = math.min(dt, 0.05)
		local hasAny = false

		for obj, propsMap in pairs(ActiveSprings) do
			if not obj or not obj.Parent then
				ActiveSprings[obj] = nil
				continue
			end

			local objHasRemaining = false
			for prop, sp in pairs(propsMap) do
				local cur = obj[prop]
				local done = false

				if typeof(sp.target) == "UDim2" then
					local xs, vxs, d1 = stepNumber(cur.X.Scale, sp.target.X.Scale, sp.vel.xs, sp.stiff, sp.damp, cdt)
					local xo, vxo, d2 = stepNumber(cur.X.Offset, sp.target.X.Offset, sp.vel.xo, sp.stiff, sp.damp, cdt)
					local ys, vys, d3 = stepNumber(cur.Y.Scale, sp.target.Y.Scale, sp.vel.ys, sp.stiff, sp.damp, cdt)
					local yo, vyo, d4 = stepNumber(cur.Y.Offset, sp.target.Y.Offset, sp.vel.yo, sp.stiff, sp.damp, cdt)
					sp.vel = { xs = vxs, xo = vxo, ys = vys, yo = vyo }
					obj[prop] = UDim2.new(xs, xo, ys, yo)
					done = d1 and d2 and d3 and d4
				elseif typeof(sp.target) == "number" then
					local val, v, d = stepNumber(cur, sp.target, sp.vel, sp.stiff, sp.damp, cdt)
					sp.vel = v
					obj[prop] = val
					done = d
				end

				if done then
					propsMap[prop] = nil
				else
					objHasRemaining = true
					hasAny = true
				end
			end

			if not objHasRemaining then
				ActiveSprings[obj] = nil
			end
		end

		if not hasAny and SpringConn then
			SpringConn:Disconnect()
			SpringConn = nil
		end
	end)
end

function PyUI.spring(obj, prop, target, stiffness, damping, lowPower)
	if not obj or not obj.Parent then return end
	if lowPower then
		pcall(function() obj[prop] = target end)
		return
	end

	local propsMap = ActiveSprings[obj]
	if not propsMap then
		propsMap = {}
		ActiveSprings[obj] = propsMap
	end

	local zeroVel = (typeof(target) == "UDim2") and { xs = 0, xo = 0, ys = 0, yo = 0 } or 0
	local existing = propsMap[prop]

	propsMap[prop] = {
		target = target,
		vel = existing and existing.vel or zeroVel,
		stiff = stiffness or 260,
		damp = damping or 22,
	}
	ensureSpringLoop()
end

-- [4] محرك الظل الواقعي (Gaussian Approximation + Specular Rim)
function PyUI.createShadowLayer(container, elevation, radius, zIndex)
	local elev = math.clamp(elevation or 2, 1, 5)
	local r = radius or 6

	local holder = Instance.new("Frame")
	holder.Name = RandomString(6)
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.fromScale(1, 1)
	holder.Position = UDim2.fromOffset(0, elev * 2)
	holder.ZIndex = zIndex or 1
	holder.Parent = container

	local layers = {
		{ spread = elev * 4,  alpha = 0.85 },
		{ spread = elev * 8,  alpha = 0.90 },
		{ spread = elev * 13, alpha = 0.95 },
	}

	for _, l in ipairs(layers) do
		local s = Instance.new("Frame")
		s.Name = RandomString(4)
		s.AnchorPoint = Vector2.new(0.5, 0.5)
		s.Position = UDim2.fromScale(0.5, 0.5)
		s.Size = UDim2.new(1, l.spread, 1, l.spread)
		s.BackgroundColor3 = Color3.new(0, 0, 0)
		s.BackgroundTransparency = l.alpha
		s.BorderSizePixel = 0
		s.ZIndex = holder.ZIndex
		s.Parent = holder
		Instance.new("UICorner", s).CornerRadius = UDim.new(0, r + (l.spread * 0.35))
	end

	return holder
end

-- [5] الحالة التفاعلية المتقدمة (State + Map + Sync فوري)
function PyUI.state(initialValue)
	local value = initialValue
	local listeners = {}
	local nextId = 0

	local function setVal(newValue)
		if newValue ~= value then
			value = newValue
			for _, fn in pairs(listeners) do
				local ok, err = pcall(fn, value)
				if not ok then warn("[PyUI State]:", err) end
			end
		end
	end

	local obj = {}
	function obj:get() return value end
	function obj:set(v) setVal(v) end

	-- تنفيذ فوري عند الربط (بدون تأخير Frame واحد)
	function obj:on(fn)
		nextId += 1
		local id = nextId
		listeners[id] = fn
		pcall(fn, value)
		return function()
			listeners[id] = nil
		end
	end

	-- تحويل قيمة State إلى State جديد تلقائياً (يختصر كتابة الكود!)
	function obj:map(transformFn)
		local derived = PyUI.state(transformFn(value))
		local unsub = obj:on(function(v)
			derived:set(transformFn(v))
		end)
		derived._unsubParent = unsub
		return derived
	end

	return setmetatable(obj, {
		__call = function(_, newVal)
			if newVal ~= nil then
				setVal(newVal)
			end
			return value
		end,
	})
end

-- [6] دالة el الشاملة (تحويل أنواع ذكي + Wrapper للظل + Tactile على الكل)
local SPECIAL_KEYS = {
	Radius = true, Stroke = true, Pad = true, Layout = true, Gap = true,
	Shadow = true, Tactile = true, LowPower = true, Children = true, OnClick = true,
}

local TEXT_PROPS = { Text = true, PlaceholderText = true }

function PyUI.el(className, props, maid)
	local p = props or {}
	local inst = Instance.new(className)
	inst.Name = p.Name or RandomString(8)

	local lowPower = p.LowPower == true
	local targetParent = p.Parent
	local visualRoot = inst

	if p.Shadow and not lowPower and inst:IsA("GuiObject") then
		local elev = (typeof(p.Shadow) == "number") and p.Shadow or 2
		local wrapper = Instance.new("Frame")
		wrapper.Name = RandomString(6)
		wrapper.BackgroundTransparency = 1
		wrapper.Size = p.Size or UDim2.new(1, 0, 0, 34)
		if p.Position then wrapper.Position = p.Position end
		if p.AnchorPoint then wrapper.AnchorPoint = p.AnchorPoint end
		if p.LayoutOrder then wrapper.LayoutOrder = p.LayoutOrder end

		PyUI.createShadowLayer(wrapper, elev, p.Radius or 6, 1)

		inst.ZIndex = 2
		inst.Size = UDim2.fromScale(1, 1)
		inst.Position = UDim2.fromScale(0, 0)
		inst.AnchorPoint = Vector2.new(0, 0)
		inst.Parent = wrapper

		WrapperOf[inst] = wrapper
		visualRoot = wrapper
	end

	if p.Radius then
		Instance.new("UICorner", inst).CornerRadius = UDim.new(0, p.Radius)
	end
	if p.Stroke then
		local st = Instance.new("UIStroke", inst)
		st.Color = p.Stroke
		st.Thickness = 1
	end
	if p.Pad then
		local pad = Instance.new("UIPadding", inst)
		local u = UDim.new(0, p.Pad)
		pad.PaddingTop, pad.PaddingBottom, pad.PaddingLeft, pad.PaddingRight = u, u, u, u
	end
	if p.Layout then
		local l = Instance.new("UIListLayout", inst)
		l.FillDirection = (p.Layout == "H") and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical
		l.Padding = UDim.new(0, p.Gap or 6)
		l.SortOrder = Enum.SortOrder.LayoutOrder
	end

	-- تطبيق Tactile على visualRoot ليتحرك العنصر وظله معاً!
	if p.Tactile and inst:IsA("GuiButton") then
		local scale = Instance.new("UIScale")
		scale.Name = RandomString(6)
		scale.Parent = visualRoot

		local activeTouch = nil
		local c1 = inst.InputBegan:Connect(function(inp)
			if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
				activeTouch = inp
				PyUI.spring(scale, "Scale", 0.95, 380, 24, lowPower)
			end
		end)
		local c2 = inst.InputEnded:Connect(function(inp)
			if (activeTouch and inp == activeTouch) or inp.UserInputType == Enum.UserInputType.MouseButton1 then
				activeTouch = nil
				PyUI.spring(scale, "Scale", 1.0, 320, 16, lowPower)
			end
		end)
		if maid then maid:Give(c1); maid:Give(c2) end
	end

	for k, v in pairs(p) do
		if SPECIAL_KEYS[k] then continue end
		if visualRoot ~= inst and (k == "Parent" or k == "Size" or k == "Position" or k == "AnchorPoint" or k == "LayoutOrder") then
			continue
		end

		if typeof(v) == "table" and typeof(v.on) == "function" then
			local unsub = v:on(function(newVal)
				if inst and inst.Parent then
					local finalVal = TEXT_PROPS[k] and tostring(newVal) or newVal
					pcall(function() inst[k] = finalVal end)
				end
			end)
			if maid then maid:Give(unsub) end
		else
			local finalVal = TEXT_PROPS[k] and tostring(v) or v
			pcall(function() inst[k] = finalVal end)
		end
	end

	if p.Children and typeof(p.Children) == "table" then
		for _, child in ipairs(p.Children) do
			if typeof(child) == "Instance" then
				(WrapperOf[child] or child).Parent = inst
			end
		end
	end

	if p.OnClick and typeof(p.OnClick) == "function" and inst:IsA("GuiButton") then
		local conn = inst.MouseButton1Click:Connect(function()
			task.spawn(pcall, p.OnClick, inst)
		end)
		if maid then maid:Give(conn) end
	end

	if visualRoot ~= inst and targetParent then
		visualRoot.Parent = targetParent
	end
	if maid and not targetParent then
		maid:Give(visualRoot)
	end

	return inst
end

function PyUI.register(name, builder)
	WidgetRegistry[name] = builder
end

-- [7] منشئ النافذة الرئيسية المتكامل
function PyUI.window(config)
	config = config or {}
	local theme = config.theme or DefaultTheme
	local lowPower = config.low_power == true
	local toggleKey = config.toggle_key or Enum.KeyCode.RightControl
	local maid = CreateMaid()
	local isDestroyed = false

	-- منع التكرار فقط إذا طلب المطور id محدد (وبدون لمس _G نهائياً)
	local env = getEnv and getEnv() or nil
	local sentinelKey = (env and config.id) and ("PyUI_" .. tostring(config.id)) or nil
	if sentinelKey and typeof(env[sentinelKey]) == "function" then
		pcall(env[sentinelKey])
	end

	local function animate(obj, props, dur)
		if lowPower then
			for k, v in pairs(props) do
				pcall(function() obj[k] = v end)
			end
			return
		end
		TweenService:Create(obj, TweenInfo.new(dur or 0.16, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), props):Play()
	end

	local function getViewport()
		local cam = Workspace.CurrentCamera
		return cam and cam.ViewportSize or Vector2.new(1280, 720)
	end

	local function computeWindowSize()
		local vp = getViewport()
		local w = math.clamp(math.floor(vp.X * 0.78), 300, 660)
		local h = math.clamp(math.floor(vp.Y * 0.78), 210, 440)
		return w, h
	end

	local ScreenGui = Instance.new("ScreenGui")
	ScreenGui.Name = RandomString(16)
	ScreenGui.ResetOnSpawn = false
	ScreenGui.IgnoreGuiInset = true
	ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	ScreenGui.DisplayOrder = 100
	maid:Give(ScreenGui)
	MountSecureUI(ScreenGui)

	local initW, initH = computeWindowSize()
	local initVp = getViewport()

	-- حاوية النافذة (تتحرك وتتحجّم دائماً بالبكسل المقيّد لمنع خلل Scale/Offset)
	local WindowRoot = Instance.new("Frame")
	WindowRoot.Name = RandomString(10)
	WindowRoot.AnchorPoint = Vector2.new(0.5, 0.5)
	WindowRoot.Position = UDim2.fromOffset(initVp.X * 0.5, initVp.Y * 0.5)
	WindowRoot.Size = lowPower and UDim2.fromOffset(initW, initH) or UDim2.fromOffset(initW * 0.9, initH * 0.9)
	WindowRoot.BackgroundTransparency = 1
	WindowRoot.Parent = ScreenGui

	if not lowPower then
		PyUI.createShadowLayer(WindowRoot, 4, theme.Radius, 1)
		PyUI.spring(WindowRoot, "Size", UDim2.fromOffset(initW, initH), 260, 20, false)
	end

	local MainBody = Instance.new("Frame")
	MainBody.Name = RandomString(8)
	MainBody.Size = UDim2.fromScale(1, 1)
	MainBody.BackgroundColor3 = theme.Bg
	MainBody.BorderSizePixel = 0
	MainBody.ZIndex = 2
	MainBody.Active = true -- يحجب النقر على MainBody فقط وليس منطقة الظل
	MainBody.ClipsDescendants = true
	MainBody.Parent = WindowRoot
	Instance.new("UICorner", MainBody).CornerRadius = UDim.new(0, theme.Radius)

	local bodyStroke = Instance.new("UIStroke", MainBody)
	bodyStroke.Color = theme.Border
	bodyStroke.Thickness = 1

	-- شريط العنوان (بدون أزرار بداخله لتجنب تسرب أحداث اللمس!)
	local Topbar = Instance.new("Frame")
	Topbar.Name = RandomString(6)
	Topbar.Size = UDim2.new(1, 0, 0, 36)
	Topbar.BackgroundColor3 = theme.Surface
	Topbar.BorderSizePixel = 0
	Topbar.ZIndex = 2
	Topbar.Active = true
	Topbar.Parent = MainBody

	local TopLine = Instance.new("Frame")
	TopLine.Size = UDim2.new(1, 0, 0, 1)
	TopLine.Position = UDim2.new(0, 0, 1, -1)
	TopLine.BackgroundColor3 = theme.Border
	TopLine.BorderSizePixel = 0
	TopLine.Parent = Topbar

	local TitleLabel = Instance.new("TextLabel")
	TitleLabel.Size = UDim2.new(1, -80, 1, 0)
	TitleLabel.Position = UDim2.fromOffset(12, 0)
	TitleLabel.BackgroundTransparency = 1
	TitleLabel.Text = "> " .. (config.title or "app.py")
	TitleLabel.TextColor3 = theme.Text
	TitleLabel.Font = theme.Font
	TitleLabel.TextSize = 13
	TitleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	TitleLabel.TextXAlignment = Enum.TextXAlignment.Left
	TitleLabel.Parent = Topbar

	-- أزرار التحكم أشقاء لـ Topbar (ZIndex = 3) لمنع اختلاط النقر بالسحب
	local MinBtn = Instance.new("TextButton")
	MinBtn.Size = UDim2.fromOffset(26, 22)
	MinBtn.Position = UDim2.new(1, -62, 0, 7)
	MinBtn.BackgroundColor3 = theme.Elevated
	MinBtn.Text = "_"
	MinBtn.TextColor3 = theme.Muted
	MinBtn.Font = theme.Font
	MinBtn.TextSize = 13
	MinBtn.ZIndex = 3
	MinBtn.AutoButtonColor = false
	MinBtn.Parent = MainBody
	Instance.new("UICorner", MinBtn).CornerRadius = UDim.new(0, 4)

	local HideBtn = Instance.new("TextButton")
	HideBtn.Size = UDim2.fromOffset(26, 22)
	HideBtn.Position = UDim2.new(1, -32, 0, 7)
	HideBtn.BackgroundColor3 = theme.Elevated
	HideBtn.Text = "×"
	HideBtn.TextColor3 = theme.Muted
	HideBtn.Font = theme.Font
	HideBtn.TextSize = 14
	HideBtn.ZIndex = 3
	HideBtn.AutoButtonColor = false
	HideBtn.Parent = MainBody
	Instance.new("UICorner", HideBtn).CornerRadius = UDim.new(0, 4)

	-- زر عائم صغير للجوال/الكمبيوتر لإعادة فتح النافذة عند إخفائها كلياً
	local FloatingPill = Instance.new("TextButton")
	FloatingPill.Name = RandomString(6)
	FloatingPill.Size = UDim2.fromOffset(44, 44)
	FloatingPill.Position = UDim2.new(0, 18, 0.5, -22)
	FloatingPill.BackgroundColor3 = theme.Surface
	FloatingPill.Text = "Py"
	FloatingPill.TextColor3 = theme.Accent
	FloatingPill.Font = theme.Font
	FloatingPill.TextSize = 14
	FloatingPill.AutoButtonColor = false
	FloatingPill.Visible = false
	FloatingPill.Parent = ScreenGui
	Instance.new("UICorner", FloatingPill).CornerRadius = UDim.new(1, 0)
	local pillStroke = Instance.new("UIStroke", FloatingPill)
	pillStroke.Color = theme.Accent
	pillStroke.Thickness = 1.5

	local TabBar = Instance.new("ScrollingFrame")
	TabBar.Size = UDim2.new(1, -16, 0, 28)
	TabBar.Position = UDim2.fromOffset(8, 42)
	TabBar.BackgroundTransparency = 1
	TabBar.BorderSizePixel = 0
	TabBar.ScrollBarThickness = 0
	TabBar.ScrollingDirection = Enum.ScrollingDirection.X
	TabBar.AutomaticCanvasSize = Enum.AutomaticSize.X
	TabBar.CanvasSize = UDim2.new(0, 0, 0, 0)
	TabBar.Parent = MainBody

	local TabLayout = Instance.new("UIListLayout", TabBar)
	TabLayout.FillDirection = Enum.FillDirection.Horizontal
	TabLayout.Padding = UDim.new(0, 6)

	local PagesHolder = Instance.new("Frame")
	PagesHolder.Size = UDim2.new(1, -4, 1, -76)
	PagesHolder.Position = UDim2.fromOffset(2, 74)
	PagesHolder.BackgroundTransparency = 1
	PagesHolder.ClipsDescendants = true
	PagesHolder.Parent = MainBody

	-- حاوية الإشعارات العائمة
	local NotifyHolder = Instance.new("Frame")
	NotifyHolder.Name = RandomString(6)
	NotifyHolder.AnchorPoint = Vector2.new(1, 1)
	NotifyHolder.Position = UDim2.new(1, -14, 1, -14)
	NotifyHolder.Size = UDim2.fromOffset(250, 300)
	NotifyHolder.BackgroundTransparency = 1
	NotifyHolder.Parent = ScreenGui

	local NotifyLayout = Instance.new("UIListLayout", NotifyHolder)
	NotifyLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
	NotifyLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	NotifyLayout.Padding = UDim.new(0, 8)

	-- دالة تقييد موقع النافذة داخل الشاشة دائماً
	local function clampPosition(x, y, w, h)
		local vp = getViewport()
		local curW = w or WindowRoot.AbsoluteSize.X
		local curH = h or WindowRoot.AbsoluteSize.Y
		local clampedX = math.clamp(x, 80 - curW * 0.5, vp.X - 80 + curW * 0.5)
		local clampedY = math.clamp(y, curH * 0.5, vp.Y - 36 + curH * 0.5)
		return clampedX, clampedY
	end

	-- تصغير / تكبير سلس بدون تضارب القيود
	local minimized = false
	maid:Give(MinBtn.MouseButton1Click:Connect(function()
		minimized = not minimized
		TabBar.Visible = not minimized
		PagesHolder.Visible = not minimized
		if minimized then
			PyUI.spring(WindowRoot, "Size", UDim2.fromOffset(220, 36), 300, 22, lowPower)
			local cx, cy = clampPosition(WindowRoot.Position.X.Offset, WindowRoot.Position.Y.Offset, 220, 36)
			PyUI.spring(WindowRoot, "Position", UDim2.fromOffset(cx, cy), 300, 22, lowPower)
			MinBtn.Text = "+"
		else
			local tw, th = computeWindowSize()
			PyUI.spring(WindowRoot, "Size", UDim2.fromOffset(tw, th), 260, 20, lowPower)
			local cx, cy = clampPosition(WindowRoot.Position.X.Offset, WindowRoot.Position.Y.Offset, tw, th)
			PyUI.spring(WindowRoot, "Position", UDim2.fromOffset(cx, cy), 260, 20, lowPower)
			MinBtn.Text = "_"
		end
	end))

	-- إخفاء وإظهار كلي (للجوال والكمبيوتر)
	local isVisible = true
	local function setVisible(state)
		if isDestroyed then return end
		isVisible = state
		WindowRoot.Visible = isVisible
		FloatingPill.Visible = not isVisible
	end

	maid:Give(HideBtn.MouseButton1Click:Connect(function()
		setVisible(false)
	end))

	-- سحب أيقونة الجوال العائمة + النقر لفتح الواجهة
	do
		local pDrag, pMoved, pInput, pStart, pStartPos
		maid:Give(FloatingPill.InputBegan:Connect(function(inp)
			if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
				pDrag = true
				pMoved = false
				pInput = inp
				pStart = inp.Position
				pStartPos = FloatingPill.Position
			end
		end))
		maid:Give(UserInputService.InputChanged:Connect(function(inp)
			if not pDrag or not pInput then return end
			local isMatch = (pInput.UserInputType == Enum.UserInputType.Touch and inp == pInput)
				or (pInput.UserInputType ~= Enum.UserInputType.Touch and inp.UserInputType == Enum.UserInputType.MouseMovement)
			if isMatch then
				local delta = inp.Position - pStart
				if delta.Magnitude > 6 then pMoved = true end
				local vp = getViewport()
				local nx = math.clamp(pStartPos.X.Offset + delta.X, 8, vp.X - 52)
				local ny = math.clamp(pStartPos.Y.Scale * vp.Y + pStartPos.Y.Offset + delta.Y, 8, vp.Y - 52)
				FloatingPill.Position = UDim2.fromOffset(nx, ny)
			end
		end))
		maid:Give(UserInputService.InputEnded:Connect(function(inp)
			if not pDrag or not pInput then return end
			local isEnd = (pInput.UserInputType == Enum.UserInputType.Touch and inp == pInput)
				or (pInput.UserInputType ~= Enum.UserInputType.Touch and inp.UserInputType == Enum.UserInputType.MouseButton1)
			if isEnd then
				pDrag = false
				pInput = nil
				if not pMoved then
					setVisible(true)
				end
			end
		end))
	end

	-- اختصار الكيبورد للكمبيوتر
	maid:Give(UserInputService.InputBegan:Connect(function(inp, gpe)
		if not gpe and inp.KeyCode == toggleKey then
			setVisible(not isVisible)
		end
	end))

	-- التكيف التلقائي عند تدوير شاشة الجوال أو تغيير حجم نافذة الكمبيوتر
	local cam = Workspace.CurrentCamera
	if cam then
		maid:Give(cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			if isDestroyed then return end
			if not minimized then
				local nw, nh = computeWindowSize()
				WindowRoot.Size = UDim2.fromOffset(nw, nh)
				local cx, cy = clampPosition(WindowRoot.Position.X.Offset, WindowRoot.Position.Y.Offset, nw, nh)
				WindowRoot.Position = UDim2.fromOffset(cx, cy)
			else
				local cx, cy = clampPosition(WindowRoot.Position.X.Offset, WindowRoot.Position.Y.Offset, 220, 36)
				WindowRoot.Position = UDim2.fromOffset(cx, cy)
			end
		end))
	end

	-- سحب النافذة (عزل Multi-Touch كامل + تقييد داخل الشاشة)
	do
		local dragging = false
		local dragInput = nil
		local dragStart, startPos

		maid:Give(Topbar.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				dragging = true
				dragInput = input
				dragStart = input.Position
				startPos = WindowRoot.Position
			end
		end))

		maid:Give(UserInputService.InputChanged:Connect(function(input)
			if not dragging or not dragInput then return end
			local isMatch = (dragInput.UserInputType == Enum.UserInputType.Touch and input == dragInput)
				or (dragInput.UserInputType ~= Enum.UserInputType.Touch and input.UserInputType == Enum.UserInputType.MouseMovement)
			if isMatch then
				local delta = input.Position - dragStart
				local cx, cy = clampPosition(startPos.X.Offset + delta.X, startPos.Y.Offset + delta.Y)
				WindowRoot.Position = UDim2.fromOffset(cx, cy)
			end
		end))

		maid:Give(UserInputService.InputEnded:Connect(function(input)
			if not dragging or not dragInput then return end
			local isEnd = (dragInput.UserInputType == Enum.UserInputType.Touch and input == dragInput)
				or (dragInput.UserInputType ~= Enum.UserInputType.Touch and input.UserInputType == Enum.UserInputType.MouseButton1)
			if isEnd then
				dragging = false
				dragInput = nil
			end
		end))
	end

	local tabs = {}
	local win = {}

	local function selectTab(targetPage, targetBtn)
		for _, t in ipairs(tabs) do
			local active = (t.page == targetPage)
			t.page.Visible = active
			t.btn.BackgroundColor3 = active and theme.Accent or theme.Elevated
			t.btn.TextColor3 = active and Color3.new(1, 1, 1) or theme.Muted
		end
	end

	local function attachBuilder(container, tabCtx)
		local api = {}

		function api.add(widgetType, props)
			if isDestroyed then return nil end
			local builder = WidgetRegistry[widgetType]
			assert(builder, "[PyUI] Widget not registered: " .. tostring(widgetType))
			return builder(container, props or {}, tabCtx)
		end

		function api.custom(builderFn)
			if isDestroyed then return nil end
			local ok, res = pcall(builderFn, container, tabCtx)
			if not ok then warn("[PyUI Custom Error]:", res) end
			return res
		end

		-- حاوية أفقية متوافقة مع كل إصدارات روبلوكس (تحسب العرض تلقائياً بدون Flexbox quirks)
		function api.row(height)
			local rowGap = 6
			local rowFrame = Instance.new("Frame")
			rowFrame.Name = RandomString(6)
			rowFrame.Size = UDim2.new(1, 0, 0, height or 34)
			rowFrame.BackgroundTransparency = 1
			rowFrame.Parent = container

			local rowLayout = Instance.new("UIListLayout", rowFrame)
			rowLayout.FillDirection = Enum.FillDirection.Horizontal
			rowLayout.Padding = UDim.new(0, rowGap)
			rowLayout.SortOrder = Enum.SortOrder.LayoutOrder

			local function recalcRow()
				local items = {}
				for _, ch in ipairs(rowFrame:GetChildren()) do
					if ch:IsA("GuiObject") then
						table.insert(items, ch)
					end
				end
				local n = #items
				if n == 0 then return end
				local offsetAdjust = -((rowGap * (n - 1)) / n)
				for _, item in ipairs(items) do
					item.Size = UDim2.new(1 / n, offsetAdjust, 1, 0)
				end
			end

			maid:Give(rowFrame.ChildAdded:Connect(function() task.defer(recalcRow) end))
			maid:Give(rowFrame.ChildRemoved:Connect(function() task.defer(recalcRow) end))

			return attachBuilder(rowFrame, tabCtx)
		end

		return api
	end

	function win.tab(name)
		local tabBtn = Instance.new("TextButton")
		tabBtn.Name = RandomString(6)
		tabBtn.AutomaticSize = Enum.AutomaticSize.X
		tabBtn.Size = UDim2.fromOffset(0, 26)
		tabBtn.BackgroundColor3 = theme.Elevated
		tabBtn.Text = "  " .. name .. "  "
		tabBtn.TextColor3 = theme.Muted
		tabBtn.Font = theme.Font
		tabBtn.TextSize = 12
		tabBtn.AutoButtonColor = false
		tabBtn.Parent = TabBar
		Instance.new("UICorner", tabBtn).CornerRadius = UDim.new(0, 4)

		local page = Instance.new("ScrollingFrame")
		page.Name = RandomString(8)
		page.Size = UDim2.fromScale(1, 1)
		page.BackgroundTransparency = 1
		page.BorderSizePixel = 0
		page.ScrollBarThickness = 2
		page.ScrollBarImageColor3 = theme.Border
		page.ScrollingDirection = Enum.ScrollingDirection.Y
		page.ElasticBehavior = Enum.ElasticBehavior.WhenScrollable
		page.AutomaticCanvasSize = Enum.AutomaticSize.Y
		page.CanvasSize = UDim2.new(0, 0, 0, 0)
		page.Visible = (#tabs == 0)
		page.Parent = PagesHolder

		-- Padding يمنع قص الظلال على حواف القائمة!
		local pad = Instance.new("UIPadding", page)
		pad.PaddingLeft = UDim.new(0, 8)
		pad.PaddingRight = UDim.new(0, 10)
		pad.PaddingTop = UDim.new(0, 6)
		pad.PaddingBottom = UDim.new(0, 10)

		local pageLayout = Instance.new("UIListLayout", page)
		pageLayout.Padding = UDim.new(0, 7)
		pageLayout.SortOrder = Enum.SortOrder.LayoutOrder

		local tabCtx = {
			theme = theme,
			maid = maid,
			animate = animate,
			lowPower = lowPower,
			random = RandomString,
			isDestroyed = function() return isDestroyed end,
			setScroll = function(enabled) page.ScrollingEnabled = enabled end,
		}

		table.insert(tabs, { btn = tabBtn, page = page })
		if #tabs == 1 then selectTab(page, tabBtn) end

		maid:Give(tabBtn.MouseButton1Click:Connect(function()
			selectTab(page, tabBtn)
		end))

		return attachBuilder(page, tabCtx)
	end

	-- نظام إشعارات بظل وفيزياء واقعية
	function win.notify(nConfig)
		if isDestroyed then return end
		nConfig = nConfig or {}
		local colorMap = {
			info = theme.Accent,
			success = theme.Success,
			warn = theme.Warning,
			error = theme.Danger,
		}
		local barColor = colorMap[nConfig.type or "info"] or theme.Accent

		local cardWrap = Instance.new("Frame")
		cardWrap.Name = RandomString(6)
		cardWrap.Size = UDim2.fromOffset(240, 56)
		cardWrap.BackgroundTransparency = 1
		cardWrap.Parent = NotifyHolder

		if not lowPower then
			PyUI.createShadowLayer(cardWrap, 3, theme.Radius, 1)
		end

		local card = Instance.new("Frame")
		card.Size = UDim2.fromScale(1, 1)
		card.Position = lowPower and UDim2.fromOffset(0, 0) or UDim2.fromOffset(260, 0)
		card.BackgroundColor3 = theme.Surface
		card.BorderSizePixel = 0
		card.ZIndex = 2
		card.ClipsDescendants = true
		card.Parent = cardWrap
		Instance.new("UICorner", card).CornerRadius = UDim.new(0, theme.Radius)
		local st = Instance.new("UIStroke", card)
		st.Color = theme.Border

		local bar = Instance.new("Frame", card)
		bar.Size = UDim2.new(0, 3, 1, 0)
		bar.BackgroundColor3 = barColor
		bar.BorderSizePixel = 0

		local tLbl = Instance.new("TextLabel", card)
		tLbl.Size = UDim2.new(1, -16, 0, 20)
		tLbl.Position = UDim2.fromOffset(10, 6)
		tLbl.BackgroundTransparency = 1
		tLbl.Text = nConfig.title or "Notice"
		tLbl.TextColor3 = theme.Text
		tLbl.Font = theme.Font
		tLbl.TextSize = 12
		tLbl.TextXAlignment = Enum.TextXAlignment.Left
		tLbl.TextTruncate = Enum.TextTruncate.AtEnd

		local mLbl = Instance.new("TextLabel", card)
		mLbl.Size = UDim2.new(1, -16, 0, 24)
		mLbl.Position = UDim2.fromOffset(10, 26)
		mLbl.BackgroundTransparency = 1
		mLbl.Text = nConfig.text or ""
		mLbl.TextColor3 = theme.Muted
		mLbl.Font = theme.FontBody
		mLbl.TextSize = 11
		mLbl.TextXAlignment = Enum.TextXAlignment.Left
		mLbl.TextWrapped = true

		PyUI.spring(card, "Position", UDim2.fromOffset(0, 0), 280, 22, lowPower)

		task.delay(nConfig.duration or 3, function()
			if isDestroyed or not cardWrap.Parent then return end
			PyUI.spring(card, "Position", UDim2.fromOffset(270, 0), 280, 24, lowPower)
			task.wait(lowPower and 0.02 or 0.35)
			if cardWrap.Parent then cardWrap:Destroy() end
		end)
	end

	function win.set_title(newTitle)
		TitleLabel.Text = "> " .. tostring(newTitle)
	end

	win.set_visible = setVisible
	function win.toggle_visible() setVisible(not isVisible) end

	function win.destroy()
		if isDestroyed then return end
		isDestroyed = true
		maid:Clean()
		if sentinelKey and env[sentinelKey] == win.destroy then
			env[sentinelKey] = nil
		end
	end

	if sentinelKey then
		env[sentinelKey] = win.destroy
	end

	return win
end

--====================================================================
-- [8] المكونات الأساسية المحصنة
--====================================================================

PyUI.register("label", function(parent, props, ctx)
	return PyUI.el("TextLabel", {
		Parent = parent,
		Size = UDim2.new(1, 0, 0, props.height or 22),
		BackgroundTransparency = 1,
		Text = props.text or "Label",
		TextColor3 = props.color or ctx.theme.Muted,
		Font = ctx.theme.Font,
		TextSize = props.size or 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, ctx.maid)
end)

PyUI.register("divider", function(parent, _, ctx)
	return PyUI.el("Frame", {
		Parent = parent,
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = ctx.theme.Border,
		BorderSizePixel = 0,
	}, ctx.maid)
end)

PyUI.register("button", function(parent, props, ctx)
	return PyUI.el("TextButton", {
		Parent = parent,
		Size = UDim2.new(1, 0, 0, props.height or 34),
		BackgroundColor3 = props.accent and ctx.theme.Accent or ctx.theme.Elevated,
		Text = props.text or "Button",
		TextColor3 = props.accent and Color3.new(1, 1, 1) or ctx.theme.Text,
		Font = ctx.theme.FontBody,
		TextSize = 13,
		AutoButtonColor = false,
		Radius = ctx.theme.Radius,
		Stroke = ctx.theme.Border,
		Shadow = props.shadow,
		Tactile = true,
		LowPower = ctx.lowPower,
		OnClick = props.on_click,
	}, ctx.maid)
end)

PyUI.register("toggle", function(parent, props, ctx)
	local state = props.state or PyUI.state(props.default == true)
	local btn = PyUI.el("TextButton", {
		Parent = parent,
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundColor3 = ctx.theme.Elevated,
		Text = "",
		AutoButtonColor = false,
		Radius = ctx.theme.Radius,
		Stroke = ctx.theme.Border,
		Shadow = props.shadow,
		Tactile = true,
		LowPower = ctx.lowPower,
	}, ctx.maid)

	PyUI.el("TextLabel", {
		Parent = btn,
		Size = UDim2.new(1, -56, 1, 0),
		Position = UDim2.fromOffset(10, 0),
		BackgroundTransparency = 1,
		Text = props.text or "Toggle",
		TextColor3 = ctx.theme.Text,
		Font = ctx.theme.FontBody,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, ctx.maid)

	local badge = PyUI.el("TextLabel", {
		Parent = btn,
		Size = UDim2.fromOffset(40, 20),
		Position = UDim2.new(1, -46, 0.5, -10),
		BackgroundColor3 = state:get() and ctx.theme.Success or ctx.theme.Surface,
		Text = state:get() and "ON" or "OFF",
		TextColor3 = state:get() and Color3.new(1, 1, 1) or ctx.theme.Muted,
		Font = ctx.theme.Font,
		TextSize = 11,
		Radius = 4,
	}, ctx.maid)

	ctx.maid:Give(state:on(function(val)
		if ctx.isDestroyed() or not badge.Parent then return end
		ctx.animate(badge, { BackgroundColor3 = val and ctx.theme.Success or ctx.theme.Surface })
		badge.Text = val and "ON" or "OFF"
		badge.TextColor3 = val and Color3.new(1, 1, 1) or ctx.theme.Muted
	end))

	ctx.maid:Give(btn.MouseButton1Click:Connect(function()
		local nextVal = not state:get()
		state:set(nextVal)
		if typeof(props.on_change) == "function" then
			task.spawn(pcall, props.on_change, nextVal)
		end
	end))

	return state
end)

-- سلايدر يدعم الأرقام العشرية (step) + عزل Multi-Touch + قفل التمرير
PyUI.register("slider", function(parent, props, ctx)
	local minV = props.min or 0
	local maxV = props.max or 100
	local step = props.step or 1
	local state = props.state or PyUI.state(math.clamp(props.default or minV, minV, maxV))

	local function roundStep(raw)
		local snapped = math.floor((raw - minV) / step + 0.5) * step + minV
		snapped = math.clamp(snapped, minV, maxV)
		return tonumber(string.format("%.4f", snapped)) or snapped
	end

	local box = PyUI.el("Frame", {
		Parent = parent,
		Size = UDim2.new(1, 0, 0, 46),
		BackgroundColor3 = ctx.theme.Elevated,
		Radius = ctx.theme.Radius,
		Stroke = ctx.theme.Border,
		Shadow = props.shadow,
		LowPower = ctx.lowPower,
	}, ctx.maid)

	PyUI.el("TextLabel", {
		Parent = box,
		Size = UDim2.new(0.65, 0, 0, 20),
		Position = UDim2.fromOffset(10, 4),
		BackgroundTransparency = 1,
		Text = props.text or "Slider",
		TextColor3 = ctx.theme.Text,
		Font = ctx.theme.FontBody,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, ctx.maid)

	local valLbl = PyUI.el("TextLabel", {
		Parent = box,
		Size = UDim2.new(0.35, -10, 0, 20),
		Position = UDim2.new(0.65, 0, 0, 4),
		BackgroundTransparency = 1,
		Text = tostring(state:get()),
		TextColor3 = ctx.theme.Accent,
		Font = ctx.theme.Font,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, ctx.maid)

	local track = PyUI.el("TextButton", {
		Parent = box,
		Size = UDim2.new(1, -20, 0, 10),
		Position = UDim2.new(0, 10, 0, 28),
		BackgroundColor3 = ctx.theme.Surface,
		Text = "",
		AutoButtonColor = false,
		ClipsDescendants = true,
		Radius = 5,
	}, ctx.maid)

	local fill = PyUI.el("Frame", {
		Parent = track,
		Size = UDim2.fromScale(math.clamp((state:get() - minV) / math.max(0.0001, maxV - minV), 0, 1), 1),
		BackgroundColor3 = ctx.theme.Accent,
		Radius = 5,
	}, ctx.maid)

	ctx.maid:Give(state:on(function(v)
		if ctx.isDestroyed() or not fill.Parent then return end
		local pct = math.clamp((v - minV) / math.max(0.0001, maxV - minV), 0, 1)
		valLbl.Text = tostring(v)
		PyUI.spring(fill, "Size", UDim2.fromScale(pct, 1), 340, 26, ctx.lowPower)
	end))

	local sliding = false
	local activeInput = nil

	local function updateFromInput(xPos)
		local rel = math.clamp((xPos - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X), 0, 1)
		local val = roundStep(minV + (maxV - minV) * rel)
		if val ~= state:get() then
			state:set(val)
			if typeof(props.on_change) == "function" then
				task.spawn(pcall, props.on_change, val)
			end
		end
	end

	ctx.maid:Give(track.InputBegan:Connect(function(inp)
		if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
			sliding = true
			activeInput = inp
			ctx.setScroll(false) -- قفل تمرير الصفحة أثناء السحب على الجوال
			updateFromInput(inp.Position.X)
		end
	end))

	ctx.maid:Give(UserInputService.InputChanged:Connect(function(inp)
		if not sliding or not activeInput then return end
		local isMatch = (activeInput.UserInputType == Enum.UserInputType.Touch and inp == activeInput)
			or (activeInput.UserInputType ~= Enum.UserInputType.Touch and inp.UserInputType == Enum.UserInputType.MouseMovement)
		if isMatch then
			updateFromInput(inp.Position.X)
		end
	end))

	ctx.maid:Give(UserInputService.InputEnded:Connect(function(inp)
		if not sliding or not activeInput then return end
		local isEnd = (activeInput.UserInputType == Enum.UserInputType.Touch and inp == activeInput)
			or (activeInput.UserInputType ~= Enum.UserInputType.Touch and inp.UserInputType == Enum.UserInputType.MouseButton1)
		if isEnd then
			sliding = false
			activeInput = nil
			ctx.setScroll(true)
		end
	end))

	return state
end)

PyUI.register("input", function(parent, props, ctx)
	local box = PyUI.el("TextBox", {
		Parent = parent,
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundColor3 = ctx.theme.Surface,
		PlaceholderText = props.placeholder or "Type here...",
		PlaceholderColor3 = ctx.theme.Muted,
		Text = props.default or "",
		TextColor3 = ctx.theme.Text,
		Font = ctx.theme.Font,
		TextSize = 12,
		ClearTextOnFocus = false,
		ClipsDescendants = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		Radius = ctx.theme.Radius,
		Stroke = ctx.theme.Border,
		Shadow = props.shadow,
		LowPower = ctx.lowPower,
		Pad = 8,
	}, ctx.maid)

	ctx.maid:Give(box.FocusLost:Connect(function(enterPressed)
		if typeof(props.on_submit) == "function" then
			task.spawn(pcall, props.on_submit, box.Text, enterPressed)
		end
	end))

	return box
end)

-- قائمة منسدلة خفيفة وسريعة (Dropdown)
PyUI.register("dropdown", function(parent, props, ctx)
	local options = props.options or {}
	local state = props.state or PyUI.state(props.default or options[1] or "None")
	local open = false

	local container = PyUI.el("Frame", {
		Parent = parent,
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundColor3 = ctx.theme.Elevated,
		ClipsDescendants = true,
		Radius = ctx.theme.Radius,
		Stroke = ctx.theme.Border,
		Shadow = props.shadow,
		LowPower = ctx.lowPower,
	}, ctx.maid)

	local header = PyUI.el("TextButton", {
		Parent = container,
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
	}, ctx.maid)

	local titleLbl = PyUI.el("TextLabel", {
		Parent = header,
		Size = UDim2.new(1, -30, 1, 0),
		Position = UDim2.fromOffset(10, 0),
		BackgroundTransparency = 1,
		Text = (props.text or "Select") .. ": " .. tostring(state:get()),
		TextColor3 = ctx.theme.Text,
		Font = ctx.theme.FontBody,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, ctx.maid)

	local arrowLbl = PyUI.el("TextLabel", {
		Parent = header,
		Size = UDim2.fromOffset(24, 34),
		Position = UDim2.new(1, -26, 0, 0),
		BackgroundTransparency = 1,
		Text = "v",
		TextColor3 = ctx.theme.Muted,
		Font = ctx.theme.Font,
		TextSize = 12,
	}, ctx.maid)

	local listHolder = PyUI.el("ScrollingFrame", {
		Parent = container,
		Size = UDim2.new(1, -12, 1, -40),
		Position = UDim2.fromOffset(6, 36),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 2,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		Layout = "V",
		Gap = 4,
	}, ctx.maid)

	ctx.maid:Give(state:on(function(val)
		if ctx.isDestroyed() or not titleLbl.Parent then return end
		titleLbl.Text = (props.text or "Select") .. ": " .. tostring(val)
	end))

	local function refreshSize()
		local count = math.min(#options, 4)
		local targetH = open and (42 + count * 30) or 34
		arrowLbl.Text = open and "^" or "v"
		local targetObj = WrapperOf[container] or container
		PyUI.spring(targetObj, "Size", UDim2.new(1, 0, 0, targetH), 300, 24, ctx.lowPower)
	end

	for _, opt in ipairs(options) do
		PyUI.el("TextButton", {
			Parent = listHolder,
			Size = UDim2.new(1, 0, 0, 26),
			BackgroundColor3 = ctx.theme.Surface,
			Text = tostring(opt),
			TextColor3 = ctx.theme.Text,
			Font = ctx.theme.Font,
			TextSize = 12,
			AutoButtonColor = false,
			Radius = 4,
			OnClick = function()
				state:set(opt)
				open = false
				refreshSize()
				if typeof(props.on_change) == "function" then
					task.spawn(pcall, props.on_change, opt)
				end
			end,
		}, ctx.maid)
	end

	ctx.maid:Give(header.MouseButton1Click:Connect(function()
		open = not open
		refreshSize()
	end))

	return state
end)

return PyUI
