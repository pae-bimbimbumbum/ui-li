--!nonstrict
--[[
	NovaUI 1.7.0 - single-file UI library for Roblox.
	Usage is similar to WindUI.

	Window options: Title, Subtitle, Author, Icon, Badge, Theme, Size, ToggleKey (default RightShift),
	Sidebar (default true), SidebarCollapsed (default false), SidebarWidth (default 208),
	Intro (default true: loading screen inside the window on first load), Loader (default true: replay
	the loading screen inside the window when it is opened or closed), LoaderTitle, LoaderTag, Welcome (default false),
	Buttons = "Windows" (default, Fluent title-bar controls) or "Mac", Topbar = { ButtonsType = "Windows" }.
	Window:Confirm({ Title, Content, ConfirmText, CancelText, Variant, Icon, OnConfirm, OnCancel })
	opens a modal confirmation dialog (used by the demo before deleting the window).
	Window:SetSidebar(expanded) / Window:ToggleSidebar() collapse or expand the left navigation rail.

	Run this file as a LocalScript (or via loadstring/executor):
	it builds a demo window immediately.

	Require it from a ModuleScript:
		local NovaUI = require(path.to.NovaUI)
		local Window = NovaUI:CreateWindow({ Title = "My Hub" })
		local Tab = Window:Tab({ Title = "Home", Icon = "house" })
		local Section = Tab:Section({ Title = "Main" })
		Section:Toggle({ Title = "Enabled", Flag = "enabled", Default = true })
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")

----------------------------------------------------------------------
-- Types
----------------------------------------------------------------------

type Theme = { [string]: Color3 }
type Element = any
type Section = any
type Tab = any
type Window = any

type Entry = {
	name: string,
	nameLower: string,
	descLower: string?,
	frame: Frame,
	hidden: boolean,
	filtered: boolean,
}

type SectionState = {
	ctx: Ctx,
	name: string,
	nameLower: string,
	frame: Frame,
	body: Frame,
	entries: { Entry },
	countLabel: TextLabel?,
	hidden: boolean,
	nextOrder: number,
}

type TabState = {
	name: string,
	button: TextButton,
	page: ScrollingFrame,
	titleLabel: TextLabel,
	descLabel: TextLabel,
	left: Frame,
	right: Frame,
	empty: TextLabel,
	sections: { SectionState },
	nextColumn: number,
	setActive: (boolean) -> (),
	setCollapsed: (boolean, boolean?) -> (),
}

type Ctx = {
	theme: Theme,
	themeName: string,
	gui: ScreenGui,
	main: Frame,
	overlay: Frame,
	tooltip: Frame,
	tooltipLabel: TextLabel,
	notifyHolder: Frame,
	toasts: { () -> () },
	maid: any,
	bindings: { [any]: { [string]: string } },
	bindingCount: number,
	painters: { { inst: any, fn: () -> () } },
	keyHandlers: { (InputObject) -> () },
	flags: { [string]: Element },
	reducedMotion: boolean,
	activePage: ScrollingFrame?,
	closePopup: (() -> ())?,
	capturing: boolean,
	toggleKey: Enum.KeyCode?,
	touch: boolean,
}

type WindowConfig = {
	Title: string?,
	Subtitle: string?,
	Author: string?,
	Icon: string?,
	Badge: string?,
	FooterText: string?,
	Size: Vector2?,
	MinSize: Vector2?,
	Theme: (string | Theme)?,
	ToggleKey: Enum.KeyCode?,
	DisplayOrder: number?,
	ConfigFolder: string?,
	Folder: string?,
	ShowMobileButton: boolean?,
	MobileButtonIcon: string?,
	ReducedMotion: boolean?,
	Intro: boolean?,
	Loader: boolean?,
	LoaderTag: string?,
	LoaderTitle: string?,
	Welcome: boolean?,
	Sidebar: boolean?,
	SidebarCollapsed: boolean?,
	SidebarWidth: number?,
	Buttons: string?,
	Topbar: any?,
	Parent: Instance?,
	User: (boolean | { Name: string?, UserId: number? })?,
	OnClose: (() -> ())?,
}

type TabConfig = {
	Name: string?,
	Title: string?,
	Desc: string?,
	Description: string?,
	Icon: string?,
}

----------------------------------------------------------------------
-- Constants and small utilities
----------------------------------------------------------------------

local PAD = 16
local PAGE_PAD = 22
local TOPBAR_H = 66
local SIDEBAR_W = 208
local SIDEBAR_COLLAPSED_W = 64
local SIDEBAR_BREAKPOINT = 660
local FOOTER_H = 38
local STACK_BREAKPOINT = 560

-- Kanit (Google Fonts, official Roblox cloud font family). Supports Thai glyphs.
local KANIT_FONT_ID = 12187373592
local FONT_REGULAR = Font.fromId(KANIT_FONT_ID, Enum.FontWeight.Medium)
local FONT_SEMI = Font.fromId(KANIT_FONT_ID, Enum.FontWeight.SemiBold)
local FONT_BOLD = Font.fromId(KANIT_FONT_ID, Enum.FontWeight.Bold)

-- Built-in display fonts for the loading screen (no external assets needed).
local FONT_DISPLAY = FONT_BOLD
local FONT_MONO = FONT_SEMI
do
	local okDisplay, display = pcall(function()
		return Font.fromEnum(Enum.Font.SciFi)
	end)
	if okDisplay and display then
		FONT_DISPLAY = display
	end
	local okMono, mono = pcall(function()
		return Font.fromEnum(Enum.Font.RobotoMono)
	end)
	if okMono and mono then
		FONT_MONO = mono
	end
end

local EASE = {
	Fast = TweenInfo.new(0.16, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
	Base = TweenInfo.new(0.3, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
	Slow = TweenInfo.new(0.5, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
	Pop = TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
	Bounce = TweenInfo.new(0.45, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out),
}

-- Executor filesystem functions (optional). In plain Roblox these are nil.
local ENV: { [string]: any } = {}
do
	local env = getfenv() :: any
	for _, name in { "writefile", "readfile", "isfile", "isfolder", "makefolder", "listfiles" } do
		local ok, fn = pcall(function()
			return env[name]
		end)
		if ok and type(fn) == "function" then
			ENV[name] = fn
		end
	end
end

local function fire(fn: any, ...: any)
	if type(fn) ~= "function" then
		return
	end
	local ok, err = pcall(fn, ...)
	if not ok then
		warn("[NovaUI] callback error: " .. tostring(err))
	end
end

local function cfgTitle(cfg: any): string
	if type(cfg) == "table" then
		local title = cfg.Title or cfg.Name or cfg.Flag
		if type(title) == "string" and title ~= "" then
			return title
		end
	end
	return "Untitled"
end

local function cfgDesc(cfg: any): string?
	if type(cfg) == "table" then
		local desc = cfg.Desc or cfg.Description
		if type(desc) == "string" and desc ~= "" then
			return desc
		end
	end
	return nil
end

-- Wide letter-spacing look for loading screen labels (ASCII only; other scripts stay intact).
local function tracked(text: string): string
	local upper = string.upper(text)
	if upper:find("[\128-\255]") then
		return upper
	end
	local parts = table.create(#upper)
	for i = 1, #upper do
		parts[i] = upper:sub(i, i)
	end
	return table.concat(parts, " ")
end

----------------------------------------------------------------------
-- Maid
----------------------------------------------------------------------

local Maid = {}
Maid.__index = Maid

function Maid.new()
	return setmetatable({ _tasks = {} }, Maid)
end

function Maid.Add(self: any, task: any): any
	if task ~= nil then
		table.insert(self._tasks, task)
	end
	return task
end
Maid.Give = Maid.Add

function Maid.Clean(self: any)
	for i = #self._tasks, 1, -1 do
		local task = self._tasks[i]
		self._tasks[i] = nil
		if type(task) == "function" then
			pcall(task)
		elseif typeof(task) == "RBXScriptConnection" then
			pcall(function()
				task:Disconnect()
			end)
		elseif typeof(task) == "Tween" then
			pcall(function()
				task:Cancel()
			end)
		elseif typeof(task) == "Instance" or type(task) == "table" then
			local destroy = task.Destroy
			if type(destroy) == "function" then
				pcall(destroy, task)
			else
				local disconnect = task.Disconnect
				if type(disconnect) == "function" then
					pcall(disconnect, task)
				end
			end
		end
	end
end
Maid.Destroy = Maid.Clean

----------------------------------------------------------------------
-- Themes
----------------------------------------------------------------------

local Themes: { [string]: Theme } = {
	Dark = {
		Background = Color3.fromRGB(18, 18, 22),
		Surface = Color3.fromRGB(28, 28, 34),
		SurfaceHover = Color3.fromRGB(38, 38, 46),
		SurfaceActive = Color3.fromRGB(46, 46, 56),
		Text = Color3.fromRGB(240, 240, 245),
		TextMuted = Color3.fromRGB(152, 152, 168),
		Stroke = Color3.fromRGB(54, 54, 66),
		Accent = Color3.fromRGB(124, 92, 255),
		Accent2 = Color3.fromRGB(64, 196, 255),
		AccentText = Color3.fromRGB(255, 255, 255),
		Success = Color3.fromRGB(56, 200, 120),
		Warning = Color3.fromRGB(245, 190, 60),
		Danger = Color3.fromRGB(240, 80, 80),
		Track = Color3.fromRGB(60, 60, 72),
	},
	Crimson = {
		Background = Color3.fromRGB(13, 10, 12),
		Surface = Color3.fromRGB(21, 16, 19),
		SurfaceHover = Color3.fromRGB(33, 25, 29),
		SurfaceActive = Color3.fromRGB(43, 31, 36),
		Text = Color3.fromRGB(246, 240, 242),
		TextMuted = Color3.fromRGB(152, 138, 144),
		Stroke = Color3.fromRGB(62, 44, 50),
		Accent = Color3.fromRGB(233, 48, 76),
		Accent2 = Color3.fromRGB(255, 122, 74),
		AccentText = Color3.fromRGB(255, 255, 255),
		Success = Color3.fromRGB(56, 200, 120),
		Warning = Color3.fromRGB(245, 190, 60),
		Danger = Color3.fromRGB(240, 80, 80),
		Track = Color3.fromRGB(48, 36, 41),
	},
	Light = {
		Background = Color3.fromRGB(243, 243, 248),
		Surface = Color3.fromRGB(255, 255, 255),
		SurfaceHover = Color3.fromRGB(236, 236, 243),
		SurfaceActive = Color3.fromRGB(226, 226, 236),
		Text = Color3.fromRGB(24, 24, 30),
		TextMuted = Color3.fromRGB(108, 108, 124),
		Stroke = Color3.fromRGB(214, 214, 226),
		Accent = Color3.fromRGB(108, 80, 240),
		Accent2 = Color3.fromRGB(34, 184, 207),
		AccentText = Color3.fromRGB(255, 255, 255),
		Success = Color3.fromRGB(30, 170, 96),
		Warning = Color3.fromRGB(214, 150, 20),
		Danger = Color3.fromRGB(220, 64, 64),
		Track = Color3.fromRGB(214, 214, 226),
	},
}

----------------------------------------------------------------------
-- Icons (Lucide asset ids are built in; register your own if needed)
----------------------------------------------------------------------

local IconService = {
	custom = {} :: { [string]: string },
	packs = {
		lucide = {
			search = "rbxassetid://10734943674",
			x = "rbxassetid://10747384394",
			minus = "rbxassetid://10734896206",
			maximize = "rbxassetid://10734886735",
			info = "rbxassetid://10723415903",
			["circle-check"] = "rbxassetid://10709790387",
			["triangle-alert"] = "rbxassetid://10709753149",
			["circle-alert"] = "rbxassetid://10709752996",
			["chevron-down"] = "rbxassetid://10709790948",
			["layout-grid"] = "rbxassetid://10723424838",
			settings = "rbxassetid://10734950309",
			house = "rbxassetid://10723407389",
			home = "rbxassetid://10723407389",
			bell = "rbxassetid://10709775704",
			palette = "rbxassetid://10734910430",
			save = "rbxassetid://10734941499",
			["trash-2"] = "rbxassetid://10747362241",
			download = "rbxassetid://10723344270",
			upload = "rbxassetid://10747366434",
			sun = "rbxassetid://10734974297",
			moon = "rbxassetid://10734897102",
			eye = "rbxassetid://10723346959",
			["eye-off"] = "rbxassetid://10723346871",
			["sliders-horizontal"] = "rbxassetid://10734963191",
			["rotate-ccw"] = "rbxassetid://10734940376",
			plus = "rbxassetid://10734924532",
			copy = "rbxassetid://10709812159",
			["folder-open"] = "rbxassetid://10723386277",
		} :: { [string]: string },
	} :: { [string]: { [string]: string } },
	defaultPack = "lucide",
}

local warnedIcons: { [string]: boolean } = {}

local function resolveIcon(name: string?): string
	if type(name) ~= "string" or name == "" then
		return ""
	end
	if IconService.custom[name] then
		return IconService.custom[name]
	end
	local pack = IconService.packs[IconService.defaultPack]
	local asset = pack and pack[name]
	if asset then
		return asset
	end
	if not warnedIcons[name] then
		warnedIcons[name] = true
		warn("[NovaUI] unknown icon '" .. name .. "'. Add it with NovaUI.Icons.Register(name, assetIdOrUrl).")
	end
	return ""
end

----------------------------------------------------------------------
-- Instance helpers
----------------------------------------------------------------------

local function create(className: string, props: { [string]: any }?): any
	local inst = Instance.new(className)
	if props then
		local parent = props.Parent
		for key, value in props do
			if key ~= "Parent" then
				(inst :: any)[key] = value
			end
		end
		if parent then
			inst.Parent = parent
		end
	end
	return inst
end

local function bind(ctx: Ctx, inst: any, map: { [string]: string })
	local existing = ctx.bindings[inst]
	if existing then
		for prop, token in map do
			existing[prop] = token
		end
	else
		ctx.bindings[inst] = table.clone(map)
		ctx.bindingCount += 1
		if ctx.bindingCount >= 256 then
			ctx.bindingCount = 0
			for other in ctx.bindings do
				if other.Parent == nil then
					ctx.bindings[other] = nil
				end
			end
		end
	end
	for prop, token in map do
		inst[prop] = ctx.theme[token]
	end
end

local function paint(ctx: Ctx, inst: any, fn: () -> ())
	table.insert(ctx.painters, { inst = inst, fn = fn })
	fn()
end

local function tween(ctx: Ctx, inst: any, info: TweenInfo, props: { [string]: any }): Tween?
	if ctx.reducedMotion then
		for prop, value in props do
			inst[prop] = value
		end
		return nil
	end
	local t = TweenService:Create(inst, info, props)
	t:Play()
	return t
end

-- For looping tweens that must be cancelled when the window is destroyed.
local function loopTween(ctx: Ctx, inst: any, info: TweenInfo, props: { [string]: any }): Tween?
	local t = tween(ctx, inst, info, props)
	if t then
		ctx.maid:Give(t)
	end
	return t
end

local function addList(
	parent: Instance,
	fillDirection: Enum.FillDirection,
	padding: number?,
	hAlign: Enum.HorizontalAlignment?,
	vAlign: Enum.VerticalAlignment?
): UIListLayout
	return create("UIListLayout", {
		Parent = parent,
		FillDirection = fillDirection,
		Padding = UDim.new(0, padding or 0),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = hAlign or Enum.HorizontalAlignment.Left,
		VerticalAlignment = vAlign or Enum.VerticalAlignment.Top,
	})
end

local function addPadding(inst: Instance, top: number, right: number, bottom: number, left: number): UIPadding
	return create("UIPadding", {
		Parent = inst,
		PaddingTop = UDim.new(0, top),
		PaddingRight = UDim.new(0, right),
		PaddingBottom = UDim.new(0, bottom),
		PaddingLeft = UDim.new(0, left),
	})
end

local function addCorner(inst: Instance, radius: UDim): UICorner
	return create("UICorner", { Parent = inst, CornerRadius = radius })
end

local function addStroke(ctx: Ctx, inst: Instance, token: string?): UIStroke
	local resolved = token or "Stroke"
	local stroke = create("UIStroke", {
		Parent = inst,
		Color = ctx.theme[resolved],
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
	bind(ctx, stroke, { Color = resolved })
	return stroke
end

local function addIcon(ctx: Ctx, parent: Instance, name: string?, size: number, token: string?): ImageLabel
	local resolved = token or "Text"
	local icon = create("ImageLabel", {
		Parent = parent,
		Name = "Icon",
		Size = UDim2.fromOffset(size, size),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Image = resolveIcon(name),
		ImageColor3 = ctx.theme[resolved],
		ScaleType = Enum.ScaleType.Fit,
	})
	bind(ctx, icon, { ImageColor3 = resolved })
	return icon
end

local function addText(ctx: Ctx, parent: Instance, props: { [string]: any }, token: string?): TextLabel
	local resolved = token or "Text"
	local opts: { [string]: any } = {
		Name = "Text",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		FontFace = FONT_REGULAR,
		TextSize = 14,
		TextColor3 = ctx.theme[resolved],
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
	}
	if props then
		for key, value in props do
			opts[key] = value
		end
	end
	opts.Parent = parent
	local label: TextLabel = create("TextLabel", opts)
	if not (props and props.TextColor3 ~= nil) then
		bind(ctx, label, { TextColor3 = resolved })
	end
	return label
end

local function addPressScale(ctx: Ctx, button: GuiButton)
	local scale: UIScale = create("UIScale", { Parent = button })
	local function set(value: number)
		local pressing = value < 1
		local info = if pressing
			then TweenInfo.new(0.12, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
			else TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		tween(ctx, scale, info, { Scale = value })
	end
	button.MouseButton1Down:Connect(function()
		set(0.94)
	end)
	button.MouseButton1Up:Connect(function()
		set(1)
	end)
	button.MouseLeave:Connect(function()
		set(1)
	end)
end

local function prettyKey(key: any): string
	if key == nil or key == false then
		return "None"
	end
	local name = tostring(key.Name or key)
	if name:match("^MouseButton%d$") then
		return "Mouse " .. name:sub(#"MouseButton" + 1)
	end
	local spaced = name:gsub("(%l)(%u)", "%1 %2"):gsub("(%u)(%u%l)", "%1 %2")
	return spaced
end

local function hideTooltip(ctx: Ctx)
	ctx.tooltip.Visible = false
end

local function showTooltip(ctx: Ctx, text: string)
	if text == "" then
		return
	end
	ctx.tooltipLabel.Text = text
	ctx.tooltip.Visible = true
	local point = UserInputService:GetMouseLocation()
	local function place()
		local vp = ctx.gui.AbsoluteSize
		local size = ctx.tooltip.AbsoluteSize
		local x = math.clamp(point.X + 14, 4, math.max(4, vp.X - size.X - 4))
		local y = math.clamp(point.Y + 18, 4, math.max(4, vp.Y - size.Y - 4))
		ctx.tooltip.Position = UDim2.fromOffset(x, y)
	end
	place()
	task.defer(function()
		if ctx.tooltip.Visible then
			place()
		end
	end)
end

local function closePopup(ctx: Ctx)
	local fn = ctx.closePopup
	if fn then
		ctx.closePopup = nil
		pcall(fn)
	end
end

local function captureKey(ctx: Ctx, callback: (Enum.KeyCode?, boolean) -> ())
	if ctx.capturing then
		return
	end
	ctx.capturing = true
	local conn: RBXScriptConnection? = nil
	local done = false
	local function finish(key: Enum.KeyCode?, cancelled: boolean)
		if done then
			return
		end
		done = true
		if conn then
			conn:Disconnect()
			conn = nil
		end
		ctx.capturing = false
		callback(key, cancelled)
	end
	conn = UserInputService.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Keyboard then
			if input.KeyCode == Enum.KeyCode.Escape then
				finish(nil, true)
			else
				finish(input.KeyCode, false)
			end
		elseif
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			finish(nil, true)
		end
	end)
	task.delay(10, function()
		if not done then
			finish(nil, true)
		end
	end)
end

local function isInteractiveAt(handle: GuiObject, position: Vector2): boolean
	local localPlayer = Players.LocalPlayer
	local playerGui = localPlayer and localPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return false
	end
	local ok, objects = pcall(function()
		return playerGui:GetGuiObjectsAtPosition(position.X, position.Y)
	end)
	if not ok or type(objects) ~= "table" then
		return false
	end
	for _, obj in objects do
		local node: Instance? = obj
		while node and node ~= handle do
			if node:IsA("GuiButton") or node:IsA("TextBox") then
				return true
			end
			node = node.Parent
		end
	end
	return false
end

local function makeDraggable(
	ctx: Ctx,
	handle: GuiObject,
	target: GuiObject,
	clampFn: (() -> ())?,
	onTap: (() -> ())?,
	canDrag: (() -> boolean)?
)
	ctx.maid:Give(handle.InputBegan:Connect(function(input: InputObject)
		if
			input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch
		then
			return
		end
		if canDrag and not canDrag() then
			return
		end
		local startPoint = Vector2.new(input.Position.X, input.Position.Y)
		if handle ~= target and isInteractiveAt(handle, startPoint) then
			return
		end
		local startPos = target.Position
		local moved = false
		local dragging = true
		local moveConn: RBXScriptConnection? = nil
		local endConn: RBXScriptConnection? = nil
		local function finish()
			if not dragging then
				return
			end
			dragging = false
			if moveConn then
				moveConn:Disconnect()
				moveConn = nil
			end
			if endConn then
				endConn:Disconnect()
				endConn = nil
			end
			if moved then
				if clampFn then
					clampFn()
				end
			elseif onTap then
				onTap()
			end
		end
		moveConn = UserInputService.InputChanged:Connect(function(change: InputObject)
			if not dragging then
				return
			end
			if
				change.UserInputType ~= Enum.UserInputType.MouseMovement
				and change.UserInputType ~= Enum.UserInputType.Touch
			then
				return
			end
			local delta = Vector2.new(change.Position.X, change.Position.Y) - startPoint
			if not moved and delta.Magnitude > 4 then
				moved = true
			end
			if moved then
				target.Position = UDim2.new(
					startPos.X.Scale,
					startPos.X.Offset + delta.X,
					startPos.Y.Scale,
					startPos.Y.Offset + delta.Y
				)
			end
		end)
		endConn = input.Changed:Connect(function()
			if
				input.UserInputState == Enum.UserInputState.End
				or input.UserInputState == Enum.UserInputState.Cancel
			then
				finish()
			end
		end)
		ctx.maid:Give(moveConn)
		ctx.maid:Give(endConn)
	end))
end

----------------------------------------------------------------------
-- Element helpers
----------------------------------------------------------------------

local function addEntry(state: SectionState, label: string, frame: Frame, desc: string?): Entry
	local entry: Entry = {
		name = label,
		nameLower = label:lower(),
		descLower = if desc and desc ~= "" then desc:lower() else nil,
		frame = frame,
		hidden = false,
		filtered = false,
	}
	table.insert(state.entries, entry)
	if state.countLabel then
		state.countLabel.Text = tostring(#state.entries)
	end
	return entry
end

local function applyEntry(entry: Entry)
	entry.frame.Visible = not entry.filtered and not entry.hidden
end

local function createRow(state: SectionState, label: string, height: number, desc: string?): Frame
	state.nextOrder += 1
	local row: Frame = create("Frame", {
		Name = "Row",
		LayoutOrder = state.nextOrder,
		Size = UDim2.new(1, 0, 0, height),
		BackgroundColor3 = state.ctx.theme.SurfaceHover,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Parent = state.body,
	})
	bind(state.ctx, row, { BackgroundColor3 = "SurfaceHover" })
	addCorner(row, UDim.new(0, 6))
	addEntry(state, label, row, desc)
	local accentBar: Frame = create("Frame", {
		Name = "AccentBar",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, -9, 0.5, 0),
		Size = UDim2.new(0, 3, 1, -14),
		BackgroundColor3 = state.ctx.theme.Accent,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 2,
		Parent = row,
	})
	addCorner(accentBar, UDim.new(1, 0))
	bind(state.ctx, accentBar, { BackgroundColor3 = "Accent" })
	row.MouseEnter:Connect(function()
		tween(state.ctx, row, EASE.Fast, { BackgroundTransparency = 0.55 })
		tween(state.ctx, accentBar, EASE.Fast, { BackgroundTransparency = 0.15 })
	end)
	row.MouseLeave:Connect(function()
		tween(state.ctx, row, EASE.Fast, { BackgroundTransparency = 1 })
		tween(state.ctx, accentBar, EASE.Fast, { BackgroundTransparency = 1 })
	end)
	local line: Frame = create("Frame", {
		Name = "RowLine",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, 4),
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = state.ctx.theme.Stroke,
		BackgroundTransparency = 0.6,
		BorderSizePixel = 0,
		Parent = row,
	})
	bind(state.ctx, line, { BackgroundColor3 = "Stroke" })
	return row
end

-- Title and optional description on the left side of a row.
local function addRowLabel(ctx: Ctx, row: Frame, title: string, desc: string?, rightOffset: number)
	if desc then
		addText(ctx, row, {
			Name = "Label",
			Text = title,
			FontFace = FONT_SEMI,
			TextSize = 15,
			Position = UDim2.fromOffset(0, 2),
			Size = UDim2.new(1, -rightOffset, 0, 22),
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, "Text")
		addText(ctx, row, {
			Name = "Desc",
			Text = desc,
			TextSize = 13,
			Position = UDim2.fromOffset(0, 24),
			Size = UDim2.new(1, -rightOffset, 0, 18),
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, "TextMuted")
	else
		addText(ctx, row, {
			Name = "Label",
			Text = title,
			FontFace = FONT_SEMI,
			TextSize = 15,
			Size = UDim2.new(1, -rightOffset, 1, 0),
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, "Text")
	end
end

local function makeElement(
	ctx: Ctx,
	kind: string,
	flag: string?,
	initial: any,
	setFn: (value: any, animate: boolean) -> (),
	frame: Frame
): Element
	local listeners: { (any) -> () } = {}
	local element: any
	element = {
		Kind = kind,
		Flag = flag,
		Value = initial,
		Frame = frame,
		Set = function(_: any, value: any)
			setFn(value, true)
		end,
		Get = function(_: any)
			return element.Value
		end,
		OnChanged = function(_: any, callback: (any) -> ())
			if type(callback) == "function" then
				table.insert(listeners, callback)
			end
		end,
		_emit = function(_: any, value: any)
			element.Value = value
			for _, callback in listeners do
				fire(callback, value)
			end
		end,
	}
	if type(flag) == "string" and flag ~= "" then
		ctx.flags[flag] = element
	end
	return element
end

----------------------------------------------------------------------
-- Elements
----------------------------------------------------------------------

local function buildToggle(ctx: Ctx, state: SectionState, cfg: any): Element
	local title = cfgTitle(cfg)
	local desc = cfgDesc(cfg)
	local row = createRow(state, title, if desc then 60 else 44, desc)
	addRowLabel(ctx, row, title, desc, 54)

	local switch: TextButton = create("TextButton", {
		Name = "Switch",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(42, 24),
		BackgroundColor3 = ctx.theme.Track,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Parent = row,
	})
	bind(ctx, switch, { BackgroundColor3 = "Track" })
	addCorner(switch, UDim.new(1, 0))
	local switchStroke = addStroke(ctx, switch)
	switchStroke.Transparency = 0.45
	local knob: Frame = create("Frame", {
		Name = "Knob",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 3, 0.5, 0),
		Size = UDim2.fromOffset(18, 18),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
		Parent = switch,
	})
	addCorner(knob, UDim.new(1, 0))

	local initial = if cfg.Default ~= nil then cfg.Default else cfg.Value
	local value = initial == true
	local element: Element

	local function apply(animate: boolean)
		local target = if value then UDim2.new(1, -21, 0.5, 0) else UDim2.new(0, 3, 0.5, 0)
		if animate then
			tween(ctx, knob, EASE.Pop, { Position = target })
		else
			knob.Position = target
		end
		local color = if value then ctx.theme.Accent else ctx.theme.Track
		local ringColor = if value then ctx.theme.Accent else ctx.theme.Stroke
		local ringAlpha = if value then 0.05 else 0.45
		if animate then
			tween(ctx, switch, EASE.Base, { BackgroundColor3 = color })
			tween(ctx, switchStroke, EASE.Base, { Color = ringColor, Transparency = ringAlpha })
		else
			switch.BackgroundColor3 = color
			switchStroke.Color = ringColor
			switchStroke.Transparency = ringAlpha
		end
	end

	paint(ctx, switch, function()
		switch.BackgroundColor3 = if value then ctx.theme.Accent else ctx.theme.Track
		switchStroke.Color = if value then ctx.theme.Accent else ctx.theme.Stroke
	end)
	apply(false)

	local function setValue(newValue: any, animate: boolean, emit: boolean)
		local v = newValue == true
		local changed = v ~= value
		value = v
		apply(animate)
		if changed and emit then
			element:_emit(value)
		end
	end

	element = makeElement(ctx, "Toggle", cfg.Flag, value, function(v, animate)
		setValue(v, animate, true)
	end, row)
	if type(cfg.Callback) == "function" then
		element:OnChanged(cfg.Callback)
	end

	switch.Activated:Connect(function()
		setValue(not value, true, true)
	end)
	return element
end

local function buildButton(ctx: Ctx, state: SectionState, cfg: any): Element
	local title = cfgTitle(cfg)
	local desc = cfgDesc(cfg)
	local row = createRow(state, title, if desc then 58 else 44, desc)
	local variant = string.lower(tostring(cfg.Variant or cfg.Style or "Secondary"))
	local customColor: Color3? = if typeof(cfg.Color) == "Color3" then cfg.Color :: Color3 else nil
	local isPrimary = variant == "primary"
	local isDanger = variant == "danger"
	local hasIcon = cfg.Icon ~= nil and cfg.Icon ~= false and cfg.Icon ~= ""

	-- Fluent-style action card: icon tile on the left, title + description, chevron on the right.
	local button: TextButton = create("TextButton", {
		Name = "Button",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = ctx.theme.SurfaceHover,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		ZIndex = 2,
		Parent = row,
	})
	addCorner(button, UDim.new(0, 7))
	local buttonStroke = addStroke(ctx, button)
	local buttonGradient: UIGradient? = nil
	if isPrimary then
		buttonGradient = create("UIGradient", { Parent = button, Rotation = 0 })
	end
	addPressScale(ctx, button)

	local tile: Frame? = nil
	local tileIcon: ImageLabel? = nil
	if hasIcon then
		tile = create("Frame", {
			Name = "IconTile",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 10, 0.5, 0),
			Size = UDim2.fromOffset(30, 30),
			BackgroundColor3 = ctx.theme.Accent,
			BackgroundTransparency = 0.84,
			BorderSizePixel = 0,
			ZIndex = 3,
			Parent = button,
		})
		addCorner(tile, UDim.new(0, 6))
		tileIcon = addIcon(ctx, tile, cfg.Icon, 16, "Accent")
		tileIcon.AnchorPoint = Vector2.new(0.5, 0.5)
		tileIcon.Position = UDim2.fromScale(0.5, 0.5)
		tileIcon.ZIndex = 4
	end

	local textLeft = if hasIcon then 50 else 12
	local texts: Frame = create("Frame", {
		Name = "Texts",
		Position = UDim2.new(0, textLeft, 0, 0),
		Size = UDim2.new(1, -(textLeft + 30), 1, 0),
		BackgroundTransparency = 1,
		ZIndex = 3,
		Parent = button,
	})
	addList(texts, Enum.FillDirection.Vertical, 1, nil, Enum.VerticalAlignment.Center)
	local titleLabel = addText(ctx, texts, {
		Name = "Label",
		Text = title,
		FontFace = FONT_SEMI,
		TextSize = 14,
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 19),
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 4,
	}, "Text")
	local descLabel: TextLabel? = nil
	if desc then
		descLabel = addText(ctx, texts, {
			Name = "Desc",
			Text = desc,
			TextSize = 12,
			LayoutOrder = 2,
			Size = UDim2.new(1, 0, 0, 16),
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 4,
		}, "TextMuted")
	end

	local chevron = addIcon(ctx, button, "chevron-down", 15, "TextMuted")
	chevron.Name = "Chevron"
	chevron.AnchorPoint = Vector2.new(1, 0.5)
	chevron.Position = UDim2.new(1, -11, 0.5, 0)
	chevron.Rotation = -90
	chevron.ZIndex = 3

	local hovered = false
	local function style(): { [string]: any }
		local t = ctx.theme
		if customColor ~= nil then
			local base: Color3 = customColor
			local bg = if hovered then base:Lerp(Color3.new(1, 1, 1), 0.15) else base
			return {
				bg = bg,
				stroke = base:Lerp(Color3.new(1, 1, 1), 0.35),
				strokeT = 0.4,
				title = t.AccentText,
				desc = t.AccentText,
				chevron = t.AccentText,
				tileBg = t.AccentText,
				tileT = 0.82,
				tileIcon = base,
				gradA = bg,
				gradB = bg,
			}
		end
		if isPrimary then
			local a = t.Accent
			local b = t.Accent2 or t.Accent
			if hovered then
				a = a:Lerp(Color3.new(1, 1, 1), 0.12)
				b = b:Lerp(Color3.new(1, 1, 1), 0.12)
			end
			return {
				bg = a,
				stroke = a:Lerp(Color3.new(1, 1, 1), 0.3),
				strokeT = 0.6,
				title = t.AccentText,
				desc = t.AccentText,
				chevron = t.AccentText,
				tileBg = t.AccentText,
				tileT = 0.82,
				tileIcon = a,
				gradA = a,
				gradB = b,
			}
		end
		if isDanger then
			local d = t.Danger
			local lum = 0.299 * t.Surface.R + 0.587 * t.Surface.G + 0.114 * t.Surface.B
			local ink = if lum > 0.55 then d:Lerp(Color3.new(0, 0, 0), 0.28) else d
			return {
				bg = d:Lerp(t.Surface, if hovered then 0.72 else 0.86),
				stroke = d,
				strokeT = if hovered then 0.1 else 0.45,
				title = ink,
				desc = ink:Lerp(t.TextMuted, 0.5),
				chevron = ink,
				tileBg = d,
				tileT = if hovered then 0.74 else 0.82,
				tileIcon = ink,
				gradA = d,
				gradB = d,
			}
		end
		return {
			bg = if hovered then t.SurfaceHover else t.Background:Lerp(t.Surface, 0.35),
			stroke = if hovered then t.Accent else t.Stroke,
			strokeT = if hovered then 0.3 else 0.25,
			title = t.Text,
			desc = t.TextMuted,
			chevron = if hovered then t.Accent else t.TextMuted,
			tileBg = t.Accent,
			tileT = if hovered then 0.78 else 0.86,
			tileIcon = t.Accent,
			gradA = t.Accent,
			gradB = t.Accent,
		}
	end

	local function refresh(animate: boolean)
		local s = style()
		local function set(inst: any, prop: string, value: any)
			if animate then
				tween(ctx, inst, EASE.Fast, { [prop] = value })
			else
				inst[prop] = value
			end
		end
		set(button, "BackgroundColor3", s.bg)
		set(buttonStroke, "Color", s.stroke)
		set(buttonStroke, "Transparency", s.strokeT)
		if buttonGradient then
			buttonGradient.Color = ColorSequence.new(s.gradA, s.gradB)
		end
		set(titleLabel, "TextColor3", s.title)
		if descLabel then
			set(descLabel, "TextColor3", s.desc)
		end
		set(chevron, "ImageColor3", s.chevron)
		if tile and tileIcon then
			set(tile, "BackgroundColor3", s.tileBg)
			set(tile, "BackgroundTransparency", s.tileT)
			set(tileIcon, "ImageColor3", s.tileIcon)
		end
	end
	paint(ctx, button, function()
		refresh(false)
	end)
	button.MouseEnter:Connect(function()
		hovered = true
		refresh(true)
	end)
	button.MouseLeave:Connect(function()
		hovered = false
		refresh(true)
	end)
	button.Activated:Connect(function()
		fire(cfg.Callback)
	end)

	return makeElement(ctx, "Button", cfg.Flag, title, function() end, row)
end

local function buildSlider(ctx: Ctx, state: SectionState, cfg: any): Element
	local title = cfgTitle(cfg)
	local desc = cfgDesc(cfg)
	local valueCfg = if type(cfg.Value) == "table" then cfg.Value else nil
	local minValue = tonumber(cfg.Min or (valueCfg and valueCfg.Min)) or 0
	local maxValue = tonumber(cfg.Max or (valueCfg and valueCfg.Max)) or 100
	if maxValue <= minValue then
		maxValue = minValue + 1
	end
	local start = cfg.Default
	if start == nil and valueCfg then
		start = valueCfg.Default
	end
	if start == nil and type(cfg.Value) == "number" then
		start = cfg.Value
	end
	local step = tonumber(cfg.Step) or 0
	local suffix = tostring(cfg.Suffix or "")

	local function snap(v: number): number
		if step > 0 then
			v = minValue + math.floor((v - minValue) / step + 0.5) * step
		end
		v = math.clamp(v, minValue, maxValue)
		return math.floor(v * 1e6 + 0.5) / 1e6
	end

	local value = snap(tonumber(start) or minValue)

	local extra = if desc then 16 else 0
	local trackY = 40 + extra
	local row = createRow(state, title, 60 + extra, desc)

	local function formatValue(v: number): string
		local text: string
		if v == math.floor(v) then
			text = tostring(math.floor(v))
		else
			text = string.format("%.2f", v)
			text = text:gsub("0+$", ""):gsub("%.$", "")
		end
		return text .. suffix
	end

	addText(ctx, row, {
		Name = "Label",
		Text = title,
		FontFace = FONT_SEMI,
		TextSize = 15,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, -72, 0, 20),
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, "Text")
	if desc then
		addText(ctx, row, {
			Name = "Desc",
			Text = desc,
			TextSize = 13,
			Position = UDim2.fromOffset(0, 20),
			Size = UDim2.new(1, 0, 0, 18),
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, "TextMuted")
	end

	local valueChip: Frame = create("Frame", {
		Name = "ValueChip",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, -1),
		Size = UDim2.new(0, 0, 0, 22),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = ctx.theme.SurfaceHover,
		BorderSizePixel = 0,
		Parent = row,
	})
	bind(ctx, valueChip, { BackgroundColor3 = "SurfaceHover" })
	addCorner(valueChip, UDim.new(0, 5))
	addStroke(ctx, valueChip)
	addPadding(valueChip, 0, 8, 0, 8)
	local valueLabel = addText(ctx, valueChip, {
		Name = "Value",
		Text = formatValue(value),
		FontFace = FONT_SEMI,
		TextSize = 13,
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		TextXAlignment = Enum.TextXAlignment.Center,
	}, "Text")

	local track: Frame = create("Frame", {
		Name = "Track",
		Position = UDim2.fromOffset(32, trackY),
		Size = UDim2.new(1, -64, 0, 4),
		BackgroundColor3 = ctx.theme.Track,
		BorderSizePixel = 0,
		Parent = row,
	})
	bind(ctx, track, { BackgroundColor3 = "Track" })
	addCorner(track, UDim.new(1, 0))
	local fill: Frame = create("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = ctx.theme.Accent,
		BorderSizePixel = 0,
		Parent = track,
	})
	addCorner(fill, UDim.new(1, 0))
	local fillGradient: UIGradient = create("UIGradient", { Parent = fill, Rotation = 0 })
	paint(ctx, fill, function()
		fill.BackgroundColor3 = ctx.theme.Accent
		fillGradient.Color = ColorSequence.new(ctx.theme.Accent, ctx.theme.Accent2 or ctx.theme.Accent)
	end)
	local knob: Frame = create("Frame", {
		Name = "Knob",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 32, 0, trackY + 2),
		Size = UDim2.fromOffset(18, 18),
		BackgroundColor3 = ctx.theme.Background,
		BorderSizePixel = 0,
		ZIndex = 2,
		Parent = row,
	})
	addCorner(knob, UDim.new(1, 0))
	local knobStroke = addStroke(ctx, knob)
	knobStroke.Thickness = 2
	paint(ctx, knob, function()
		knob.BackgroundColor3 = ctx.theme.Background
		knobStroke.Color = ctx.theme.Accent
	end)
	local knobDot: Frame = create("Frame", {
		Name = "Dot",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(6, 6),
		BackgroundColor3 = ctx.theme.Text,
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = knob,
	})
	addCorner(knobDot, UDim.new(1, 0))
	paint(ctx, knobDot, function()
		knobDot.BackgroundColor3 = ctx.theme.Text
	end)
	local knobScale: UIScale = create("UIScale", { Parent = knob })
	local hit: TextButton = create("TextButton", {
		Name = "Hit",
		Position = UDim2.fromOffset(32, trackY - 9),
		Size = UDim2.new(1, -64, 0, 24),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		ZIndex = 4,
		Parent = row,
	})
	hit.MouseEnter:Connect(function()
		tween(ctx, knobScale, EASE.Fast, { Scale = 1.2 })
	end)
	hit.MouseLeave:Connect(function()
		tween(ctx, knobScale, EASE.Fast, { Scale = 1 })
	end)

	local element: Element
	local setValue: (any, boolean, boolean) -> ()

	local function applyVisual()
		local t = if maxValue > minValue then (value - minValue) / (maxValue - minValue) else 0
		fill.Size = UDim2.new(t, 0, 1, 0)
		knob.Position = UDim2.new(t, 32 - 64 * t, 0, trackY + 2)
		valueLabel.Text = formatValue(value)
	end

	setValue = function(newValue: any, _animate: boolean, emit: boolean)
		local v = snap(tonumber(newValue) or minValue)
		local changed = v ~= value
		value = v
		applyVisual()
		if changed and emit then
			element:_emit(value)
		end
	end

	local function makeStepButton(name: string, iconName: string, position: UDim2, anchor: Vector2, dir: number)
		local b: TextButton = create("TextButton", {
			Name = name,
			AnchorPoint = anchor,
			Position = position,
			Size = UDim2.fromOffset(24, 24),
			BackgroundColor3 = ctx.theme.SurfaceHover,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			ZIndex = 5,
			Parent = row,
		})
		bind(ctx, b, { BackgroundColor3 = "SurfaceHover" })
		addCorner(b, UDim.new(0, 5))
		addStroke(ctx, b)
		local ic = addIcon(ctx, b, iconName, 12, "TextMuted")
		ic.AnchorPoint = Vector2.new(0.5, 0.5)
		ic.Position = UDim2.fromScale(0.5, 0.5)
		b.MouseEnter:Connect(function()
			tween(ctx, b, EASE.Fast, { BackgroundColor3 = ctx.theme.SurfaceActive })
			tween(ctx, ic, EASE.Fast, { ImageColor3 = ctx.theme.Text })
		end)
		b.MouseLeave:Connect(function()
			tween(ctx, b, EASE.Fast, { BackgroundColor3 = ctx.theme.SurfaceHover })
			tween(ctx, ic, EASE.Fast, { ImageColor3 = ctx.theme.TextMuted })
		end)
		addPressScale(ctx, b)
		b.Activated:Connect(function()
			local d = step
			if d <= 0 then
				d = if maxValue - minValue >= 10 then 1 else (maxValue - minValue) / 20
			end
			setValue(value + dir * d, true, true)
		end)
	end
	makeStepButton("Decrease", "minus", UDim2.fromOffset(0, trackY - 9), Vector2.new(0, 0), -1)
	makeStepButton("Increase", "plus", UDim2.new(1, 0, 0, trackY - 9), Vector2.new(1, 0), 1)

	applyVisual()
	element = makeElement(ctx, "Slider", cfg.Flag, value, function(v, animate)
		setValue(v, animate, true)
	end, row)
	if type(cfg.Callback) == "function" then
		element:OnChanged(cfg.Callback)
	end

	local function fromInput(position: Vector2)
		local rel = (position.X - hit.AbsolutePosition.X) / math.max(1, hit.AbsoluteSize.X)
		setValue(minValue + math.clamp(rel, 0, 1) * (maxValue - minValue), false, true)
	end

	hit.InputBegan:Connect(function(input: InputObject)
		if
			input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch
		then
			return
		end
		fromInput(Vector2.new(input.Position.X, input.Position.Y))
		local moveConn: RBXScriptConnection? = nil
		local endConn: RBXScriptConnection? = nil
		moveConn = UserInputService.InputChanged:Connect(function(change: InputObject)
			if
				change.UserInputType == Enum.UserInputType.MouseMovement
				or change.UserInputType == Enum.UserInputType.Touch
			then
				fromInput(Vector2.new(change.Position.X, change.Position.Y))
			end
		end)
		endConn = input.Changed:Connect(function()
			if
				input.UserInputState == Enum.UserInputState.End
				or input.UserInputState == Enum.UserInputState.Cancel
			then
				if moveConn then
					moveConn:Disconnect()
					moveConn = nil
				end
				if endConn then
					endConn:Disconnect()
					endConn = nil
				end
			end
		end)
		ctx.maid:Give(moveConn)
		ctx.maid:Give(endConn)
	end)

	return element
end

local function buildInput(ctx: Ctx, state: SectionState, cfg: any): Element
	local title = cfgTitle(cfg)
	local desc = cfgDesc(cfg)
	local extra = if desc then 18 else 0
	local row = createRow(state, title, 56 + extra, desc)
	addText(ctx, row, {
		Name = "Label",
		Text = title,
		FontFace = FONT_SEMI,
		TextSize = 15,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, 0, 0, 20),
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, "Text")
	if desc then
		addText(ctx, row, {
			Name = "Desc",
			Text = desc,
			TextSize = 13,
			Position = UDim2.fromOffset(0, 20),
			Size = UDim2.new(1, 0, 0, 18),
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, "TextMuted")
	end

	local start = if cfg.Default ~= nil then cfg.Default else cfg.Value
	local value = if start ~= nil then tostring(start) else ""
	local box: TextBox = create("TextBox", {
		Name = "Input",
		Position = UDim2.fromOffset(0, 24 + extra),
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundColor3 = ctx.theme.Surface,
		BorderSizePixel = 0,
		FontFace = FONT_REGULAR,
		TextSize = 14,
		TextColor3 = ctx.theme.Text,
		PlaceholderText = tostring(cfg.Placeholder or ""),
		PlaceholderColor3 = ctx.theme.TextMuted,
		Text = value,
		ClearTextOnFocus = false,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = row,
	})
	bind(ctx, box, { BackgroundColor3 = "Surface", TextColor3 = "Text", PlaceholderColor3 = "TextMuted" })
	addCorner(box, UDim.new(0, 6))
	local boxStroke = addStroke(ctx, box)
	addPadding(box, 0, 10, 0, 10)
	box.Focused:Connect(function()
		tween(ctx, boxStroke, EASE.Fast, { Color = ctx.theme.Accent, Thickness = 1.6 })
	end)
	box.FocusLost:Connect(function()
		tween(ctx, boxStroke, EASE.Fast, { Color = ctx.theme.Stroke, Thickness = 1 })
	end)

	local element: Element
	local function commit()
		if box.Text ~= value then
			value = box.Text
			element:_emit(value)
		end
	end
	box.FocusLost:Connect(commit)

	element = makeElement(ctx, "Input", cfg.Flag, value, function(v, _animate)
		local nextValue = if v ~= nil then tostring(v) else ""
		if nextValue ~= value then
			value = nextValue
			box.Text = value
			element:_emit(value)
		end
	end, row)
	if type(cfg.Callback) == "function" then
		element:OnChanged(cfg.Callback)
	end
	return element
end

local function buildDropdown(ctx: Ctx, state: SectionState, cfg: any): Element
	local title = cfgTitle(cfg)
	local desc = cfgDesc(cfg)
	local extra = if desc then 18 else 0
	local row = createRow(state, title, 56 + extra, desc)
	addText(ctx, row, {
		Name = "Label",
		Text = title,
		FontFace = FONT_SEMI,
		TextSize = 15,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, 0, 0, 20),
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, "Text")
	if desc then
		addText(ctx, row, {
			Name = "Desc",
			Text = desc,
			TextSize = 13,
			Position = UDim2.fromOffset(0, 20),
			Size = UDim2.new(1, 0, 0, 18),
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, "TextMuted")
	end

	local options: { string } = {}
	local optionCallbacks: { [number]: () -> () } = {}
	local rawOptions = cfg.Options or cfg.Values
	if type(rawOptions) == "table" then
		for _, entry in rawOptions do
			if type(entry) == "table" then
				if entry.Type ~= "Divider" then
					local text = tostring(entry.Title or entry.Name or entry.Value or "")
					if text ~= "" then
						table.insert(options, text)
						if type(entry.Callback) == "function" then
							optionCallbacks[#options] = entry.Callback
						end
					end
				end
			elseif entry ~= nil then
				table.insert(options, tostring(entry))
			end
		end
	end

	local start = if cfg.Default ~= nil then cfg.Default else cfg.Value
	if type(start) == "number" then
		start = options[start] or options[1] or ""
	end
	local value = if start ~= nil then tostring(start) else (options[1] or "")

	local button: TextButton = create("TextButton", {
		Name = "Select",
		Position = UDim2.fromOffset(0, 24 + extra),
		Size = UDim2.new(1, 0, 0, 32),
		BackgroundColor3 = ctx.theme.SurfaceHover,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Parent = row,
	})
	addCorner(button, UDim.new(0, 6))
	local buttonStroke = addStroke(ctx, button)
	local accentBar: Frame = create("Frame", {
		Name = "AccentBar",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 9, 0.5, 0),
		Size = UDim2.fromOffset(3, 14),
		BackgroundColor3 = ctx.theme.Accent,
		BorderSizePixel = 0,
		Parent = button,
	})
	addCorner(accentBar, UDim.new(1, 0))
	bind(ctx, accentBar, { BackgroundColor3 = "Accent" })
	local currentLabel = addText(ctx, button, {
		Name = "Value",
		Text = if value ~= "" then value else "Select...",
		TextSize = 14,
		Position = UDim2.fromOffset(20, 0),
		Size = UDim2.new(1, -56, 1, 0),
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, "Text")
	local arrowBox: Frame = create("Frame", {
		Name = "ArrowBox",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -5, 0.5, 0),
		Size = UDim2.fromOffset(22, 22),
		BackgroundColor3 = ctx.theme.Accent,
		BorderSizePixel = 0,
		Parent = button,
	})
	addCorner(arrowBox, UDim.new(0, 5))
	bind(ctx, arrowBox, { BackgroundColor3 = "Accent" })
	local arrow = addIcon(ctx, arrowBox, "chevron-down", 12, "AccentText")
	arrow.AnchorPoint = Vector2.new(0.5, 0.5)
	arrow.Position = UDim2.fromScale(0.5, 0.5)

	local hovered = false
	paint(ctx, button, function()
		button.BackgroundColor3 = if hovered then ctx.theme.SurfaceActive else ctx.theme.SurfaceHover
		buttonStroke.Color = if hovered then ctx.theme.Accent else ctx.theme.Stroke
	end)
	button.MouseEnter:Connect(function()
		hovered = true
		tween(ctx, button, EASE.Fast, { BackgroundColor3 = ctx.theme.SurfaceActive })
		tween(ctx, buttonStroke, EASE.Fast, { Color = ctx.theme.Accent })
	end)
	button.MouseLeave:Connect(function()
		hovered = false
		tween(ctx, button, EASE.Fast, { BackgroundColor3 = ctx.theme.SurfaceHover })
		tween(ctx, buttonStroke, EASE.Fast, { Color = ctx.theme.Stroke })
	end)

	local popup: Frame? = nil
	local backdrop: TextButton? = nil
	local element: Element

	local function closeDropdown()
		if backdrop then
			local b = backdrop
			backdrop = nil
			b:Destroy()
		end
		if popup then
			local p = popup
			popup = nil
			p.Active = false
			local scale = p:FindFirstChildOfClass("UIScale")
			if scale then
				tween(ctx, scale, EASE.Fast, { Scale = 0.94 })
			end
			local openUp = p:GetAttribute("OpenUp") == true
			local basePos = p.Position
			tween(ctx, p, EASE.Fast, { Position = basePos + UDim2.fromOffset(0, if openUp then 6 else -6) })
			task.delay(0.12, function()
				if p.Parent then
					p:Destroy()
				end
			end)
		end
		if ctx.closePopup == closeDropdown then
			ctx.closePopup = nil
		end
		tween(ctx, arrow, EASE.Fast, { Rotation = 0 })
	end

	local function choose(option: string, emit: boolean, index: number?)
		local changed = option ~= value
		value = option
		currentLabel.Text = if value ~= "" then value else "Select..."
		if changed and emit then
			element:_emit(value)
			local cb = optionCallbacks[index or table.find(options, value) or 0]
			if cb then
				fire(cb, value)
			end
		end
	end

	local function openDropdown()
		if popup then
			closeDropdown()
			return
		end
		closePopup(ctx)
		local overlaySize = ctx.overlay.AbsoluteSize
		local pos = button.AbsolutePosition - ctx.overlay.AbsolutePosition
		local buttonW = math.max(button.AbsoluteSize.X, 120)
		local buttonH = button.AbsoluteSize.Y

		-- Measure option text so short and very long names both fit.
		local measure: TextLabel = create("TextLabel", {
			Name = "DropdownMeasure",
			Position = UDim2.fromOffset(-4000, -4000),
			Size = UDim2.new(),
			AutomaticSize = Enum.AutomaticSize.XY,
			BackgroundTransparency = 1,
			TextTransparency = 1,
			FontFace = FONT_REGULAR,
			TextSize = 14,
			Text = "",
			Parent = ctx.overlay,
		})
		local headerH = 42
		local pad = 5
		local gap = 2
		local reserve = 72
		local maxWidth = math.max(160, math.min(420, overlaySize.X - 16))
		local widest = 0
		for _, option in options do
			measure.Text = option
			widest = math.max(widest, measure.AbsoluteSize.X)
		end
		local width = math.clamp(math.max(buttonW, widest + reserve + 14), math.min(170, maxWidth), maxWidth)
		local wrapped = widest + reserve + 14 > width
		local innerTextW = math.max(width - reserve, 60)
		if wrapped then
			measure.AutomaticSize = Enum.AutomaticSize.Y
			measure.Size = UDim2.fromOffset(innerTextW, 0)
			measure.TextWrapped = true
		end
		local itemHeights: { [number]: number } = {}
		local contentH = pad * 2
		for index, option in options do
			local h = 34
			if wrapped then
				measure.Text = option
				h = math.clamp(math.ceil(measure.AbsoluteSize.Y) + 16, 34, 84)
			end
			itemHeights[index] = h
			contentH += h + (if index > 1 then gap else 0)
		end
		measure:Destroy()
		local maxTotalH = math.min(310, math.max(overlaySize.Y - 16, 96))
		local listH = math.clamp(contentH, 34, maxTotalH - headerH - 1)
		local height = headerH + 1 + listH
		local below = pos.Y + buttonH + 4
		local openUp = below + height > overlaySize.Y - 8 and pos.Y - 4 - height >= 8
		if not openUp and below + height > overlaySize.Y - 8 then
			height = math.max(80, math.floor(overlaySize.Y - 8 - below))
			listH = math.max(34, height - headerH - 1)
		end
		local y = if openUp then math.max(8, pos.Y - height - 4) else below
		local px = math.clamp(math.floor(pos.X), 8, math.max(8, overlaySize.X - 8 - width))
		local baseY = math.floor(if openUp then y + height else y)

		local back: TextButton = create("TextButton", {
			Name = "DropdownBackdrop",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			ZIndex = 30,
			Parent = ctx.overlay,
		})
		backdrop = back
		back.Activated:Connect(closeDropdown)

		local popupFrame: Frame = create("Frame", {
			Name = "DropdownPopup",
			AnchorPoint = Vector2.new(0, if openUp then 1 else 0),
			Position = UDim2.fromOffset(px, baseY),
			Size = UDim2.fromOffset(math.floor(width), math.floor(height)),
			BackgroundColor3 = ctx.theme.Surface,
			BorderSizePixel = 0,
			ClipsDescendants = true,
			ZIndex = 31,
			Parent = ctx.overlay,
		})
		popup = popupFrame
		popupFrame:SetAttribute("OpenUp", openUp)
		addCorner(popupFrame, UDim.new(0, 8))
		addStroke(ctx, popupFrame)
		local popupScale: UIScale = create("UIScale", { Parent = popupFrame, Scale = 0.9 })
		tween(ctx, popupScale, EASE.Pop, { Scale = 1 })
		local slideFrom = if openUp then 14 else -14
		popupFrame.Position = UDim2.fromOffset(px, baseY + slideFrom)
		tween(
			ctx,
			popupFrame,
			TweenInfo.new(0.34, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
			{ Position = UDim2.fromOffset(px, baseY) }
		)

		-- Header: accent bar, title and option count.
		local head: Frame = create("Frame", {
			Name = "Header",
			Size = UDim2.new(1, 0, 0, headerH),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 32,
			Parent = popupFrame,
		})
		local headBar: Frame = create("Frame", {
			Name = "Bar",
			Position = UDim2.fromOffset(11, 11),
			Size = UDim2.fromOffset(3, 20),
			BackgroundColor3 = ctx.theme.Accent,
			BorderSizePixel = 0,
			ZIndex = 33,
			Parent = head,
		})
		addCorner(headBar, UDim.new(1, 0))
		create("TextLabel", {
			Name = "Title",
			Text = title,
			Position = UDim2.fromOffset(21, 4),
			Size = UDim2.new(1, -33, 0, 20),
			BackgroundTransparency = 1,
			FontFace = FONT_SEMI,
			TextSize = 14,
			TextColor3 = ctx.theme.Text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 33,
			Parent = head,
		})
		create("TextLabel", {
			Name = "Count",
			Text = tostring(#options) .. (if #options == 1 then " option" else " options"),
			Position = UDim2.fromOffset(21, 23),
			Size = UDim2.new(1, -33, 0, 15),
			BackgroundTransparency = 1,
			FontFace = FONT_REGULAR,
			TextSize = 11,
			TextColor3 = ctx.theme.TextMuted,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 33,
			Parent = head,
		})
		create("Frame", {
			Name = "Line",
			Position = UDim2.new(0, 0, 0, headerH),
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = ctx.theme.Stroke,
			BackgroundTransparency = 0.25,
			BorderSizePixel = 0,
			ZIndex = 33,
			Parent = popupFrame,
		})

		local list: ScrollingFrame = create("ScrollingFrame", {
			Name = "List",
			Position = UDim2.fromOffset(0, headerH + 1),
			Size = UDim2.new(1, 0, 1, -(headerH + 1)),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = ctx.theme.TextMuted,
			ClipsDescendants = true,
			ZIndex = 32,
			Parent = popupFrame,
		})
		addPadding(list, pad, pad + 3, pad, pad)
		addList(list, Enum.FillDirection.Vertical, gap)

		for index, option in options do
			local isSelected = option == value
			local itemH = itemHeights[index] or 34
			local item: TextButton = create("TextButton", {
				Name = "Option",
				LayoutOrder = index,
				Size = UDim2.new(1, 0, 0, itemH),
				BackgroundColor3 = ctx.theme.Accent,
				BackgroundTransparency = if isSelected then 0.82 else 1,
				BorderSizePixel = 0,
				AutoButtonColor = false,
				Text = "",
				ZIndex = 33,
				Parent = list,
			})
			addCorner(item, UDim.new(0, 5))
			local selBar: Frame = create("Frame", {
				Name = "Bar",
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, 0, 0.5, 0),
				Size = UDim2.fromOffset(2, 16),
				BackgroundColor3 = ctx.theme.Accent,
				BackgroundTransparency = if isSelected then 0 else 1,
				BorderSizePixel = 0,
				ZIndex = 34,
				Parent = item,
			})
			addCorner(selBar, UDim.new(1, 0))
			local radio: Frame = create("Frame", {
				Name = "Radio",
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, 10, 0.5, 0),
				Size = UDim2.fromOffset(16, 16),
				BackgroundColor3 = if isSelected then ctx.theme.Accent else ctx.theme.Track,
				BackgroundTransparency = if isSelected then 0 else 0.35,
				BorderSizePixel = 0,
				ZIndex = 34,
				Parent = item,
			})
			addCorner(radio, UDim.new(1, 0))
			local radioStroke = create("UIStroke", {
				Parent = radio,
				Color = if isSelected then ctx.theme.Accent else ctx.theme.TextMuted,
				Transparency = if isSelected then 0 else 0.55,
				Thickness = 1.4,
				ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			})
			local dot: Frame = create("Frame", {
				Name = "Dot",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(6, 6),
				BackgroundColor3 = Color3.fromRGB(255, 255, 255),
				BackgroundTransparency = if isSelected then 0 else 1,
				BorderSizePixel = 0,
				ZIndex = 35,
				Parent = radio,
			})
			addCorner(dot, UDim.new(1, 0))
			local label: TextLabel = create("TextLabel", {
				Name = "Label",
				Position = UDim2.fromOffset(34, 0),
				Size = UDim2.new(1, -(34 + 26), 1, 0),
				BackgroundTransparency = 1,
				FontFace = if isSelected then FONT_SEMI else FONT_REGULAR,
				TextSize = 14,
				TextColor3 = if isSelected then ctx.theme.Text else ctx.theme.TextMuted,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Center,
				TextWrapped = wrapped,
				TextTruncate = if wrapped then Enum.TextTruncate.None else Enum.TextTruncate.AtEnd,
				Text = option,
				TextTransparency = 1,
				ZIndex = 35,
				Parent = item,
			})
			tween(
				ctx,
				label,
				TweenInfo.new(
					0.14,
					Enum.EasingStyle.Quad,
					Enum.EasingDirection.Out,
					0,
					false,
					math.min(index - 1, 8) * 0.016
				),
				{ TextTransparency = 0 }
			)
			create("TextLabel", {
				Name = "Index",
				Text = string.format("%02d", index),
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -8, 0.5, 0),
				Size = UDim2.fromOffset(22, 16),
				BackgroundTransparency = 1,
				FontFace = FONT_SEMI,
				TextSize = 11,
				TextColor3 = if isSelected then ctx.theme.Accent else ctx.theme.TextMuted,
				TextXAlignment = Enum.TextXAlignment.Right,
				ZIndex = 35,
				Parent = item,
			})
			item.MouseEnter:Connect(function()
				if option ~= value then
					tween(
						ctx,
						item,
						EASE.Fast,
						{ BackgroundColor3 = ctx.theme.SurfaceHover, BackgroundTransparency = 0 }
					)
					tween(ctx, label, EASE.Fast, { TextColor3 = ctx.theme.Text })
					tween(ctx, radioStroke, EASE.Fast, { Transparency = 0.15, Color = ctx.theme.Text })
				end
			end)
			item.MouseLeave:Connect(function()
				if option ~= value then
					tween(ctx, item, EASE.Fast, { BackgroundColor3 = ctx.theme.Accent, BackgroundTransparency = 1 })
					tween(ctx, label, EASE.Fast, { TextColor3 = ctx.theme.TextMuted })
					tween(ctx, radioStroke, EASE.Fast, { Transparency = 0.55, Color = ctx.theme.TextMuted })
				end
			end)
			item.Activated:Connect(function()
				if not popup then
					return
				end
				choose(option, true, index)
				closeDropdown()
			end)
		end
		tween(ctx, arrow, EASE.Fast, { Rotation = 180 })
		ctx.closePopup = closeDropdown
	end

	button.Activated:Connect(openDropdown)

	element = makeElement(ctx, "Dropdown", cfg.Flag, value, function(v, _animate)
		choose(tostring(v or ""), true)
	end, row)
	if type(cfg.Callback) == "function" then
		element:OnChanged(cfg.Callback)
	end
	return element
end

local function toKeyCode(v: any): Enum.KeyCode?
	if typeof(v) == "EnumItem" then
		return if v.EnumType == Enum.KeyCode then (v :: any) else nil
	end
	if type(v) == "string" and v ~= "" then
		local ok, item = pcall(function()
			return (Enum.KeyCode :: any)[v]
		end)
		if ok and item then
			return item
		end
	end
	return nil
end

local function buildKeybind(ctx: Ctx, state: SectionState, cfg: any): Element
	local title = cfgTitle(cfg)
	local desc = cfgDesc(cfg)
	local row = createRow(state, title, if desc then 58 else 42, desc)
	addRowLabel(ctx, row, title, desc, 130)

	local chip: TextButton = create("TextButton", {
		Name = "Key",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.new(0, 0, 0, 28),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = ctx.theme.Surface,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Parent = row,
	})
	bind(ctx, chip, { BackgroundColor3 = "Surface" })
	addCorner(chip, UDim.new(0, 6))
	local chipStroke = addStroke(ctx, chip)
	addPadding(chip, 0, 10, 0, 10)
	local keyLabel = addText(ctx, chip, {
		Name = "KeyLabel",
		Text = "None",
		FontFace = FONT_SEMI,
		TextSize = 13,
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
	}, "TextMuted")

	local value: Enum.KeyCode? = toKeyCode(if cfg.Default ~= nil then cfg.Default else cfg.Value)
	local element: Element

	local function refresh()
		keyLabel.Text = prettyKey(value)
	end
	refresh()

	local function setKey(newKey: Enum.KeyCode?, emit: boolean)
		local changed = newKey ~= value
		value = newKey
		refresh()
		if changed and emit then
			element:_emit(value)
		end
	end

	element = makeElement(ctx, "Keybind", cfg.Flag, value, function(v, _animate)
		setKey(toKeyCode(v), true)
	end, row)
	if type(cfg.Callback) == "function" then
		element:OnChanged(cfg.Callback)
	end

	chip.Activated:Connect(function()
		if ctx.capturing then
			return
		end
		keyLabel.Text = "..."
		bind(ctx, keyLabel, { TextColor3 = "Accent" })
		bind(ctx, chipStroke, { Color = "Accent" })
		captureKey(ctx, function(key: Enum.KeyCode?, cancelled: boolean)
			bind(ctx, keyLabel, { TextColor3 = "TextMuted" })
			bind(ctx, chipStroke, { Color = "Stroke" })
			if cancelled then
				refresh()
			else
				setKey(key, true)
			end
		end)
	end)

	local handler = function(input: InputObject)
		if value ~= nil and input.KeyCode == value then
			element:_emit(value)
		end
	end
	table.insert(ctx.keyHandlers, handler)

	return element
end

local function buildLabel(ctx: Ctx, state: SectionState, text: any): Element
	local labelText = tostring(text or "")
	state.nextOrder += 1
	local row: Frame = create("Frame", {
		Name = "Label",
		LayoutOrder = state.nextOrder,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Parent = state.body,
	})
	addEntry(state, labelText, row)
	addText(ctx, row, {
		Name = "Text",
		Text = labelText,
		TextSize = 14,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
	}, "TextMuted")
	return makeElement(ctx, "Label", nil, labelText, function() end, row)
end

local function buildParagraph(ctx: Ctx, state: SectionState, cfg: any): Element
	if type(cfg) == "string" then
		cfg = { Text = cfg }
	end
	local title = tostring(cfg.Title or cfg.Name or "")
	local bodyText = tostring(cfg.Text or cfg.Desc or cfg.Description or "")

	state.nextOrder += 1
	local row: Frame = create("Frame", {
		Name = "Paragraph",
		LayoutOrder = state.nextOrder,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = ctx.theme.Surface,
		BorderSizePixel = 0,
		Parent = state.body,
	})
	bind(ctx, row, { BackgroundColor3 = "Surface" })
	addCorner(row, UDim.new(0, 6))
	addStroke(ctx, row)
	addPadding(row, 12, 12, 12, 12)
	addList(row, Enum.FillDirection.Vertical, 6)
	addEntry(state, if title ~= "" then title else bodyText, row, if title ~= "" then bodyText else nil)

	local order = 0
	if title ~= "" then
		order += 1
		addText(ctx, row, {
			Name = "Title",
			Text = title,
			FontFace = FONT_BOLD,
			TextSize = 15,
			LayoutOrder = order,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
		}, "Text")
	end
	if bodyText ~= "" then
		order += 1
		addText(ctx, row, {
			Name = "Body",
			Text = bodyText,
			TextSize = 14,
			LayoutOrder = order,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
		}, "TextMuted")
	end
	return makeElement(ctx, "Paragraph", nil, bodyText, function() end, row)
end

local function buildDivider(ctx: Ctx, state: SectionState)
	state.nextOrder += 1
	local row: Frame = create("Frame", {
		Name = "Divider",
		LayoutOrder = state.nextOrder,
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = ctx.theme.Stroke,
		BorderSizePixel = 0,
		Parent = state.body,
	})
	bind(ctx, row, { BackgroundColor3 = "Stroke" })
	addEntry(state, "Divider", row)
end

local function buildSpace(ctx: Ctx, state: SectionState, cfg: any): Element
	local columns = if type(cfg) == "table" and type(cfg.Columns) == "number" then cfg.Columns else 1
	state.nextOrder += 1
	local row: Frame = create("Frame", {
		Name = "Space",
		LayoutOrder = state.nextOrder,
		Size = UDim2.new(1, 0, 0, math.clamp(columns, 1, 6) * 8),
		BackgroundTransparency = 1,
		Parent = state.body,
	})
	return makeElement(ctx, "Space", nil, nil, function() end, row)
end

----------------------------------------------------------------------
-- Section (collapsible group of elements)
----------------------------------------------------------------------

local function buildSection(ctx: Ctx, tab: TabState, cfg: any): Section
	cfg = cfg or {}
	local name = cfgTitle(cfg)
	local column: Frame
	if cfg.Column == "Right" then
		column = tab.right
	elseif cfg.Column == "Left" then
		column = tab.left
	else
		tab.nextColumn += 1
		column = if tab.nextColumn % 2 == 1 then tab.left else tab.right
	end

	-- Each section is its own framed panel so groups are clearly separated.
	local frame: Frame = create("Frame", {
		Name = name,
		LayoutOrder = #tab.sections + 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = ctx.theme.Surface,
		BorderSizePixel = 0,
		Parent = column,
	})
	bind(ctx, frame, { BackgroundColor3 = "Surface" })
	addCorner(frame, UDim.new(0, 8))
	addStroke(ctx, frame)
	addPadding(frame, 12, 12, 12, 12)
	addList(frame, Enum.FillDirection.Vertical, 8)
	local headerLine: Frame = create("Frame", {
		Name = "Line",
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = ctx.theme.Stroke,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		Parent = frame,
	})
	bind(ctx, headerLine, { BackgroundColor3 = "Stroke" })
	local headerLineGradient = create("UIGradient", {
		Parent = headerLine,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(1, 1),
		}),
	})
	paint(ctx, headerLine, function()
		headerLine.BackgroundColor3 = ctx.theme.Accent:Lerp(ctx.theme.Stroke, 0.55)
		headerLineGradient.Color = ColorSequence.new(ctx.theme.Accent, ctx.theme.Accent2 or ctx.theme.Accent)
	end)

	local collapsible = cfg.Collapsible ~= false
	local header: Frame = create("Frame", {
		Name = "Header",
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 32),
		BackgroundTransparency = 1,
		Parent = frame,
	})
	local headerHover: Frame = create("Frame", {
		Name = "Hover",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = ctx.theme.SurfaceHover,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 0,
		Parent = header,
	})
	addCorner(headerHover, UDim.new(0, 6))
	bind(ctx, headerHover, { BackgroundColor3 = "SurfaceHover" })
	local titleLeft = 0
	if cfg.Icon then
		local iconTile: Frame = create("Frame", {
			Name = "IconTile",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 0, 0.5, 0),
			Size = UDim2.fromOffset(26, 26),
			BackgroundColor3 = ctx.theme.Accent,
			BackgroundTransparency = 0.86,
			BorderSizePixel = 0,
			Parent = header,
		})
		addCorner(iconTile, UDim.new(0, 7))
		paint(ctx, iconTile, function()
			iconTile.BackgroundColor3 = ctx.theme.Accent
		end)
		local icon = addIcon(ctx, iconTile, cfg.Icon, 16, "Accent")
		icon.AnchorPoint = Vector2.new(0.5, 0.5)
		icon.Position = UDim2.fromScale(0.5, 0.5)
		titleLeft = 34
	end
	addText(ctx, header, {
		Name = "Title",
		Text = name,
		FontFace = FONT_BOLD,
		TextSize = 16,
		Position = UDim2.fromOffset(titleLeft, 0),
		Size = UDim2.new(1, -(titleLeft + 48 + (if collapsible then 34 else 0)), 1, 0),
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, "Text")
	local countOffset = if collapsible then -38 else -2
	local countPill: Frame = create("Frame", {
		Name = "Count",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, countOffset, 0.5, 0),
		Size = UDim2.new(0, 0, 0, 20),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = ctx.theme.SurfaceHover,
		BorderSizePixel = 0,
		Parent = header,
	})
	addCorner(countPill, UDim.new(0, 5))
	bind(ctx, countPill, { BackgroundColor3 = "SurfaceHover" })
	local countStroke = addStroke(ctx, countPill)
	countStroke.Transparency = 0.5
	addPadding(countPill, 0, 6, 0, 6)
	local countLabel = addText(ctx, countPill, {
		Name = "Label",
		Text = "0",
		FontFace = FONT_SEMI,
		TextSize = 11,
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		TextXAlignment = Enum.TextXAlignment.Center,
	}, "TextMuted")
	local headerHit: TextButton? = nil
	if collapsible then
		headerHit = create("TextButton", {
			Name = "HeaderHit",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			Parent = header,
		})
		headerHit.MouseEnter:Connect(function()
			tween(ctx, headerHover, EASE.Fast, { BackgroundTransparency = 0.55 })
		end)
		headerHit.MouseLeave:Connect(function()
			tween(ctx, headerHover, EASE.Fast, { BackgroundTransparency = 1 })
		end)
	end

	local body: Frame = create("Frame", {
		Name = "Body",
		LayoutOrder = 3,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Parent = frame,
	})
	local bodyList = addList(body, Enum.FillDirection.Vertical, 8)

	local state: SectionState = {
		ctx = ctx,
		name = name,
		nameLower = name:lower(),
		frame = frame,
		body = body,
		entries = {},
		countLabel = countLabel,
		hidden = false,
		nextOrder = 0,
	}
	table.insert(tab.sections, state)

	-- Collapse: the body stays "visible" (clipped to height 0) so its layout keeps measuring.
	local collapsed = false
	local chevron: ImageLabel? = nil
	local function setCollapsed(value: boolean, animate: boolean)
		if value == collapsed then
			return
		end
		collapsed = value
		if chevron then
			tween(ctx, chevron, EASE.Base, { Rotation = if value then 180 else 0 })
		end
		local contentH = bodyList.AbsoluteContentSize.Y
		if not animate or ctx.reducedMotion then
			if value then
				body.ClipsDescendants = true
				body.AutomaticSize = Enum.AutomaticSize.None
				body.Size = UDim2.new(1, 0, 0, 0)
			else
				body.ClipsDescendants = false
				body.AutomaticSize = Enum.AutomaticSize.Y
				body.Size = UDim2.new(1, 0, 0, 0)
			end
			return
		end
		body.ClipsDescendants = true
		if value then
			body.AutomaticSize = Enum.AutomaticSize.None
			body.Size = UDim2.new(1, 0, 0, contentH)
			tween(ctx, body, EASE.Base, { Size = UDim2.new(1, 0, 0, 0) })
		else
			local t = tween(ctx, body, EASE.Base, { Size = UDim2.new(1, 0, 0, contentH) })
			if t then
				t.Completed:Once(function(playback: Enum.PlaybackState)
					if playback == Enum.PlaybackState.Completed and not collapsed then
						body.AutomaticSize = Enum.AutomaticSize.Y
						body.Size = UDim2.new(1, 0, 0, 0)
						body.ClipsDescendants = false
					end
				end)
			end
		end
	end

	if headerHit then
		headerHit.Activated:Connect(function()
			setCollapsed(not collapsed, true)
		end)
	end

	if collapsible then
		local toggle: TextButton = create("TextButton", {
			Name = "Collapse",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, 0, 0.5, 0),
			Size = UDim2.fromOffset(30, 26),
			BackgroundColor3 = ctx.theme.Surface,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			Parent = header,
		})
		bind(ctx, toggle, { BackgroundColor3 = "Surface" })
		addCorner(toggle, UDim.new(0, 5))
		addStroke(ctx, toggle)
		local icon = addIcon(ctx, toggle, "chevron-down", 16, "TextMuted")
		icon.AnchorPoint = Vector2.new(0.5, 0.5)
		icon.Position = UDim2.fromScale(0.5, 0.5)
		chevron = icon
		toggle.MouseEnter:Connect(function()
			tween(ctx, toggle, EASE.Fast, { BackgroundColor3 = ctx.theme.SurfaceHover })
		end)
		toggle.MouseLeave:Connect(function()
			tween(ctx, toggle, EASE.Fast, { BackgroundColor3 = ctx.theme.Surface })
		end)
		toggle.Activated:Connect(function()
			setCollapsed(not collapsed, true)
		end)
	end
	if cfg.Collapsed then
		setCollapsed(true, false)
	end

	local section: any = { Name = name }
	section.AddToggle = function(_: any, c: any)
		return buildToggle(ctx, state, c)
	end
	section.AddButton = function(_: any, c: any)
		return buildButton(ctx, state, c)
	end
	section.AddSlider = function(_: any, c: any)
		return buildSlider(ctx, state, c)
	end
	section.AddInput = function(_: any, c: any)
		return buildInput(ctx, state, c)
	end
	section.AddDropdown = function(_: any, c: any)
		return buildDropdown(ctx, state, c)
	end
	section.AddKeybind = function(_: any, c: any)
		return buildKeybind(ctx, state, c)
	end
	section.AddLabel = function(_: any, text: any)
		return buildLabel(ctx, state, text)
	end
	section.AddParagraph = function(_: any, c: any)
		return buildParagraph(ctx, state, c)
	end
	section.AddDivider = function(_: any)
		buildDivider(ctx, state)
	end
	section.AddSpace = function(_: any, c: any?)
		return buildSpace(ctx, state, c)
	end
	section.SetCollapsed = function(_: any, value: boolean)
		setCollapsed(value, true)
	end
	section.SetVisible = function(_: any, visible: boolean)
		state.hidden = not visible
		frame.Visible = visible
	end
	section.Destroy = function(_: any)
		local index = table.find(tab.sections, state)
		if index then
			table.remove(tab.sections, index)
		end
		frame:Destroy()
	end
	-- WindUI-style names
	section.Toggle = section.AddToggle
	section.Button = section.AddButton
	section.Slider = section.AddSlider
	section.Input = section.AddInput
	section.Dropdown = section.AddDropdown
	section.Keybind = section.AddKeybind
	section.Label = section.AddLabel
	section.Paragraph = section.AddParagraph
	section.Divider = section.AddDivider
	section.Space = section.AddSpace
	-- Nested section: adds a sub heading or a paragraph, then returns the same section.
	section.Section = function(_: any, c: any?)
		c = c or {}
		local subTitle = if type(c.Title) == "string" and c.Title ~= ""
			then c.Title
			elseif type(c.Name) == "string" and c.Name ~= "" then c.Name
			else nil
		local subText = c.Text or c.Desc or c.Description
		if type(subText) == "string" and subText ~= "" then
			buildParagraph(ctx, state, { Title = subTitle, Text = subText })
		elseif subTitle then
			state.nextOrder += 1
			local row: Frame = create("Frame", {
				Name = "SubSection",
				LayoutOrder = state.nextOrder,
				Size = UDim2.new(1, 0, 0, 26),
				BackgroundTransparency = 1,
				Parent = body,
			})
			addEntry(state, subTitle, row)
			addText(ctx, row, {
				Name = "Title",
				Text = subTitle,
				FontFace = FONT_SEMI,
				TextSize = 14,
				Size = UDim2.new(1, 0, 1, 0),
				TextTruncate = Enum.TextTruncate.AtEnd,
			}, "TextMuted")
		end
		return section
	end
	return section
end

----------------------------------------------------------------------
-- Search filter (per tab)
----------------------------------------------------------------------

local function filterTab(tab: TabState, query: string)
	local q = query:lower()
	local anyVisible = false
	for _, sec in tab.sections do
		local secMatch = q == "" or sec.nameLower:find(q, 1, true) ~= nil
		local secAny = false
		for _, entry in sec.entries do
			local matches = secMatch
				or entry.nameLower:find(q, 1, true) ~= nil
				or (entry.descLower ~= nil and entry.descLower:find(q, 1, true) ~= nil)
			entry.filtered = not matches
			applyEntry(entry)
			if not entry.filtered and not entry.hidden then
				secAny = true
			end
		end
		local show = secAny or (#sec.entries == 0 and secMatch)
		sec.frame.Visible = show and not sec.hidden
		if show and not sec.hidden then
			anyVisible = true
		end
	end
	tab.empty.Visible = q ~= "" and not anyVisible
end

----------------------------------------------------------------------
-- Tab
----------------------------------------------------------------------

local function buildTab(
	ctx: Ctx,
	tabsScroll: ScrollingFrame,
	pages: Frame,
	cfg: TabConfig,
	order: number,
	onSelect: (tab: TabState) -> (),
	nav: { collapsed: () -> boolean }?
): (TabState, Tab)
	local name = cfgTitle(cfg)
	-- Sidebar item: glyph on the left, label that fades out when the rail collapses,
	-- and a glowing accent indicator that grows on the left edge when selected.
	local button: TextButton = create("TextButton", {
		Name = name,
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundColor3 = ctx.theme.SurfaceHover,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Parent = tabsScroll,
	})
	addCorner(button, UDim.new(0, 7))
	local stroke = addStroke(ctx, button)
	stroke.Transparency = 1
	local buttonGradient = create("UIGradient", { Parent = button, Rotation = 0 })
	local buttonScale: UIScale = create("UIScale", { Parent = button })
	local indicator: Frame = create("Frame", {
		Name = "Indicator",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(3, 0),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = button,
	})
	addCorner(indicator, UDim.new(1, 0))
	local indicatorGradient = create("UIGradient", {
		Parent = indicator,
		Rotation = 90,
	})
	local icon: ImageLabel? = nil
	local initial: TextLabel? = nil
	if cfg.Icon then
		icon = addIcon(ctx, button, cfg.Icon, 18, "TextMuted")
		icon.AnchorPoint = Vector2.new(0, 0.5)
		icon.Position = UDim2.new(0, 16, 0.5, 0)
		icon.ZIndex = 2
	else
		-- No icon given: show the first letter so the collapsed rail is still readable.
		initial = addText(ctx, button, {
			Name = "Initial",
			Text = string.upper(string.sub(name, 1, 1)),
			FontFace = FONT_BOLD,
			TextSize = 13,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0, 25, 0.5, 0),
			Size = UDim2.fromOffset(20, 20),
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 2,
		}, "TextMuted")
	end
	local label = addText(ctx, button, {
		Name = "Label",
		Text = name,
		FontFace = FONT_SEMI,
		TextSize = 14,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 44, 0.5, 0),
		Size = UDim2.new(1, -52, 1, 0),
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 2,
	}, "TextMuted")

	local page: ScrollingFrame = create("ScrollingFrame", {
		Name = name,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = ctx.theme.TextMuted,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Visible = false,
		Parent = pages,
	})
	bind(ctx, page, { ScrollBarImageColor3 = "TextMuted" })
	addPadding(page, 10, PAGE_PAD, 24, PAGE_PAD)
	addList(page, Enum.FillDirection.Vertical, 18)

	local header: Frame = create("Frame", {
		Name = "Header",
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Parent = page,
	})
	addList(header, Enum.FillDirection.Vertical, 4)
	-- Small tracked eyebrow above the page title, like a section label in a desktop app.
	addText(ctx, header, {
		Name = "Kicker",
		Text = tracked(name),
		FontFace = FONT_BOLD,
		TextSize = 11,
		LayoutOrder = 0,
		Size = UDim2.new(1, 0, 0, 14),
	}, "Accent")
	local titleLabel = addText(ctx, header, {
		Name = "Title",
		Text = cfg.Title or name,
		FontFace = FONT_BOLD,
		TextSize = 29,
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 38),
	}, "Text")
	local description = cfgDesc(cfg) or ""
	local descLabel = addText(ctx, header, {
		Name = "Description",
		Text = description,
		TextSize = 15,
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		LineHeight = 1.15,
		Visible = description ~= "",
	}, "TextMuted")

	local columns: Frame = create("Frame", {
		Name = "Columns",
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Parent = page,
	})
	local columnsList = addList(columns, Enum.FillDirection.Horizontal, 12)
	local function makeColumn(colName: string, colOrder: number): Frame
		local col: Frame = create("Frame", {
			Name = colName,
			LayoutOrder = colOrder,
			Size = UDim2.new(0.5, -6, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Parent = columns,
		})
		addList(col, Enum.FillDirection.Vertical, 14)
		return col
	end
	local left = makeColumn("Left", 1)
	local right = makeColumn("Right", 2)

	local empty = addText(ctx, page, {
		Name = "Empty",
		Text = "No matching settings",
		LayoutOrder = 3,
		Size = UDim2.new(1, 0, 0, 40),
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	}, "TextMuted")

	local function relayout()
		local stacked = page.AbsoluteSize.X < STACK_BREAKPOINT
		columnsList.FillDirection = if stacked then Enum.FillDirection.Vertical else Enum.FillDirection.Horizontal
		columnsList.Padding = UDim.new(0, if stacked then 16 else 12)
		local size = if stacked then UDim2.new(1, 0, 0, 0) else UDim2.new(0.5, -6, 0, 0)
		left.Size = size
		right.Size = size
	end
	ctx.maid:Give(page:GetPropertyChangedSignal("AbsoluteSize"):Connect(relayout))
	relayout()

	local isActive = false
	local hover = false
	local collapsed = false
	local function refresh(animate: boolean)
		local t = ctx.theme
		local function set(inst: any, prop: string, value: any)
			if animate then
				tween(ctx, inst, EASE.Fast, { [prop] = value })
			else
				inst[prop] = value
			end
		end
		local function tint(color: Color3)
			if icon then
				set(icon, "ImageColor3", color)
			elseif initial then
				set(initial, "TextColor3", color)
			end
		end
		-- Indicator bar on the left edge: grows and lights up when the tab is active.
		set(indicator, "Size", UDim2.fromOffset(3, if isActive then 18 else 6))
		set(indicator, "BackgroundTransparency", if isActive then 0 else 1)
		if isActive then
			set(button, "BackgroundTransparency", 0)
			buttonGradient.Color = ColorSequence.new(
				t.Accent:Lerp(t.Surface, 0.76),
				t.Accent:Lerp(t.Background, 0.93)
			)
			buttonGradient.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(0.55, 0.06),
				NumberSequenceKeypoint.new(1, 0.45),
			})
			set(stroke, "Transparency", 0.55)
			stroke.Color = t.Accent:Lerp(t.Surface, 0.45)
			set(label, "TextColor3", t.Text)
			tint(t.Accent)
		elseif hover then
			set(button, "BackgroundTransparency", 0)
			buttonGradient.Color = ColorSequence.new(t.SurfaceHover, t.SurfaceHover)
			buttonGradient.Transparency = NumberSequence.new(0)
			set(stroke, "Transparency", 0.7)
			stroke.Color = t.Stroke
			set(label, "TextColor3", t.Text)
			tint(t.Text)
		else
			set(button, "BackgroundTransparency", 1)
			set(stroke, "Transparency", 1)
			set(label, "TextColor3", t.TextMuted)
			tint(t.TextMuted)
		end
	end
	paint(ctx, button, function()
		refresh(false)
	end)

	local function setCollapsed(value: boolean, animate: boolean?)
		if collapsed == value then
			return
		end
		collapsed = value
		local target = if value then 1 else 0
		if animate and not ctx.reducedMotion then
			tween(ctx, label, EASE.Base, { TextTransparency = target })
		else
			label.TextTransparency = target
		end
	end
	if nav and nav.collapsed() then
		collapsed = true
		label.TextTransparency = 1
	end

	button.MouseEnter:Connect(function()
		hover = true
		refresh(true)
		if collapsed then
			showTooltip(ctx, name)
		end
	end)
	button.MouseLeave:Connect(function()
		hover = false
		refresh(true)
		hideTooltip(ctx)
	end)

	local state: TabState = {
		name = name,
		button = button,
		page = page,
		titleLabel = titleLabel,
		descLabel = descLabel,
		left = left,
		right = right,
		empty = empty,
		sections = {},
		nextColumn = 0,
		setActive = function(active: boolean)
			isActive = active
			page.Visible = active
			refresh(true)
			if active then
				buttonScale.Scale = 0.95
				tween(ctx, buttonScale, EASE.Pop, { Scale = 1 })
				page.Position = UDim2.fromOffset(12, 0)
				tween(ctx, page, EASE.Slow, { Position = UDim2.fromOffset(0, 0) })
			end
		end,
		setCollapsed = setCollapsed,
	}
	paint(ctx, indicator, function()
		indicatorGradient.Color = ColorSequence.new(ctx.theme.Accent2 or ctx.theme.Accent, ctx.theme.Accent)
	end)
	button.Activated:Connect(function()
		onSelect(state)
	end)

	-- Elements added directly on the tab go to an automatic "General" section.
	local autoSection: Section? = nil
	local function auto(): Section
		if not autoSection then
			autoSection = buildSection(ctx, state, { Name = "General", Column = "Left", Collapsible = false })
		end
		return autoSection
	end

	local tab: any = {
		Name = name,
		AddSection = function(_: any, c: any)
			return buildSection(ctx, state, c)
		end,
		Section = function(_: any, c: any)
			return buildSection(ctx, state, c)
		end,
		Select = function(_: any)
			onSelect(state)
		end,
		SetTitle = function(_: any, title: string, desc: string?)
			titleLabel.Text = title
			if desc then
				descLabel.Text = desc
				descLabel.Visible = desc ~= ""
			end
		end,
		Toggle = function(_: any, c: any)
			return auto():AddToggle(c)
		end,
		Button = function(_: any, c: any)
			return auto():AddButton(c)
		end,
		Slider = function(_: any, c: any)
			return auto():AddSlider(c)
		end,
		Input = function(_: any, c: any)
			return auto():AddInput(c)
		end,
		Dropdown = function(_: any, c: any)
			return auto():AddDropdown(c)
		end,
		Keybind = function(_: any, c: any)
			return auto():AddKeybind(c)
		end,
		Label = function(_: any, text: any)
			return auto():AddLabel(text)
		end,
		Paragraph = function(_: any, c: any)
			return auto():AddParagraph(c)
		end,
		Divider = function(_: any)
			auto():AddDivider()
		end,
		Space = function(_: any, c: any?)
			return auto():AddSpace(c)
		end,
	}
	return state, tab
end

----------------------------------------------------------------------
-- Notifications (toasts)
----------------------------------------------------------------------

local TOAST_ICON = { Info = "info", Success = "circle-check", Warning = "triangle-alert", Error = "circle-alert" }
local TOAST_TOKEN = { Info = "Accent", Success = "Success", Warning = "Warning", Error = "Danger" }

local function notify(ctx: Ctx, cfg: any)
	local kind = cfg.Type or "Info"
	local token = TOAST_TOKEN[kind] or "Accent"
	local duration = tonumber(cfg.Duration) or 4
	local title = tostring(cfg.Title or "")
	local content = tostring(cfg.Content or cfg.Desc or "")

	local wrap: Frame = create("Frame", {
		Name = "ToastWrap",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Parent = ctx.notifyHolder,
	})
	local toast: Frame = create("Frame", {
		Name = "Toast",
		Position = UDim2.fromOffset(110, 0),
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = ctx.theme.Surface,
		BorderSizePixel = 0,
		Parent = wrap,
	})
	bind(ctx, toast, { BackgroundColor3 = "Surface" })
	addCorner(toast, UDim.new(0, 8))
	addStroke(ctx, toast)
	local toastEdge: Frame = create("Frame", {
		Name = "Edge",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(0, 3, 1, -18),
		BackgroundColor3 = ctx.theme[token],
		BorderSizePixel = 0,
		Parent = toast,
	})
	addCorner(toastEdge, UDim.new(1, 0))
	bind(ctx, toastEdge, { BackgroundColor3 = token })
	local toastScale: UIScale = create("UIScale", { Parent = toast, Scale = 0.96 })

	local body: Frame = create("Frame", {
		Name = "Body",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Parent = toast,
	})
	addPadding(body, 12, 14, 14, 14)
	addList(body, Enum.FillDirection.Horizontal, 10)
	local iconWrap: Frame = create("Frame", {
		Name = "IconWrap",
		LayoutOrder = 1,
		Size = UDim2.fromOffset(28, 28),
		BackgroundColor3 = ctx.theme[token],
		BackgroundTransparency = 0.82,
		BorderSizePixel = 0,
		Parent = body,
	})
	addCorner(iconWrap, UDim.new(0, 6))
	bind(ctx, iconWrap, { BackgroundColor3 = token })
	local icon = addIcon(ctx, iconWrap, TOAST_ICON[kind], 16, token)
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.Position = UDim2.fromScale(0.5, 0.5)
	local texts: Frame = create("Frame", {
		Name = "Texts",
		LayoutOrder = 2,
		Size = UDim2.new(0, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Parent = body,
	})
	create("UIFlexItem", { FlexMode = Enum.UIFlexMode.Fill, Parent = texts })
	addList(texts, Enum.FillDirection.Vertical, 2)
	addText(ctx, texts, {
		Name = "Title",
		Text = title,
		FontFace = FONT_BOLD,
		TextSize = 15,
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
	}, "Text")
	if content ~= "" then
		addText(ctx, texts, {
			Name = "Content",
			Text = content,
			TextSize = 13,
			LayoutOrder = 2,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
		}, "TextMuted")
	end

	local bar: Frame = create("Frame", {
		Name = "Timer",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 2),
		BackgroundColor3 = ctx.theme[token],
		BorderSizePixel = 0,
		Parent = toast,
	})
	bind(ctx, bar, { BackgroundColor3 = token })

	local dismissed = false
	local function dismiss()
		if dismissed then
			return
		end
		dismissed = true
		local index = table.find(ctx.toasts, dismiss)
		if index then
			table.remove(ctx.toasts, index)
		end
		tween(ctx, toastScale, EASE.Fast, { Scale = 0.9 })
		local t = tween(ctx, toast, EASE.Base, { Position = UDim2.fromOffset(110, 0) })
		if t then
			t.Completed:Once(function()
				wrap:Destroy()
			end)
		else
			wrap:Destroy()
		end
	end

	table.insert(ctx.toasts, dismiss)
	if #ctx.toasts > 5 then
		local oldest = ctx.toasts[1]
		oldest()
	end

	tween(ctx, toast, EASE.Pop, { Position = UDim2.fromOffset(0, 0) })
	tween(ctx, toastScale, EASE.Pop, { Scale = 1 })
	tween(ctx, bar, TweenInfo.new(duration, Enum.EasingStyle.Linear), { Size = UDim2.new(0, 0, 0, 2) })
	task.delay(duration, dismiss)
	toast.InputBegan:Connect(function(input: InputObject)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			dismiss()
		end
	end)
end

----------------------------------------------------------------------
-- Config (flags <-> JSON)
----------------------------------------------------------------------

local function exportConfig(ctx: Ctx): string
	local data: { [string]: any } = {}
	for flag, element in ctx.flags do
		local value = element.Value
		if element.Kind == "Keybind" then
			data[flag] = if value ~= nil then (value :: EnumItem).Name else ""
		elseif
			element.Kind ~= "Button"
			and element.Kind ~= "Label"
			and element.Kind ~= "Paragraph"
			and element.Kind ~= "Space"
		then
			data[flag] = value
		end
	end
	return HttpService:JSONEncode(data)
end

local function importConfig(ctx: Ctx, json: string): boolean
	local ok, decoded = pcall(function()
		return HttpService:JSONDecode(json)
	end)
	if not ok or type(decoded) ~= "table" then
		return false
	end
	for flag, value in decoded do
		local element = ctx.flags[flag]
		if element then
			if element.Kind == "Toggle" then
				element:Set(value == true or value == "true")
			elseif element.Kind == "Slider" then
				local numberValue = tonumber(value)
				if numberValue then
					element:Set(numberValue)
				end
			elseif element.Kind == "Keybind" then
				element:Set(tostring(value or ""))
			else
				element:Set(value)
			end
		end
	end
	return true
end

local function configPath(folder: string, name: string): string
	local safe = name:gsub("[^%w_%-%s]", "")
	return folder .. "/" .. safe .. ".json"
end

----------------------------------------------------------------------
-- Theme resolve / apply
----------------------------------------------------------------------

local function resolveTheme(theme: (string | Theme)?): (Theme, string)
	if type(theme) == "table" then
		local merged = table.clone(Themes.Dark)
		for token, color in theme do
			merged[token] = color
		end
		return merged, "Custom"
	end
	local name = "Dark"
	if type(theme) == "string" and Themes[theme] then
		name = theme
	end
	return Themes[name], name
end

local function applyTheme(ctx: Ctx, theme: string | Theme)
	local resolved, name = resolveTheme(theme)
	closePopup(ctx)
	ctx.theme = resolved
	ctx.themeName = name
	local dead: { any } = {}
	for inst, map in ctx.bindings do
		if inst.Parent == nil then
			table.insert(dead, inst)
		else
			local target: any = inst
			for prop, token in map do
				local ok = pcall(function()
					target[prop] = resolved[token]
				end)
				if not ok then
					warn("[NovaUI] theme token missing: " .. tostring(token))
				end
			end
		end
	end
	for _, inst in dead do
		ctx.bindings[inst] = nil
	end
	for i = #ctx.painters, 1, -1 do
		local painter = ctx.painters[i]
		local inst = painter.inst
		if inst ~= nil and inst.Parent == nil then
			table.remove(ctx.painters, i)
		else
			pcall(painter.fn)
		end
	end
end

----------------------------------------------------------------------
-- Window
----------------------------------------------------------------------

local NovaUI = {}
NovaUI.Version = "1.7.0"
NovaUI.Themes = Themes
NovaUI.Windows = {} :: { Window }
NovaUI.Icons = {
	Register = function(name: string, image: string | number)
		IconService.custom[name] = if type(image) == "number" then "rbxassetid://" .. tostring(image) else image
	end,
	SetDefaultPack = function(pack: string)
		IconService.defaultPack = pack
	end,
	Resolve = resolveIcon,
}

local function createWindow(cfg: WindowConfig): Window
	local theme, themeName = resolveTheme(cfg.Theme)
	local touch = UserInputService.TouchEnabled
	local camera = workspace.CurrentCamera
	local vp0 = if camera then camera.ViewportSize else Vector2.new(1280, 720)

	local desired = cfg.Size or Vector2.new(860, 540)
	local minSizeCfg = cfg.MinSize or Vector2.new(440, 300)
	local minSize = Vector2.new(math.min(minSizeCfg.X, vp0.X - 24), math.min(minSizeCfg.Y, vp0.Y - 24))

	local gui: ScreenGui = create("ScreenGui", {
		Name = "NovaUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = cfg.DisplayOrder or (100 + #NovaUI.Windows),
		IgnoreGuiInset = true,
	})
	local main: Frame = create("Frame", {
		Name = "Main",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(math.min(desired.X, vp0.X - 24), math.min(desired.Y, vp0.Y - 24)),
		BackgroundColor3 = theme.Background,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Active = true,
		Parent = gui,
	})
	local overlay: Frame = create("Frame", {
		Name = "Overlay",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 10,
		Parent = gui,
	})
	local tooltip: Frame = create("Frame", {
		Name = "Tooltip",
		Size = UDim2.new(0, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundColor3 = theme.SurfaceActive,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 100,
		Parent = overlay,
	})
	local tooltipLabel: TextLabel = create("TextLabel", {
		Name = "Text",
		Size = UDim2.new(0, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundTransparency = 1,
		FontFace = FONT_REGULAR,
		TextSize = 13,
		TextColor3 = theme.Text,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
		ZIndex = 101,
		Parent = tooltip,
	})
	create("UISizeConstraint", { MaxSize = Vector2.new(240, 600), Parent = tooltipLabel })
	local notifyHolder: Frame = create("Frame", {
		Name = "Notifications",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -16, 1, -16),
		Size = UDim2.new(1, -32, 1, -32),
		BackgroundTransparency = 1,
		ZIndex = 20,
		Parent = gui,
	})
	create("UISizeConstraint", { MaxSize = Vector2.new(320, 100000), Parent = notifyHolder })
	addList(notifyHolder, Enum.FillDirection.Vertical, 8, Enum.HorizontalAlignment.Right, Enum.VerticalAlignment.Bottom)

	local ctx: Ctx = {
		theme = theme,
		themeName = themeName,
		gui = gui,
		main = main,
		overlay = overlay,
		tooltip = tooltip,
		tooltipLabel = tooltipLabel,
		notifyHolder = notifyHolder,
		toasts = {},
		maid = Maid.new(),
		bindings = {},
		bindingCount = 0,
		painters = {},
		keyHandlers = {},
		flags = {},
		reducedMotion = cfg.ReducedMotion == true,
		activePage = nil,
		closePopup = nil,
		capturing = false,
		toggleKey = if cfg.ToggleKey == nil then Enum.KeyCode.RightShift else (cfg.ToggleKey :: any),
		touch = touch,
	}

	-- Chrome of the window itself
	bind(ctx, main, { BackgroundColor3 = "Background" })
	addCorner(main, UDim.new(0, 8))
	local mainStroke = addStroke(ctx, main)
	mainStroke.Transparency = 0.35
	paint(ctx, mainStroke, function()
		mainStroke.Color = ctx.theme.Accent:Lerp(ctx.theme.Stroke, 0.55)
	end)
	loopTween(
		ctx,
		mainStroke,
		TweenInfo.new(2.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ Transparency = 0.6 }
	)
	local mainScale: UIScale = create("UIScale", { Parent = main })

	-- Layered background: vertical gradient plus soft color glows.
	-- Plain Frame (not CanvasGroup) so text stays crisp and not rasterized.
	local content: Frame = create("Frame", {
		Name = "Content",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = main,
	})
	local bgGradient: UIGradient = create("UIGradient", { Rotation = 90, Parent = main })
	local glowA: Frame = create("Frame", {
		Name = "GlowA",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.82, 0.2),
		Size = UDim2.fromOffset(320, 320),
		BackgroundTransparency = 0.8,
		BorderSizePixel = 0,
		ZIndex = 0,
		Parent = main,
	})
	addCorner(glowA, UDim.new(1, 0))
	local glowB: Frame = create("Frame", {
		Name = "GlowB",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.14, 0.86),
		Size = UDim2.fromOffset(260, 260),
		BackgroundTransparency = 0.86,
		BorderSizePixel = 0,
		ZIndex = 0,
		Parent = main,
	})
	addCorner(glowB, UDim.new(1, 0))
	paint(ctx, main, function()
		local bg = ctx.theme.Background
		bgGradient.Color = ColorSequence.new(bg:Lerp(Color3.new(1, 1, 1), 0.07), bg:Lerp(Color3.new(0, 0, 0), 0.2))
		glowA.BackgroundColor3 = ctx.theme.Accent
		glowB.BackgroundColor3 = ctx.theme.Accent:Lerp(ctx.theme.Background, 0.25)
	end)
	bind(ctx, tooltip, { BackgroundColor3 = "SurfaceActive" })
	bind(ctx, tooltipLabel, { TextColor3 = "Text" })
	addCorner(tooltip, UDim.new(0, 6))
	addStroke(ctx, tooltip)
	addPadding(tooltip, 7, 10, 7, 10)

	local state = {
		size = Vector2.new(main.Size.X.Offset, main.Size.Y.Offset),
		visible = true,
		minimized = false,
		maximized = false,
		restoreSize = Vector2.zero,
		restorePos = UDim2.new(),
		hintShown = false,
		destroyed = false,
		sidebarExpanded = cfg.Sidebar ~= false and cfg.SidebarCollapsed ~= true,
		sidebarAuto = false,
	}

	local function viewport(): Vector2
		local abs = gui.AbsoluteSize
		if abs.X > 0 and abs.Y > 0 then
			return abs
		end
		return vp0
	end

	----------------------------------------------------------------
	-- Top bar
	----------------------------------------------------------------
	local topbar: Frame = create("Frame", {
		Name = "Topbar",
		Size = UDim2.new(1, 0, 0, TOPBAR_H),
		BackgroundTransparency = 1,
		Parent = content,
	})
	local topbarLine: Frame = create("Frame", {
		Name = "Divider",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, 0),
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = ctx.theme.Stroke,
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		Parent = topbar,
	})
	bind(ctx, topbarLine, { BackgroundColor3 = "Stroke" })
	local titleHolder: Frame = create("Frame", {
		Name = "TitleHolder",
		Position = UDim2.fromOffset(PAD + 6, 0),
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Parent = topbar,
	})
	addList(titleHolder, Enum.FillDirection.Vertical, 0, nil, Enum.VerticalAlignment.Center)
	local titleRow: Frame = create("Frame", {
		Name = "TitleRow",
		LayoutOrder = 1,
		Size = UDim2.new(0, 0, 0, 36),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Parent = titleHolder,
	})
	addList(titleRow, Enum.FillDirection.Horizontal, 12, nil, Enum.VerticalAlignment.Center)
	if cfg.Icon then
		-- Fluent-style app tile in the title bar.
		local iconTile: Frame = create("Frame", {
			Name = "AppIcon",
			LayoutOrder = 0,
			Size = UDim2.fromOffset(36, 36),
			BackgroundColor3 = ctx.theme.Accent,
			BackgroundTransparency = 0.82,
			BorderSizePixel = 0,
			Parent = titleRow,
		})
		addCorner(iconTile, UDim.new(0, 9))
		local tileGradient = create("UIGradient", { Parent = iconTile, Rotation = 45 })
		local tileStroke = addStroke(ctx, iconTile)
		tileStroke.Transparency = 0.45
		paint(ctx, iconTile, function()
			iconTile.BackgroundColor3 = ctx.theme.Accent
			tileGradient.Color = ColorSequence.new(ctx.theme.Accent, ctx.theme.Accent2 or ctx.theme.Accent)
			tileStroke.Color = ctx.theme.Accent
		end)
		local windowIcon = addIcon(ctx, iconTile, cfg.Icon, 20, "Accent")
		windowIcon.AnchorPoint = Vector2.new(0.5, 0.5)
		windowIcon.Position = UDim2.fromScale(0.5, 0.5)
		paint(ctx, windowIcon, function()
			windowIcon.ImageColor3 = ctx.theme.Accent:Lerp(Color3.new(1, 1, 1), 0.72)
		end)
	end
	local titleText = addText(ctx, titleRow, {
		Name = "Title",
		Text = tostring(cfg.Title or "NovaUI"),
		FontFace = FONT_BOLD,
		TextSize = 27,
		LayoutOrder = 1,
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
	}, "Text")
	local titleGradient = create("UIGradient", {
		Parent = titleText,
		Rotation = 0,
		Color = ColorSequence.new(theme.Text, theme.Accent2 or theme.Accent),
	})
	paint(ctx, titleText, function()
		titleGradient.Color = ColorSequence.new(ctx.theme.Text, ctx.theme.Accent2 or ctx.theme.Accent)
	end)
	local subtitleText = tostring(cfg.Subtitle or "")
	if subtitleText ~= "" then
		addText(ctx, titleHolder, {
			Name = "Subtitle",
			Text = subtitleText,
			LayoutOrder = 2,
			FontFace = FONT_SEMI,
			TextSize = 13,
			Size = UDim2.new(0, 0, 0, 17),
			AutomaticSize = Enum.AutomaticSize.X,
		}, "Accent")
	end

	local tagCount = 0
	local function addTag(tagCfg: any)
		local tagTitle = if type(tagCfg) == "string"
			then tagCfg
			elseif type(tagCfg) == "table" then tostring(tagCfg.Title or tagCfg.Name or "")
			else ""
		if tagTitle == "" then
			return
		end
		tagCount += 1
		local customColor: Color3? = if type(tagCfg) == "table" and typeof(tagCfg.Color) == "Color3"
			then tagCfg.Color :: Color3
			else nil
		local badge: Frame = create("Frame", {
			Name = "Badge",
			LayoutOrder = 100 + tagCount,
			Size = UDim2.new(0, 0, 0, 22),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundColor3 = if customColor then customColor else ctx.theme.Warning,
			BorderSizePixel = 0,
			Parent = titleRow,
		})
		if customColor then
			paint(ctx, badge, function()
				badge.BackgroundColor3 = customColor
			end)
		else
			bind(ctx, badge, { BackgroundColor3 = "Warning" })
		end
		addCorner(badge, UDim.new(0, 5))
		addPadding(badge, 0, 10, 0, 10)
		local badgeLabel = addText(ctx, badge, {
			Name = "Label",
			Text = tagTitle,
			FontFace = FONT_BOLD,
			TextSize = 12,
			Size = UDim2.new(0, 0, 1, 0),
			AutomaticSize = Enum.AutomaticSize.X,
		}, if customColor then "AccentText" else "Text")
		if not customColor then
			paint(ctx, badgeLabel, function()
				badgeLabel.TextColor3 = Color3.fromRGB(24, 23, 28)
			end)
		end
	end
	if cfg.Badge and cfg.Badge ~= "" then
		addTag(cfg.Badge)
	end

	local controls: Frame = create("Frame", {
		Name = "Controls",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -(PAD + 4), 0.5, 0),
		Size = UDim2.new(0, 0, 0, 34),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Parent = topbar,
	})
	addList(controls, Enum.FillDirection.Horizontal, 10, nil, Enum.VerticalAlignment.Center)

	-- Search
	local searchHolder: Frame = create("Frame", {
		Name = "SearchHolder",
		LayoutOrder = 1,
		Size = UDim2.fromOffset(0, 32),
		BackgroundColor3 = ctx.theme.Surface,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Visible = false,
		Parent = controls,
	})
	bind(ctx, searchHolder, { BackgroundColor3 = "Surface" })
	addCorner(searchHolder, UDim.new(0, 6))
	addStroke(ctx, searchHolder)
	local searchBox: TextBox = create("TextBox", {
		Name = "Search",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		FontFace = FONT_REGULAR,
		TextSize = 14,
		TextColor3 = ctx.theme.Text,
		PlaceholderText = "Search settings...",
		PlaceholderColor3 = ctx.theme.TextMuted,
		Text = "",
		ClearTextOnFocus = false,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = searchHolder,
	})
	bind(ctx, searchBox, { TextColor3 = "Text", PlaceholderColor3 = "TextMuted" })
	addPadding(searchBox, 0, 10, 0, 30)
	local searchGlyph = addIcon(ctx, searchHolder, "search", 14, "TextMuted")
	searchGlyph.AnchorPoint = Vector2.new(0, 0.5)
	searchGlyph.Position = UDim2.new(0, 10, 0.5, 0)

	local searchBtn: TextButton = create("TextButton", {
		Name = "SearchButton",
		LayoutOrder = 2,
		Size = UDim2.fromOffset(34, 34),
		BackgroundColor3 = ctx.theme.Surface,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Parent = controls,
	})
	bind(ctx, searchBtn, { BackgroundColor3 = "Surface" })
	addCorner(searchBtn, UDim.new(0, 6))
	local searchIcon = addIcon(ctx, searchBtn, "search", 18, "TextMuted")
	searchIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	searchIcon.Position = UDim2.fromScale(0.5, 0.5)
	searchBtn.MouseEnter:Connect(function()
		tween(ctx, searchBtn, EASE.Fast, { BackgroundTransparency = 0 })
		showTooltip(ctx, "Search  (Ctrl+F)")
	end)
	searchBtn.MouseLeave:Connect(function()
		tween(ctx, searchBtn, EASE.Fast, { BackgroundTransparency = 1 })
		hideTooltip(ctx)
	end)

	-- Window buttons (red / yellow / green)
	local dots: Frame = create("Frame", {
		Name = "WindowButtons",
		LayoutOrder = 3,
		Size = UDim2.new(0, 0, 0, 28),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Parent = controls,
	})
	addList(dots, Enum.FillDirection.Horizontal, 2, nil, Enum.VerticalAlignment.Center)

	local buttonsType = string.lower(
		tostring(
			cfg.Buttons
				or (if type(cfg.Topbar) == "table" and cfg.Topbar.ButtonsType then cfg.Topbar.ButtonsType else "Windows")
		)
	)
	local windowsStyle = buttonsType == "windows"
	if windowsStyle then
		-- Caption buttons sit flush in the top-right corner like a Windows 11 app.
		controls.Position = UDim2.new(1, -6, 0.5, 0)
	end
	local function makeDot(name: string, token: string, iconName: string, order: number, onClick: () -> ())
		if windowsStyle then
			local isClose = token == "Danger"
			-- Windows order left to right: minimize, maximize, close.
			local captionOrder = if isClose then 3 elseif token == "Warning" then 1 else 2
			local b: TextButton = create("TextButton", {
				Name = name,
				LayoutOrder = captionOrder,
				Size = UDim2.fromOffset(42, 30),
				BackgroundColor3 = ctx.theme.SurfaceHover,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				AutoButtonColor = false,
				Text = "",
				Parent = dots,
			})
			addCorner(b, UDim.new(0, 4))
			local glyph = addIcon(ctx, b, iconName, 14, "TextMuted")
			glyph.AnchorPoint = Vector2.new(0.5, 0.5)
			glyph.Position = UDim2.fromScale(0.5, 0.5)
			b.MouseEnter:Connect(function()
				if isClose then
					tween(ctx, b, EASE.Fast, {
						BackgroundColor3 = Color3.fromRGB(196, 43, 28),
						BackgroundTransparency = 0,
					})
					tween(ctx, glyph, EASE.Fast, { ImageColor3 = Color3.fromRGB(255, 255, 255) })
				else
					tween(ctx, b, EASE.Fast, {
						BackgroundColor3 = ctx.theme.SurfaceHover,
						BackgroundTransparency = 0.1,
					})
					tween(ctx, glyph, EASE.Fast, { ImageColor3 = ctx.theme.Text })
				end
			end)
			b.MouseLeave:Connect(function()
				tween(ctx, b, EASE.Fast, { BackgroundTransparency = 1 })
				tween(ctx, glyph, EASE.Fast, { ImageColor3 = ctx.theme.TextMuted })
			end)
			b.Activated:Connect(function()
				onClick()
			end)
			b.MouseEnter:Connect(function()
				showTooltip(ctx, name)
			end)
			b.MouseLeave:Connect(function()
				hideTooltip(ctx)
			end)
			return
		end
		local hitSize = if touch then 30 else 22
		local b: TextButton = create("TextButton", {
			Name = name,
			LayoutOrder = order,
			Size = UDim2.fromOffset(hitSize, hitSize),
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			Text = "",
			Parent = dots,
		})
		local dot: Frame = create("Frame", {
			Name = "Dot",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(14, 14),
			BackgroundColor3 = ctx.theme[token],
			BorderSizePixel = 0,
			Parent = b,
		})
		bind(ctx, dot, { BackgroundColor3 = token })
		addCorner(dot, UDim.new(1, 0))
		local glyph = addIcon(ctx, dot, iconName, 10, "Background")
		glyph.AnchorPoint = Vector2.new(0.5, 0.5)
		glyph.Position = UDim2.fromScale(0.5, 0.5)
		glyph.ImageTransparency = 1
		b.MouseEnter:Connect(function()
			tween(ctx, glyph, EASE.Fast, { ImageTransparency = 0 })
		end)
		b.MouseLeave:Connect(function()
			tween(ctx, glyph, EASE.Fast, { ImageTransparency = 1 })
		end)
		b.Activated:Connect(function()
			onClick()
		end)
		b.MouseEnter:Connect(function()
			showTooltip(ctx, name)
		end)
		b.MouseLeave:Connect(function()
			hideTooltip(ctx)
		end)
	end

	----------------------------------------------------------------
	-- Sidebar navigation, pages, footer
	----------------------------------------------------------------
	-- Desktop-app layout: a collapsible rail on the left, pages and footer on the right.
	local tabs: { TabState } = {}
	local sidebarWidth = math.clamp(tonumber(cfg.SidebarWidth) or SIDEBAR_W, 180, 280)
	local sidebarNav = {
		collapsed = function(): boolean
			return not state.sidebarExpanded
		end,
	}
	local body: Frame = create("Frame", {
		Name = "Body",
		Position = UDim2.fromOffset(0, TOPBAR_H),
		Size = UDim2.new(1, 0, 1, -TOPBAR_H),
		BackgroundTransparency = 1,
		Parent = content,
	})

	local sidebar: Frame = create("Frame", {
		Name = "Sidebar",
		Size = UDim2.new(
			0,
			if state.sidebarExpanded then sidebarWidth else SIDEBAR_COLLAPSED_W,
			1,
			0
		),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Parent = body,
	})
	local sidebarGrad: UIGradient = create("UIGradient", { Parent = sidebar, Rotation = 90 })
	-- Soft accent halo in the top-left corner of the rail.
	local sidebarGlow: Frame = create("Frame", {
		Name = "Glow",
		Position = UDim2.fromOffset(-56, -84),
		Size = UDim2.fromOffset(230, 230),
		BackgroundColor3 = ctx.theme.Accent,
		BackgroundTransparency = 0.9,
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = sidebar,
	})
	addCorner(sidebarGlow, UDim.new(1, 0))
	paint(ctx, sidebar, function()
		local t = ctx.theme
		local top = t.Background:Lerp(t.Surface, 0.85)
		local bottom = t.Background:Lerp(t.Surface, 0.3)
		sidebarGrad.Color = ColorSequence.new(top, bottom)
		sidebarGlow.BackgroundColor3 = t.Accent
	end)
	local sidebarLine: Frame = create("Frame", {
		Name = "Divider",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, 1, 1, 0),
		BackgroundColor3 = ctx.theme.Stroke,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = sidebar,
	})
	bind(ctx, sidebarLine, { BackgroundColor3 = "Stroke" })

	local sideHeader: Frame = create("Frame", {
		Name = "Header",
		Size = UDim2.new(1, 0, 0, 48),
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = sidebar,
	})
	local menuLabel = addText(ctx, sideHeader, {
		Name = "MenuLabel",
		Text = tracked("Menu"),
		FontFace = FONT_BOLD,
		TextSize = 10,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 18, 0.5, 0),
		Size = UDim2.fromOffset(140, 16),
		ZIndex = 2,
	}, "TextMuted")
	local collapseBtn: TextButton = create("TextButton", {
		Name = "Collapse",
		Position = if state.sidebarExpanded then UDim2.new(1, -40, 0, 9) else UDim2.new(0.5, -15, 0, 9),
		Size = UDim2.fromOffset(30, 30),
		BackgroundColor3 = ctx.theme.SurfaceHover,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		ZIndex = 3,
		Parent = sideHeader,
	})
	bind(ctx, collapseBtn, { BackgroundColor3 = "SurfaceHover" })
	addCorner(collapseBtn, UDim.new(0, 6))
	local collapseGlyph = addIcon(ctx, collapseBtn, "chevron-down", 16, "TextMuted")
	collapseGlyph.AnchorPoint = Vector2.new(0.5, 0.5)
	collapseGlyph.Position = UDim2.fromScale(0.5, 0.5)
	-- chevron-down rotated: 90 points left (collapse), -90 points right (expand).
	collapseGlyph.Rotation = if state.sidebarExpanded then 90 else -90

	local tabsScroll: ScrollingFrame = create("ScrollingFrame", {
		Name = "Tabs",
		Position = UDim2.fromOffset(0, 46),
		Size = UDim2.new(1, 0, 1, -54),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 2,
		ScrollBarImageColor3 = ctx.theme.TextMuted,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ZIndex = 2,
		Parent = sidebar,
	})
	bind(ctx, tabsScroll, { ScrollBarImageColor3 = "TextMuted" })
	addPadding(tabsScroll, 2, 6, 10, 6)
	addList(tabsScroll, Enum.FillDirection.Vertical, 4, Enum.HorizontalAlignment.Left, Enum.VerticalAlignment.Top)

	local contentArea: Frame = create("Frame", {
		Name = "Viewport",
		Size = UDim2.new(
			1,
			-(if state.sidebarExpanded then sidebarWidth else SIDEBAR_COLLAPSED_W),
			1,
			0
		),
		Position = UDim2.new(
			0,
			if state.sidebarExpanded then sidebarWidth else SIDEBAR_COLLAPSED_W,
			0,
			0
		),
		BackgroundTransparency = 1,
		Parent = body,
	})

	local pages: Frame = create("Frame", {
		Name = "Pages",
		Size = UDim2.new(1, 0, 1, -FOOTER_H),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Parent = contentArea,
	})

	local footer: Frame = create("Frame", {
		Name = "Footer",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, FOOTER_H),
		BackgroundTransparency = 1,
		Parent = contentArea,
	})

	-- Collapse / expand the rail with a single smooth tween on width and viewport offset.
	local function setSidebar(expanded: boolean, animate: boolean?)
		if state.destroyed or expanded == state.sidebarExpanded then
			return
		end
		state.sidebarExpanded = expanded
		local targetW = if expanded then sidebarWidth else SIDEBAR_COLLAPSED_W
		local motion = animate ~= false and not ctx.reducedMotion
		local sideSize = UDim2.new(0, targetW, 1, 0)
		local areaPos = UDim2.new(0, targetW, 0, 0)
		local areaSize = UDim2.new(1, -targetW, 1, 0)
		local btnPos = if expanded then UDim2.new(1, -40, 0, 9) else UDim2.new(0.5, -15, 0, 9)
		local glyphRot = if expanded then 90 else -90
		if motion then
			tween(ctx, sidebar, EASE.Slow, { Size = sideSize })
			tween(ctx, contentArea, EASE.Slow, { Position = areaPos, Size = areaSize })
			tween(ctx, collapseBtn, EASE.Slow, { Position = btnPos })
			tween(ctx, collapseGlyph, EASE.Slow, { Rotation = glyphRot })
			tween(ctx, menuLabel, EASE.Fast, { TextTransparency = if expanded then 0 else 1 })
		else
			sidebar.Size = sideSize
			contentArea.Position = areaPos
			contentArea.Size = areaSize
			collapseBtn.Position = btnPos
			collapseGlyph.Rotation = glyphRot
			menuLabel.TextTransparency = if expanded then 0 else 1
		end
		for _, t in tabs do
			t.setCollapsed(not expanded, motion)
		end
	end
	local function toggleSidebar()
		state.sidebarAuto = false
		closePopup(ctx)
		hideTooltip(ctx)
		setSidebar(not state.sidebarExpanded)
	end
	collapseBtn.MouseEnter:Connect(function()
		tween(ctx, collapseBtn, EASE.Fast, { BackgroundTransparency = 0 })
		tween(ctx, collapseGlyph, EASE.Fast, { ImageColor3 = ctx.theme.Text })
		showTooltip(ctx, if state.sidebarExpanded then "Collapse sidebar" else "Expand sidebar")
	end)
	collapseBtn.MouseLeave:Connect(function()
		tween(ctx, collapseBtn, EASE.Fast, { BackgroundTransparency = 1 })
		tween(ctx, collapseGlyph, EASE.Fast, { ImageColor3 = ctx.theme.TextMuted })
		hideTooltip(ctx)
	end)
	collapseBtn.Activated:Connect(toggleSidebar)
	local footerLine: Frame = create("Frame", {
		Name = "Line",
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = ctx.theme.Stroke,
		BorderSizePixel = 0,
		Parent = footer,
	})
	bind(ctx, footerLine, { BackgroundColor3 = "Stroke" })

	local userCfg = cfg.User
	if userCfg ~= false then
		local player = Players.LocalPlayer
		local userName = "Player"
		local userId = 0
		if player then
			userName, userId = player.Name, player.UserId
		end
		if type(userCfg) == "table" then
			userName = userCfg.Name or userName
			userId = userCfg.UserId or userId
		end
		local userHolder: Frame = create("Frame", {
			Name = "User",
			Position = UDim2.fromOffset(PAD + 8, 0),
			Size = UDim2.new(0, 0, 1, 0),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundTransparency = 1,
			Parent = footer,
		})
		addList(userHolder, Enum.FillDirection.Horizontal, 8, nil, Enum.VerticalAlignment.Center)
		local avatar: ImageLabel = create("ImageLabel", {
			Name = "Avatar",
			LayoutOrder = 1,
			Size = UDim2.fromOffset(24, 24),
			BackgroundColor3 = ctx.theme.Track,
			BorderSizePixel = 0,
			Parent = userHolder,
		})
		bind(ctx, avatar, { BackgroundColor3 = "Track" })
		addCorner(avatar, UDim.new(1, 0))
		addText(ctx, userHolder, {
			Name = "UserName",
			Text = userName,
			FontFace = FONT_BOLD,
			TextSize = 13,
			LayoutOrder = 2,
			Size = UDim2.new(0, 0, 1, 0),
			AutomaticSize = Enum.AutomaticSize.X,
		}, "Text")
		if userId > 0 then
			task.spawn(function()
				local ok, url = pcall(function(): string
					local content =
						Players:GetUserThumbnailAsync(userId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size150x150)
					return content
				end)
				if ok and avatar.Parent then
					avatar.Image = url
				end
			end)
		end
	end

	local footerRight: Frame = create("Frame", {
		Name = "Right",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -(PAD + 8), 0, 0),
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Parent = footer,
	})
	addList(footerRight, Enum.FillDirection.Horizontal, 10, nil, Enum.VerticalAlignment.Center)
	local footerText = addText(ctx, footerRight, {
		Name = "FooterText",
		Text = tostring(cfg.FooterText or cfg.Author or cfg.Title or "NovaUI"),
		TextSize = 12,
		LayoutOrder = 1,
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
	}, "TextMuted")
	local keyChip: TextButton = create("TextButton", {
		Name = "ToggleKey",
		LayoutOrder = 2,
		Size = UDim2.new(0, 0, 0, 24),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = ctx.theme.Surface,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Parent = footerRight,
	})
	bind(ctx, keyChip, { BackgroundColor3 = "Surface" })
	addCorner(keyChip, UDim.new(0, 5))
	local chipStroke = addStroke(ctx, keyChip)
	addPadding(keyChip, 0, 9, 0, 9)
	local keyLabel = addText(ctx, keyChip, {
		Name = "Key",
		Text = prettyKey(ctx.toggleKey),
		TextSize = 12,
		FontFace = FONT_SEMI,
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
	}, "TextMuted")
	local function setToggleKey(key: Enum.KeyCode?)
		ctx.toggleKey = key
		keyLabel.Text = prettyKey(key)
		bind(ctx, keyLabel, { TextColor3 = "TextMuted" })
		bind(ctx, chipStroke, { Color = "Stroke" })
	end
	keyChip.Activated:Connect(function()
		keyLabel.Text = "..."
		bind(ctx, keyLabel, { TextColor3 = "Accent" })
		bind(ctx, chipStroke, { Color = "Accent" })
		captureKey(ctx, function(key: Enum.KeyCode?, cancelled: boolean)
			if cancelled then
				setToggleKey(ctx.toggleKey)
			else
				setToggleKey(key)
			end
		end)
	end)
	keyChip.MouseEnter:Connect(function()
		showTooltip(ctx, "Change the toggle key")
	end)
	keyChip.MouseLeave:Connect(function()
		hideTooltip(ctx)
	end)

	ctx.maid:Give(main:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		local width = main.AbsoluteSize.X
		footerText.Visible = width > 620
		if width <= 0 or cfg.Sidebar == false then
			return
		end
		-- On narrow windows the rail folds itself; it reopens when there is room again
		-- unless the user collapsed it by hand.
		local compact = width < SIDEBAR_BREAKPOINT
		if compact and state.sidebarExpanded then
			state.sidebarAuto = true
			setSidebar(false)
		elseif not compact and not state.sidebarExpanded and state.sidebarAuto then
			state.sidebarAuto = false
			setSidebar(true)
		end
	end))

	----------------------------------------------------------------
	-- Window behaviour
	----------------------------------------------------------------
	local mobileBtn: Frame? = nil

	local function clampPosition()
		if state.maximized then
			return
		end
		local vp = viewport()
		local w, h = main.AbsoluteSize.X, main.AbsoluteSize.Y
		local pos = main.Position
		local cx = vp.X / 2 + pos.X.Offset
		local cy = vp.Y / 2 + pos.Y.Offset
		cx = math.clamp(cx, 80 - w / 2, vp.X - 80 + w / 2)
		cy = math.clamp(cy, h / 2, math.max(h / 2, vp.Y - 50 + h / 2))
		main.Position = UDim2.new(0.5, cx - vp.X / 2, 0.5, cy - vp.Y / 2)
	end

	local function clampSize(v: Vector2): Vector2
		local vp = viewport()
		return Vector2.new(
			math.clamp(v.X, minSize.X, math.max(minSize.X, vp.X - 8)),
			math.clamp(v.Y, minSize.Y, math.max(minSize.Y, vp.Y - 8))
		)
	end

	-- Full-viewport loading screen controller. Filled in after the window chrome exists.
	local loader: any = { busy = false, ready = false, enabled = false, toggles = false, play = nil }

	local slideBase: UDim2? = nil
	local function slideIn()
		if not state.visible then
			return
		end
		local base = slideBase or main.Position
		slideBase = base
		main.Visible = true
		main.Position = base + UDim2.fromOffset(0, 28)
		mainScale.Scale = 0.92
		local t =
			tween(ctx, main, TweenInfo.new(0.6, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Position = base })
		tween(ctx, mainScale, TweenInfo.new(0.7, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 })
		if t then
			t.Completed:Once(function()
				if slideBase == base then
					slideBase = nil
					main.Position = base
				end
			end)
		else
			slideBase = nil
			main.Position = base
		end
	end

	----------------------------------------------------------------
	-- Modal confirmation dialog (Window:Confirm)
	----------------------------------------------------------------
	local dialogClose: ((boolean) -> ())? = nil
	local function closeConfirm(confirmed: boolean)
		local finish = dialogClose
		if finish then
			finish(confirmed)
		end
	end

	local function confirmDialog(c: any)
		if state.destroyed then
			return
		end
		c = if type(c) == "table" then c else {}
		closeConfirm(false)
		closePopup(ctx)
		hideTooltip(ctx)
		local variant = string.lower(tostring(c.Variant or c.Style or (if c.Danger == true then "danger" else "primary")))
		local isDanger = variant == "danger"
		local token = if isDanger then "Danger" else "Accent"
		local titleText = tostring(c.Title or "Are you sure?")
		local contentText = tostring(c.Content or c.Desc or c.Body or c.Text or "")
		local confirmText = tostring(c.ConfirmText or c.Confirm or "Confirm")
		local cancelText = tostring(c.CancelText or c.Cancel or "Cancel")
		local iconName = tostring(c.Icon or (if isDanger then "triangle-alert" else "info"))

		local layer: Frame = create("Frame", {
			Name = "Confirm",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 150,
			Parent = gui,
		})
		local backdrop: TextButton = create("TextButton", {
			Name = "Backdrop",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			ZIndex = 1,
			Parent = layer,
		})
		local cardW = math.clamp(viewport().X - 48, 280, 430)
		local card: Frame = create("Frame", {
			Name = "Card",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0.5, 18),
			Size = UDim2.new(0, cardW, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundColor3 = ctx.theme.Surface,
			BorderSizePixel = 0,
			Active = true,
			ZIndex = 2,
			Parent = layer,
		})
		bind(ctx, card, { BackgroundColor3 = "Surface" })
		addCorner(card, UDim.new(0, 12))
		local cardStroke = addStroke(ctx, card)
		cardStroke.Transparency = 0.12
		paint(ctx, cardStroke, function()
			cardStroke.Color = ctx.theme.Stroke:Lerp(ctx.theme.Accent, 0.35)
		end)
		local cardScale: UIScale = create("UIScale", { Parent = card, Scale = 0.92 })
		addPadding(card, 22, 24, 20, 24)
		addList(card, Enum.FillDirection.Vertical, 13)

		local headerRow: Frame = create("Frame", {
			Name = "Header",
			LayoutOrder = 1,
			Size = UDim2.new(1, 0, 0, 42),
			BackgroundTransparency = 1,
			Parent = card,
		})
		-- Soft halo behind the icon tile.
		local iconGlow: Frame = create("Frame", {
			Name = "IconGlow",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(20, 21),
			Size = UDim2.fromOffset(72, 72),
			BackgroundColor3 = ctx.theme[token],
			BackgroundTransparency = 0.86,
			BorderSizePixel = 0,
			ZIndex = 0,
			Parent = headerRow,
		})
		addCorner(iconGlow, UDim.new(1, 0))
		paint(ctx, iconGlow, function()
			iconGlow.BackgroundColor3 = ctx.theme[token]
		end)
		local iconTile: Frame = create("Frame", {
			Name = "IconTile",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 0, 0.5, 0),
			Size = UDim2.fromOffset(40, 40),
			BackgroundColor3 = ctx.theme[token],
			BackgroundTransparency = 0.8,
			BorderSizePixel = 0,
			ZIndex = 1,
			Parent = headerRow,
		})
		addCorner(iconTile, UDim.new(0, 9))
		paint(ctx, iconTile, function()
			iconTile.BackgroundColor3 = ctx.theme[token]
		end)
		local icon = addIcon(ctx, iconTile, iconName, 20, token)
		icon.AnchorPoint = Vector2.new(0.5, 0.5)
		icon.Position = UDim2.fromScale(0.5, 0.5)
		icon.ZIndex = 2
		addText(ctx, headerRow, {
			Name = "Title",
			Text = titleText,
			FontFace = FONT_BOLD,
			TextSize = 20,
			Position = UDim2.fromOffset(54, 0),
			Size = UDim2.new(1, -54, 1, 0),
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 1,
		}, "Text")

		if contentText ~= "" then
			addText(ctx, card, {
				Name = "Content",
				Text = contentText,
				TextSize = 14,
				LayoutOrder = 2,
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				TextWrapped = true,
				TextYAlignment = Enum.TextYAlignment.Top,
				LineHeight = 1.2,
			}, "TextMuted")
		end

		local line: Frame = create("Frame", {
			Name = "Line",
			LayoutOrder = 3,
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = ctx.theme.Stroke,
			BackgroundTransparency = 0.4,
			BorderSizePixel = 0,
			Parent = card,
		})
		bind(ctx, line, { BackgroundColor3 = "Stroke" })

		local actions: Frame = create("Frame", {
			Name = "Actions",
			LayoutOrder = 4,
			Size = UDim2.new(1, 0, 0, 34),
			BackgroundTransparency = 1,
			Parent = card,
		})
		addList(actions, Enum.FillDirection.Horizontal, 8, Enum.HorizontalAlignment.Right, Enum.VerticalAlignment.Center)

		local function actionButton(labelText: string, primary: boolean, order: number, onClick: () -> ()): TextButton
			local b: TextButton = create("TextButton", {
				Name = if primary then "Confirm" else "Cancel",
				LayoutOrder = order,
				Size = UDim2.new(0, 0, 0, 34),
				AutomaticSize = Enum.AutomaticSize.X,
				BackgroundColor3 = ctx.theme.SurfaceHover,
				BorderSizePixel = 0,
				AutoButtonColor = false,
				Text = "",
				Parent = actions,
			})
			addCorner(b, UDim.new(0, 6))
			local stroke = addStroke(ctx, b)
			addPadding(b, 0, 16, 0, 16)
			create("UISizeConstraint", { MinSize = Vector2.new(88, 34), MaxSize = Vector2.new(200, 34), Parent = b })
			local label = addText(ctx, b, {
				Name = "Label",
				Text = labelText,
				FontFace = FONT_SEMI,
				TextSize = 14,
				Size = UDim2.new(0, 0, 1, 0),
				AutomaticSize = Enum.AutomaticSize.X,
				TextXAlignment = Enum.TextXAlignment.Center,
			}, "Text")
			local gradient: UIGradient? = nil
			if primary then
				gradient = create("UIGradient", { Parent = b, Rotation = 0 })
			end
			local hovered = false
			local function refresh(animate: boolean)
				local t = ctx.theme
				local bg: Color3
				local fg: Color3
				local sColor: Color3
				local sTransp: number
				local gradA: Color3
				local gradB: Color3
				if primary then
					if isDanger then
						local base = t.Danger
						if hovered then
							base = base:Lerp(Color3.new(1, 1, 1), 0.12)
						end
						bg, fg = base, t.AccentText
						sColor, sTransp = base:Lerp(Color3.new(1, 1, 1), 0.3), 0.5
						gradA, gradB = base, base
					else
						local a = t.Accent
						local b2 = t.Accent2 or t.Accent
						if hovered then
							a = a:Lerp(Color3.new(1, 1, 1), 0.12)
							b2 = b2:Lerp(Color3.new(1, 1, 1), 0.12)
						end
						bg, fg = a, t.AccentText
						sColor, sTransp = a:Lerp(Color3.new(1, 1, 1), 0.3), 0.55
						gradA, gradB = a, b2
					end
				else
					bg = if hovered then t.SurfaceHover else t.Background:Lerp(t.Surface, 0.35)
					fg = t.Text
					sColor = if hovered then t.Accent else t.Stroke
					sTransp = if hovered then 0.35 else 0.2
					gradA, gradB = bg, bg
				end
				local function set(inst: any, prop: string, value: any)
					if animate then
						tween(ctx, inst, EASE.Fast, { [prop] = value })
					else
						inst[prop] = value
					end
				end
				set(b, "BackgroundColor3", bg)
				set(label, "TextColor3", fg)
				set(stroke, "Color", sColor)
				set(stroke, "Transparency", sTransp)
				if gradient then
					gradient.Color = ColorSequence.new(gradA, gradB)
				end
			end
			paint(ctx, b, function()
				refresh(false)
			end)
			b.MouseEnter:Connect(function()
				hovered = true
				refresh(true)
			end)
			b.MouseLeave:Connect(function()
				hovered = false
				refresh(true)
			end)
			addPressScale(ctx, b)
			b.Activated:Connect(onClick)
			return b
		end

		actionButton(cancelText, false, 1, function()
			closeConfirm(false)
		end)
		actionButton(confirmText, true, 2, function()
			closeConfirm(true)
		end)

		local finished = false
		local function finish(result: boolean)
			if finished then
				return
			end
			finished = true
			dialogClose = nil
			if layer.Parent ~= nil then
				if ctx.reducedMotion then
					layer:Destroy()
				else
					-- Smooth exit: dimmer lifts while the card settles down and shrinks a touch.
					tween(
						ctx,
						backdrop,
						TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
						{ BackgroundTransparency = 1 }
					)
					tween(
						ctx,
						cardScale,
						TweenInfo.new(0.2, Enum.EasingStyle.Quart, Enum.EasingDirection.In),
						{ Scale = 0.95 }
					)
					tween(
						ctx,
						card,
						TweenInfo.new(0.2, Enum.EasingStyle.Quart, Enum.EasingDirection.In),
						{ Position = UDim2.new(0.5, 0, 0.5, 10) }
					)
					task.delay(0.22, function()
						if layer.Parent ~= nil then
							layer:Destroy()
						end
					end)
				end
			end
			fire(c.Callback, result)
			if result then
				fire(c.OnConfirm)
			else
				fire(c.OnCancel)
			end
		end
		dialogClose = finish
		backdrop.Activated:Connect(function()
			closeConfirm(false)
		end)
		if ctx.reducedMotion then
			backdrop.BackgroundTransparency = 0.55
			cardScale.Scale = 1
			card.Position = UDim2.new(0.5, 0, 0.5, 0)
		else
			-- Smooth entrance: backdrop dims quickly, card glides up and eases in without bounce.
			tween(
				ctx,
				backdrop,
				TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ BackgroundTransparency = 0.55 }
			)
			local cardEase = TweenInfo.new(0.42, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			tween(ctx, cardScale, cardEase, { Scale = 1 })
			tween(ctx, card, cardEase, { Position = UDim2.new(0.5, 0, 0.5, 0) })
		end
	end

	local function setVisible(visible: boolean)
		if state.destroyed or visible == state.visible then
			return
		end
		state.visible = visible
		closeConfirm(false)
		closePopup(ctx)
		hideTooltip(ctx)
		local useLoader = loader.ready and loader.toggles and loader.enabled and not ctx.reducedMotion
		if visible then
			if useLoader then
				-- The loader lives inside the window, so the window itself is shown right away.
				if slideBase then
					main.Position = slideBase
					slideBase = nil
				end
				mainScale.Scale = 1
				main.Visible = true
				loader.play("Open", function()
					if state.visible and not state.destroyed then
						mainScale.Scale = 0.985
						tween(ctx, mainScale, TweenInfo.new(0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
							Scale = 1,
						})
					end
				end)
			else
				slideIn()
			end
		else
			if useLoader then
				-- loader.play slides the window out and hides it after the loader fades.
				loader.play("Close", nil)
			else
				local base = slideBase or main.Position
				slideBase = base
				tween(
					ctx,
					main,
					TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
					{ Position = base + UDim2.fromOffset(-56, 0) }
				)
				local t = tween(
					ctx,
					mainScale,
					TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
					{ Scale = 0.94 }
				)
				if t then
					t.Completed:Once(function()
						if not state.visible and not state.destroyed then
							main.Visible = false
							main.Position = base
							slideBase = nil
						end
					end)
				else
					main.Visible = false
					main.Position = base
					slideBase = nil
				end
			end
		end
		if mobileBtn then
			mobileBtn.Visible = not visible
		end
	end

	local function notifyHint()
		if state.hintShown then
			return
		end
		state.hintShown = true
		if ctx.toggleKey then
			notify(ctx, {
				Title = "Window hidden",
				Content = "Press " .. prettyKey(ctx.toggleKey) .. " to open it again.",
				Duration = 4,
			})
		end
	end

	local function setMinimized(minimized: boolean)
		if minimized == state.minimized then
			return
		end
		state.minimized = minimized
		closeConfirm(false)
		closePopup(ctx)
		sidebar.Visible = not minimized
		pages.Visible = not minimized
		footer.Visible = not minimized
		local height = if minimized then TOPBAR_H else state.size.Y
		tween(ctx, main, EASE.Slow, { Size = UDim2.fromOffset(state.size.X, height) })
	end

	local function setMaximized(maximized: boolean)
		if maximized == state.maximized then
			return
		end
		closeConfirm(false)
		closePopup(ctx)
		if state.minimized then
			setMinimized(false)
		end
		state.maximized = maximized
		if maximized then
			state.restoreSize = state.size
			state.restorePos = main.Position
			local vp = viewport()
			state.size = Vector2.new(vp.X - 24, vp.Y - 24)
			tween(ctx, main, EASE.Slow, {
				Size = UDim2.fromOffset(state.size.X, state.size.Y),
				Position = UDim2.fromScale(0.5, 0.5),
			})
		else
			state.size = state.restoreSize
			tween(ctx, main, EASE.Slow, {
				Size = UDim2.fromOffset(state.size.X, state.size.Y),
				Position = state.restorePos,
			})
		end
	end

	makeDot("Close", "Danger", "x", 1, function()
		setVisible(false)
		fire(cfg.OnClose)
		notifyHint()
	end)
	makeDot("Minimize", "Warning", "minus", 2, function()
		setMinimized(not state.minimized)
	end)
	makeDot("Maximize", "Success", "maximize", 3, function()
		setMaximized(not state.maximized)
	end)

	makeDraggable(ctx, topbar, main, clampPosition, nil, function()
		return not state.maximized
	end)

	-- Resize grip (bottom-right)
	local gripSize = if touch then 30 else 22
	local grip: TextButton = create("TextButton", {
		Name = "ResizeGrip",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -4, 1, -4),
		Size = UDim2.fromOffset(gripSize, gripSize),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
		ZIndex = 10,
		Parent = main,
	})
	for _, c in { 3.5, 7, 10.5 } do
		local line: Frame = create("Frame", {
			Name = "GripLine",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(1, -c, 1, -c),
			Size = UDim2.fromOffset(c * 1.7, 1),
			Rotation = -45,
			BackgroundColor3 = ctx.theme.TextMuted,
			BackgroundTransparency = 0.35,
			BorderSizePixel = 0,
			ZIndex = 11,
			Parent = grip,
		})
		bind(ctx, line, { BackgroundColor3 = "TextMuted" })
	end
	ctx.maid:Give(grip.InputBegan:Connect(function(input: InputObject)
		if
			input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch
		then
			return
		end
		if state.maximized or state.minimized then
			return
		end
		local startInput = Vector2.new(input.Position.X, input.Position.Y)
		local startSize = state.size
		local startPos = main.Position
		local moveConn = UserInputService.InputChanged:Connect(function(change: InputObject)
			if
				change.UserInputType ~= Enum.UserInputType.MouseMovement
				and change.UserInputType ~= Enum.UserInputType.Touch
			then
				return
			end
			local delta = Vector2.new(change.Position.X, change.Position.Y) - startInput
			local newSize = clampSize(startSize + delta)
			local applied = newSize - startSize
			state.size = newSize
			main.Size = UDim2.fromOffset(newSize.X, newSize.Y)
			main.Position = UDim2.new(
				startPos.X.Scale,
				startPos.X.Offset + applied.X / 2,
				startPos.Y.Scale,
				startPos.Y.Offset + applied.Y / 2
			)
		end)
		local endConn: RBXScriptConnection
		endConn = input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End then
				moveConn:Disconnect()
				endConn:Disconnect()
			end
		end)
	end))

	ctx.maid:Give(gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if state.maximized then
			local vp = viewport()
			state.size = Vector2.new(vp.X - 24, vp.Y - 24)
			main.Size = UDim2.fromOffset(state.size.X, state.size.Y)
		else
			state.size = clampSize(state.size)
			main.Size = UDim2.fromOffset(state.size.X, if state.minimized then TOPBAR_H else state.size.Y)
			clampPosition()
		end
	end))

	-- Mobile open button (draggable)
	local wantMobile = cfg.ShowMobileButton
	if wantMobile == nil then
		wantMobile = touch and not UserInputService.KeyboardEnabled
	end
	if wantMobile then
		local btn: Frame = create("Frame", {
			Name = "MobileButton",
			Position = UDim2.new(0, 16, 0.3, 0),
			Size = UDim2.fromOffset(48, 48),
			BackgroundColor3 = ctx.theme.Accent,
			BorderSizePixel = 0,
			Active = true,
			Visible = false,
			ZIndex = 5,
			Parent = gui,
		})
		bind(ctx, btn, { BackgroundColor3 = "Accent" })
		addCorner(btn, UDim.new(0, 8))
		local icon = addIcon(ctx, btn, cfg.MobileButtonIcon or "layout-grid", 22, "AccentText")
		icon.AnchorPoint = Vector2.new(0.5, 0.5)
		icon.Position = UDim2.fromScale(0.5, 0.5)
		mobileBtn = btn
		makeDraggable(ctx, btn, btn, nil, function()
			setVisible(true)
		end)
	end

	-- Search behaviour
	local searchOpen = false
	local function activeTab(): TabState?
		for _, t in tabs do
			if ctx.activePage == t.page then
				return t
			end
		end
		return nil
	end
	local function applySearch()
		local t = activeTab()
		if t then
			filterTab(t, searchBox.Text)
		end
	end
	local function setSearchOpen(open: boolean)
		if open == searchOpen then
			return
		end
		searchOpen = open
		if open then
			local width = math.clamp(main.AbsoluteSize.X * 0.3, 120, 220)
			searchHolder.Visible = true
			tween(ctx, searchHolder, EASE.Base, { Size = UDim2.fromOffset(width, 32) })
			searchBox:CaptureFocus()
		else
			searchBox.Text = ""
			local t = tween(ctx, searchHolder, EASE.Base, { Size = UDim2.fromOffset(0, 32) })
			if t then
				t.Completed:Once(function()
					if not searchOpen then
						searchHolder.Visible = false
					end
				end)
			else
				searchHolder.Visible = false
			end
		end
	end
	searchBtn.Activated:Connect(function()
		setSearchOpen(not searchOpen)
	end)
	searchBox:GetPropertyChangedSignal("Text"):Connect(applySearch)
	searchBox.FocusLost:Connect(function()
		if searchBox.Text == "" then
			setSearchOpen(false)
		end
	end)

	local function selectTab(target: TabState)
		closePopup(ctx)
		hideTooltip(ctx)
		for _, t in tabs do
			if t ~= target then
				t.setActive(false)
			end
		end
		ctx.activePage = target.page
		target.setActive(true)
		applySearch()
	end

	-- Global keyboard: toggle key + keybind elements
	ctx.maid:Give(UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if input.UserInputType ~= Enum.UserInputType.Keyboard or ctx.capturing then
			return
		end
		if loader.busy then
			return
		end
		if dialogClose ~= nil then
			-- Modal dialog: Esc cancels, Enter confirms; nothing else reaches the window.
			if input.KeyCode == Enum.KeyCode.Escape then
				closeConfirm(false)
			elseif input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.KeypadEnter then
				closeConfirm(true)
			end
			return
		end
		if processed then
			return
		end
		if UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape then
			closePopup(ctx)
			return
		end
		if
			state.visible
			and input.KeyCode == Enum.KeyCode.F
			and (UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl))
		then
			setSearchOpen(true)
			return
		end
		if ctx.toggleKey ~= nil and input.KeyCode == ctx.toggleKey then
			setVisible(not state.visible)
			return
		end
		for _, handler in ctx.keyHandlers do
			handler(input)
		end
	end))

	----------------------------------------------------------------
	-- Loading screen: compact overlay that lives inside the window
	----------------------------------------------------------------
	-- A plain Frame (never a CanvasGroup) filling the window above the content.
	-- Every element fades through its own transparency so nothing can get stuck.
	local loaderLayer: Frame = create("Frame", {
		Name = "Loader",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = theme.Background,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Visible = false,
		ZIndex = 50,
		Parent = main,
	})
	local bgWash: UIGradient = create("UIGradient", { Parent = loaderLayer, Rotation = 115 })

	-- Deep theme-tinted washes: strong accent leak on the left, subtle glow on the right.
	local washLeft: Frame = create("Frame", {
		Name = "WashLeft",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(0.66, 0, 1, 0),
		BackgroundColor3 = theme.Accent,
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = loaderLayer,
	})
	create("UIGradient", {
		Parent = washLeft,
		Rotation = 6,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.52),
			NumberSequenceKeypoint.new(0.18, 0.7),
			NumberSequenceKeypoint.new(0.48, 0.9),
			NumberSequenceKeypoint.new(1, 1),
		}),
	})
	local washRight: Frame = create("Frame", {
		Name = "WashRight",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.new(0.28, 0, 1, 0),
		BackgroundColor3 = theme.Accent,
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = loaderLayer,
	})
	create("UIGradient", {
		Parent = washRight,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.6, 0.9),
			NumberSequenceKeypoint.new(1, 0.6),
		}),
	})

	-- Faint engineering grid for depth.
	local gridLines: { Frame } = {}
	for i = 1, 7 do
		local line: Frame = create("Frame", {
			Name = "GridV",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(i / 8, 0.5),
			Size = UDim2.new(0, 1, 1, 0),
			BackgroundColor3 = theme.Stroke,
			BackgroundTransparency = 0.93,
			BorderSizePixel = 0,
			ZIndex = 1,
			Parent = loaderLayer,
		})
		table.insert(gridLines, line)
	end
	for i = 1, 3 do
		local line: Frame = create("Frame", {
			Name = "GridH",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, i / 4),
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = theme.Stroke,
			BackgroundTransparency = 0.94,
			BorderSizePixel = 0,
			ZIndex = 1,
			Parent = loaderLayer,
		})
		table.insert(gridLines, line)
	end

	local heroGlow: Frame = create("Frame", {
		Name = "HeroGlow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.38),
		Size = UDim2.new(0.52, 0, 0.36, 0),
		BackgroundColor3 = theme.Accent,
		BackgroundTransparency = 0.92,
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = loaderLayer,
	})
	addCorner(heroGlow, UDim.new(1, 0))

	-- Vertical light bars along both edges.
	local leftGlow: Frame = create("Frame", {
		Name = "LeftGlow",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(0.32, 0, 1, 0),
		BackgroundColor3 = theme.Accent,
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = loaderLayer,
	})
	create("UIGradient", {
		Parent = leftGlow,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.4),
			NumberSequenceKeypoint.new(0.14, 0.62),
			NumberSequenceKeypoint.new(0.5, 0.9),
			NumberSequenceKeypoint.new(1, 1),
		}),
	})
	local leftBarGlow: Frame = create("Frame", {
		Name = "LeftBarGlow",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(0, 24, 1, 0),
		BackgroundColor3 = theme.Accent,
		BorderSizePixel = 0,
		ZIndex = 2,
		Parent = loaderLayer,
	})
	create("UIGradient", {
		Parent = leftBarGlow,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.18),
			NumberSequenceKeypoint.new(0.25, 0.4),
			NumberSequenceKeypoint.new(0.6, 0.82),
			NumberSequenceKeypoint.new(1, 1),
		}),
	})
	local leftBar: Frame = create("Frame", {
		Name = "LeftBar",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 8, 0.5, 0),
		Size = UDim2.new(0, 4, 1, 0),
		BackgroundColor3 = theme.Accent,
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = loaderLayer,
	})
	local leftBarGrad: UIGradient = create("UIGradient", {
		Parent = leftBar,
		Rotation = 90,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.35),
			NumberSequenceKeypoint.new(0.07, 0),
			NumberSequenceKeypoint.new(0.93, 0),
			NumberSequenceKeypoint.new(1, 0.35),
		}),
	})
	local rightBeamGlow: Frame = create("Frame", {
		Name = "RightBeamGlow",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.new(0, 22, 1, 0),
		BackgroundColor3 = theme.Accent,
		BorderSizePixel = 0,
		ZIndex = 2,
		Parent = loaderLayer,
	})
	create("UIGradient", {
		Parent = rightBeamGlow,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.4, 0.82),
			NumberSequenceKeypoint.new(0.72, 0.3),
			NumberSequenceKeypoint.new(1, 0.58),
		}),
	})
	local rightBeam: Frame = create("Frame", {
		Name = "RightBeam",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.new(0, 3, 1, 0),
		BackgroundColor3 = theme.Accent,
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = loaderLayer,
	})
	local rightBeamGrad: UIGradient = create("UIGradient", {
		Parent = rightBeam,
		Rotation = 90,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.4),
			NumberSequenceKeypoint.new(0.12, 0.05),
			NumberSequenceKeypoint.new(0.88, 0.05),
			NumberSequenceKeypoint.new(1, 0.4),
		}),
	})
	-- Gently drift the bright band of each edge bar (Offset only, so element fades stay free).
	loopTween(
		ctx,
		leftBarGrad,
		TweenInfo.new(2.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ Offset = Vector2.new(0, 0.05) }
	)
	loopTween(
		ctx,
		rightBeamGrad,
		TweenInfo.new(2.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ Offset = Vector2.new(0, -0.06) }
	)

	-- Slow scanline sweeping down the panel.
	local scanline: Frame = create("Frame", {
		Name = "Scanline",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.08),
		Size = UDim2.new(0.86, 0, 0, 2),
		BackgroundColor3 = theme.Accent,
		BackgroundTransparency = 0.55,
		BorderSizePixel = 0,
		ZIndex = 2,
		Parent = loaderLayer,
	})
	create("UIGradient", {
		Parent = scanline,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0),
			NumberSequenceKeypoint.new(1, 1),
		}),
	})
	loopTween(
		ctx,
		scanline,
		TweenInfo.new(3.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ Position = UDim2.fromScale(0.5, 0.92) }
	)

	local vignette: Frame = create("Frame", {
		Name = "Vignette",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		ZIndex = 2,
		Parent = loaderLayer,
	})
	create("UIGradient", {
		Parent = vignette,
		Rotation = 90,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.78),
			NumberSequenceKeypoint.new(0.22, 1),
			NumberSequenceKeypoint.new(0.78, 1),
			NumberSequenceKeypoint.new(1, 0.7),
		}),
	})

	-- Corner brackets.
	local function buildBracket(ax: number, ay: number)
		local inset = 14
		local arm = 20
		local holder: Frame = create("Frame", {
			Name = "Bracket",
			AnchorPoint = Vector2.new(ax, ay),
			Position = UDim2.new(ax, if ax == 1 then -inset else inset, ay, if ay == 1 then -inset else inset),
			Size = UDim2.fromOffset(arm, arm),
			BackgroundTransparency = 1,
			ZIndex = 4,
			Parent = loaderLayer,
		})
		for _, horizontal in { true, false } do
			local line: Frame = create("Frame", {
				Name = if horizontal then "H" else "V",
				AnchorPoint = Vector2.new(ax, ay),
				Position = UDim2.new(ax, 0, ay, 0),
				Size = if horizontal then UDim2.new(1, 0, 0, 2) else UDim2.new(0, 2, 1, 0),
				BackgroundColor3 = theme.Accent,
				BackgroundTransparency = 0.3,
				BorderSizePixel = 0,
				ZIndex = 4,
				Parent = holder,
			})
			addCorner(line, UDim.new(1, 0))
			bind(ctx, line, { BackgroundColor3 = "Accent" })
		end
	end
	buildBracket(0, 0)
	buildBracket(1, 0)
	buildBracket(0, 1)
	buildBracket(1, 1)

	local brand = string.upper(tostring(cfg.Title or "NovaUI"))
	local heroFont = if brand:find("[\128-\255]") == nil then FONT_DISPLAY else FONT_BOLD
	local badgeText = if type(cfg.Badge) == "string" and cfg.Badge ~= "" then cfg.Badge else "v" .. NovaUI.Version

	-- Top-left / top-right micro labels.
	local topLeft: TextLabel = create("TextLabel", {
		Name = "TopLeft",
		Position = UDim2.fromOffset(36, 20),
		Size = UDim2.new(0, 0, 0, 14),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		FontFace = FONT_MONO,
		TextSize = 10,
		TextColor3 = theme.TextMuted,
		TextTransparency = 1,
		Text = tracked(brand .. " // INTERFACE"),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 5,
		Parent = loaderLayer,
	})
	bind(ctx, topLeft, { TextColor3 = "TextMuted" })
	local topRight: TextLabel = create("TextLabel", {
		Name = "TopRight",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -36, 0, 20),
		Size = UDim2.new(0, 0, 0, 14),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		FontFace = FONT_MONO,
		TextSize = 10,
		TextColor3 = theme.TextMuted,
		TextTransparency = 1,
		Text = tracked(badgeText),
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 5,
		Parent = loaderLayer,
	})
	bind(ctx, topRight, { TextColor3 = "TextMuted" })

	-- Hero logotype with a colored glow copy behind it.
	local titleHolder: Frame = create("Frame", {
		Name = "TitleHolder",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.385),
		Size = UDim2.new(0.74, 0, 0.19, 0),
		BackgroundTransparency = 1,
		ZIndex = 6,
		Parent = loaderLayer,
	})
	create("UISizeConstraint", { MinSize = Vector2.new(0, 46), MaxSize = Vector2.new(100000, 150), Parent = titleHolder })
	local titleGlow: TextLabel = create("TextLabel", {
		Name = "Glow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1.04, 1.08),
		BackgroundTransparency = 1,
		FontFace = heroFont,
		Text = brand,
		TextScaled = true,
		TextWrapped = false,
		TextColor3 = theme.Accent,
		TextTransparency = 1,
		ZIndex = 1,
		Parent = titleHolder,
	})
	local titleLabel: TextLabel = create("TextLabel", {
		Name = "Title",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		FontFace = heroFont,
		Text = brand,
		TextScaled = true,
		TextWrapped = false,
		TextColor3 = Color3.new(1, 1, 1),
		TextTransparency = 1,
		ZIndex = 2,
		Parent = titleHolder,
	})
	local titleGradient: UIGradient = create("UIGradient", { Parent = titleLabel, Rotation = 90 })
	local titleScale: UIScale = create("UIScale", { Parent = titleHolder, Scale = 1 })

	-- Accent pill: pulsing dot + tracked tag.
	local tagPill: Frame = create("Frame", {
		Name = "Tag",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.555),
		Size = UDim2.new(0, 0, 0, 22),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = theme.Accent,
		BackgroundTransparency = 0.88,
		BorderSizePixel = 0,
		ZIndex = 6,
		Parent = loaderLayer,
	})
	addCorner(tagPill, UDim.new(1, 0))
	addPadding(tagPill, 0, 11, 0, 9)
	addList(tagPill, Enum.FillDirection.Horizontal, 6, Enum.HorizontalAlignment.Center, Enum.VerticalAlignment.Center)
	local tagDot: Frame = create("Frame", {
		Name = "Dot",
		LayoutOrder = 1,
		Size = UDim2.fromOffset(5, 5),
		BackgroundColor3 = theme.Accent,
		BorderSizePixel = 0,
		ZIndex = 7,
		Parent = tagPill,
	})
	addCorner(tagDot, UDim.new(1, 0))
	local dotScale: UIScale = create("UIScale", { Parent = tagDot, Scale = 1 })
	loopTween(
		ctx,
		dotScale,
		TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ Scale = 0.5 }
	)
	local tagLabel: TextLabel = create("TextLabel", {
		Name = "Label",
		LayoutOrder = 2,
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		FontFace = FONT_MONO,
		TextSize = 9,
		TextColor3 = theme.Accent,
		TextTransparency = 1,
		Text = tracked(tostring(cfg.LoaderTag or "NOW LOADING")),
		ZIndex = 7,
		Parent = tagPill,
	})
	bind(ctx, tagLabel, { TextColor3 = "Accent" })

	-- Stage line with fading dashes.
	local stageText = tostring(cfg.LoaderTitle or cfg.Subtitle or (tostring(cfg.Title or "NovaUI") .. " Interface"))
	local stageUpper = string.upper(stageText)
	local stageFont = if stageUpper:find("[\128-\255]") == nil then FONT_MONO else FONT_SEMI
	local stageRow: Frame = create("Frame", {
		Name = "StageRow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.635),
		Size = UDim2.new(0.7, 0, 0, 24),
		BackgroundTransparency = 1,
		ZIndex = 6,
		Parent = loaderLayer,
	})
	create("UISizeConstraint", { MinSize = Vector2.new(200, 24), MaxSize = Vector2.new(520, 24), Parent = stageRow })
	local dashLeft: Frame = create("Frame", {
		Name = "DashLeft",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(48, 1),
		BackgroundColor3 = theme.Accent,
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = stageRow,
	})
	bind(ctx, dashLeft, { BackgroundColor3 = "Accent" })
	create("UIGradient", {
		Parent = dashLeft,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.55, 0.55),
			NumberSequenceKeypoint.new(1, 0.15),
		}),
	})
	local dashRight: Frame = create("Frame", {
		Name = "DashRight",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(48, 1),
		BackgroundColor3 = theme.Accent,
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = stageRow,
	})
	bind(ctx, dashRight, { BackgroundColor3 = "Accent" })
	create("UIGradient", {
		Parent = dashRight,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.15),
			NumberSequenceKeypoint.new(0.45, 0.55),
			NumberSequenceKeypoint.new(1, 1),
		}),
	})
	local stageLabel: TextLabel = create("TextLabel", {
		Name = "Stage",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -116, 1, 0),
		BackgroundTransparency = 1,
		FontFace = stageFont,
		TextSize = 13,
		TextScaled = true,
		TextWrapped = false,
		TextColor3 = theme.Text,
		TextTransparency = 1,
		Text = tracked(stageText),
		ZIndex = 2,
		Parent = stageRow,
	})
	bind(ctx, stageLabel, { TextColor3 = "Text" })

	-- Loading label + glowing progress bar with a bright head.
	local loadingLabel: TextLabel = create("TextLabel", {
		Name = "LoadingLabel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.725),
		Size = UDim2.new(0, 0, 0, 12),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		FontFace = FONT_MONO,
		TextSize = 9,
		TextColor3 = theme.TextMuted,
		TextTransparency = 1,
		Text = tracked("LOADING"),
		ZIndex = 6,
		Parent = loaderLayer,
	})
	bind(ctx, loadingLabel, { TextColor3 = "TextMuted" })

	local trackGlow: Frame = create("Frame", {
		Name = "TrackGlow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.775),
		Size = UDim2.new(0.4, 0, 0, 16),
		BackgroundColor3 = theme.Accent,
		BackgroundTransparency = 0.9,
		BorderSizePixel = 0,
		ZIndex = 5,
		Parent = loaderLayer,
	})
	addCorner(trackGlow, UDim.new(1, 0))
	create("UISizeConstraint", { MinSize = Vector2.new(164, 16), MaxSize = Vector2.new(376, 16), Parent = trackGlow })
	local track: Frame = create("Frame", {
		Name = "ProgressTrack",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.775),
		Size = UDim2.new(0.4, 0, 0, 4),
		BackgroundColor3 = theme.Track,
		BorderSizePixel = 0,
		ZIndex = 6,
		Parent = loaderLayer,
	})
	bind(ctx, track, { BackgroundColor3 = "Track" })
	create("UISizeConstraint", { MinSize = Vector2.new(160, 4), MaxSize = Vector2.new(360, 4), Parent = track })
	addCorner(track, UDim.new(1, 0))
	local fill: Frame = create("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = theme.Accent,
		BorderSizePixel = 0,
		ZIndex = 7,
		Parent = track,
	})
	addCorner(fill, UDim.new(1, 0))
	local fillGradient: UIGradient = create("UIGradient", { Parent = fill, Rotation = 0 })
	local headGlow: Frame = create("Frame", {
		Name = "HeadGlow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(18, 18),
		BackgroundColor3 = theme.Accent,
		BackgroundTransparency = 0.55,
		BorderSizePixel = 0,
		ZIndex = 8,
		Parent = track,
	})
	addCorner(headGlow, UDim.new(1, 0))
	local head: Frame = create("Frame", {
		Name = "Head",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(3, 11),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = 9,
		Parent = track,
	})
	addCorner(head, UDim.new(1, 0))

	local credit: TextLabel = create("TextLabel", {
		Name = "Credit",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 36, 1, -20),
		Size = UDim2.new(0, 0, 0, 14),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		FontFace = FONT_MONO,
		TextSize = 10,
		TextColor3 = theme.TextMuted,
		TextTransparency = 1,
		Text = "Made by " .. tostring(cfg.Author or cfg.Title or "NovaUI"),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 5,
		Parent = loaderLayer,
	})
	bind(ctx, credit, { TextColor3 = "TextMuted" })

	for i = 1, 3 do
		local slash: Frame = create("Frame", {
			Name = "Slash",
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, -(34 + (3 - i) * 10), 1, -19),
			Size = UDim2.fromOffset(3, 14),
			Rotation = 24,
			BackgroundColor3 = theme.Accent,
			BackgroundTransparency = 0.62 - i * 0.16,
			BorderSizePixel = 0,
			ZIndex = 5,
			Parent = loaderLayer,
		})
		addCorner(slash, UDim.new(1, 0))
		bind(ctx, slash, { BackgroundColor3 = "Accent" })
	end

	-- Swallows clicks so the window underneath cannot be used while loading.
	local shield: TextButton = create("TextButton", {
		Name = "Shield",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		ZIndex = 30,
		Parent = loaderLayer,
	})

	-- Every visible element fades in/out through its own transparency.
	-- labelFinal[label] = { visible transparency, extra fade-in delay }
	local labelFinal: { [any]: { number } } = {
		[topLeft] = { 0.35, 0 },
		[topRight] = { 0.35, 0.04 },
		[titleLabel] = { 0, 0 },
		[titleGlow] = { 0.7, 0 },
		[tagLabel] = { 0, 0.08 },
		[stageLabel] = { 0, 0.12 },
		[loadingLabel] = { 0, 0.16 },
		[credit] = { 0.3, 0.2 },
	}
	local fadeItems: { { inst: any, prop: string, base: number, final: number, delay: number } } = {
		{ inst = loaderLayer, prop = "BackgroundTransparency", base = 0, final = 0, delay = 0 },
	}
	for _, d in loaderLayer:GetDescendants() do
		if d:IsA("Frame") then
			local base = (d :: any).BackgroundTransparency
			table.insert(fadeItems, { inst = d, prop = "BackgroundTransparency", base = base, final = base, delay = 0 })
		elseif d:IsA("TextLabel") then
			local spec = labelFinal[d]
			if spec then
				table.insert(
					fadeItems,
					{ inst = d, prop = "TextTransparency", base = 1, final = spec[1], delay = spec[2] }
				)
			end
		end
	end

	-- Theme-driven palette (repainted automatically by paint() when SetTheme is called).
	local function loaderLuminance(c: Color3): number
		return c.R * 0.299 + c.G * 0.587 + c.B * 0.114
	end
	paint(ctx, loaderLayer, function()
		local t = ctx.theme
		local dark = loaderLuminance(t.Background) < 0.4
		local black = Color3.new(0, 0, 0)
		local white = Color3.new(1, 1, 1)
		local baseDeep = if dark then t.Background:Lerp(black, 0.55) else t.Background:Lerp(white, 0.42)
		local baseMid = if dark then t.Background:Lerp(black, 0.8) else t.Background:Lerp(white, 0.08)
		local heroInk = if dark then white else t.Text

		loaderLayer.BackgroundColor3 = baseDeep
		bgWash.Color = ColorSequence.new(baseDeep, baseMid)
		washLeft.BackgroundColor3 = t.Accent
		washRight.BackgroundColor3 = t.Accent
		heroGlow.BackgroundColor3 = t.Accent
		heroGlow.BackgroundTransparency = if dark then 0.9 else 0.94
		for _, line in gridLines do
			line.BackgroundColor3 = if dark then t.Stroke:Lerp(white, 0.25) else t.Stroke
		end
		scanline.BackgroundColor3 = t.Accent:Lerp(white, 0.3)
		leftGlow.BackgroundColor3 = t.Accent
		leftBarGlow.BackgroundColor3 = t.Accent
		leftBar.BackgroundColor3 = t.Accent:Lerp(white, 0.35)
		rightBeamGlow.BackgroundColor3 = t.Accent
		rightBeam.BackgroundColor3 = t.Accent:Lerp(white, 0.25)
		vignette.BackgroundColor3 = if dark then black else white
		tagPill.BackgroundColor3 = t.Accent
		tagDot.BackgroundColor3 = t.Accent
		trackGlow.BackgroundColor3 = t.Accent

		titleGlow.TextColor3 = t.Accent
		titleLabel.TextColor3 = heroInk
		titleGradient.Color = ColorSequence.new(heroInk, heroInk:Lerp(t.Accent, 0.55))
		fill.BackgroundColor3 = t.Accent
		fillGradient.Color = ColorSequence.new(t.Accent:Lerp(white, 0.25), t.Accent2 or t.Accent)
		headGlow.BackgroundColor3 = t.Accent
		head.BackgroundColor3 = white
	end)

	local loaderEnabled = not ctx.reducedMotion
	loader.enabled = loaderEnabled
	loader.toggles = loaderEnabled and cfg.Loader ~= false
	loader.ready = true

	local loaderGen = 0
	local loaderTweens: { Tween } = {}

	local function cancelLoaderTweens()
		for _, tw in loaderTweens do
			pcall(function()
				tw:Cancel()
			end)
		end
		table.clear(loaderTweens)
	end

	local function loaderTween(
		inst: Instance,
		duration: number,
		props: { [string]: any },
		delay: number?,
		style: Enum.EasingStyle?,
		direction: Enum.EasingDirection?
	): Tween?
		if loaderLayer.Parent == nil then
			return nil
		end
		local info = TweenInfo.new(
			duration,
			style or Enum.EasingStyle.Quad,
			direction or Enum.EasingDirection.Out,
			0,
			false,
			delay or 0
		)
		local ok, tw = pcall(function()
			return TweenService:Create(inst, info, props)
		end)
		if not ok or tw == nil then
			-- Never leave the loader stuck half-faded: jump straight to the end state.
			for prop, value in props do
				pcall(function()
					(inst :: any)[prop] = value
				end)
			end
			return nil
		end
		table.insert(loaderTweens, tw)
		tw:Play()
		return tw
	end

	-- kind: "Boot" (long, first load), "Open" or "Close" (window toggle).
	-- The loader covers only the window itself; onCovered runs while it is fully opaque.
	loader.play = function(kind: string, onCovered: (() -> ())?)
		if not loader.enabled or state.destroyed or loaderLayer.Parent == nil then
			if onCovered then
				local ok, err = pcall(onCovered)
				if not ok then
					warn("[NovaUI] loader callback error: " .. tostring(err))
				end
			end
			return
		end
		loaderGen += 1
		local myGen = loaderGen
		cancelLoaderTweens()
		loader.busy = true
		loaderLayer.Visible = true
		shield.Active = true

		local isBoot = kind == "Boot"
		local duration = if isBoot then 2.0 elseif kind == "Open" then 0.72 else 0.5

		-- Rewind every animated property so each play looks identical.
		-- Boot starts fully covered with text fading in; toggles fade the whole layer in.
		for _, item in fadeItems do
			local shown = if item.prop == "BackgroundTransparency" then item.base else item.final
			local start = if isBoot and item.prop ~= "TextTransparency" then shown else 1
			item.inst[item.prop] = start
		end
		fill.Size = UDim2.fromScale(0, 1)
		head.Position = UDim2.fromScale(0, 0.5)
		headGlow.Position = UDim2.fromScale(0, 0.5)
		titleScale.Scale = 0.9

		local d = if isBoot then 0.1 else 0.04
		if not isBoot then
			for _, item in fadeItems do
				if item.prop == "BackgroundTransparency" then
					loaderTween(item.inst, 0.22, { BackgroundTransparency = item.base })
				end
			end
		end
		loaderTween(titleScale, 0.55, { Scale = 1 }, d, Enum.EasingStyle.Back)
		for _, item in fadeItems do
			if item.prop == "TextTransparency" then
				loaderTween(item.inst, 0.4, { TextTransparency = item.final }, d + item.delay)
			end
		end

		local revealed = false
		local function reveal()
			if revealed then
				return
			end
			revealed = true
			if loaderGen ~= myGen or state.destroyed or loaderLayer.Parent == nil then
				return
			end
			if onCovered then
				local ok, err = pcall(onCovered)
				if not ok then
					warn("[NovaUI] loader callback error: " .. tostring(err))
				end
			end
			if loaderGen ~= myGen or state.destroyed then
				return
			end
			shield.Active = false
			local isClose = kind == "Close"
			local fadeDur = if isClose then 0.2 else 0.42
			local fadeDelay = if isClose then 0 else 0.04
			for _, item in fadeItems do
				loaderTween(
					item.inst,
					fadeDur,
					{ [item.prop] = 1 },
					fadeDelay,
					Enum.EasingStyle.Quint,
					Enum.EasingDirection.InOut
				)
			end
			if isClose then
				-- Slide the whole window away together with the loader fade.
				if slideBase then
					main.Position = slideBase
					slideBase = nil
				end
				local base = main.Position
				slideBase = base
				loaderTween(
					main,
					0.2,
					{ Position = base + UDim2.fromOffset(-56, 0) },
					0,
					Enum.EasingStyle.Quad,
					Enum.EasingDirection.In
				)
				loaderTween(
					mainScale,
					0.2,
					{ Scale = 0.94 },
					0,
					Enum.EasingStyle.Quad,
					Enum.EasingDirection.In
				)
			end
			task.delay(fadeDur + fadeDelay + 0.04, function()
				if loaderGen ~= myGen then
					return
				end
				loader.busy = false
				if not state.destroyed and loaderLayer.Parent ~= nil then
					loaderLayer.Visible = false
				end
				if isClose and not state.visible and not state.destroyed then
					if slideBase then
						main.Position = slideBase
						slideBase = nil
					end
					mainScale.Scale = 1
					main.Visible = false
				end
			end)
		end

		local progress = loaderTween(
			fill,
			duration,
			{ Size = UDim2.fromScale(1, 1) },
			0,
			Enum.EasingStyle.Quad,
			Enum.EasingDirection.InOut
		)
		loaderTween(
			head,
			duration,
			{ Position = UDim2.fromScale(1, 0.5) },
			0,
			Enum.EasingStyle.Quad,
			Enum.EasingDirection.InOut
		)
		loaderTween(
			headGlow,
			duration,
			{ Position = UDim2.fromScale(1, 0.5) },
			0,
			Enum.EasingStyle.Quad,
			Enum.EasingDirection.InOut
		)
		if progress then
			progress.Completed:Once(reveal)
		end
		-- Safety net: reveal even if the progress tween never reports completion.
		task.delay(duration + 0.15, reveal)
	end

	if cfg.Parent then
		gui.Parent = cfg.Parent
	else
		local lp = Players.LocalPlayer
		if lp then
			gui.Parent = lp:WaitForChild("PlayerGui")
		else
			warn("[NovaUI] Players.LocalPlayer is nil. Run this as a LocalScript on the client.")
		end
	end

	local function welcomeNotify()
		if cfg.Welcome then
			notify(ctx, {
				Title = "Welcome to " .. tostring(cfg.Title or "NovaUI"),
				Content = if ctx.toggleKey ~= nil and ctx.toggleKey ~= false
					then "Press " .. prettyKey(ctx.toggleKey) .. " to show or hide the window."
					else "Use the window controls to show or hide this panel.",
				Type = "Info",
				Duration = 4,
			})
		end
	end

	if loaderEnabled and cfg.Intro ~= false then
		-- First load: the loader lives inside the window, so the window is shown right away
		-- with a small pop-in and the content is revealed once the bar completes.
		main.Visible = state.visible
		slideBase = nil
		mainScale.Scale = 0.96
		loaderTween(mainScale, 0.45, { Scale = 1 }, 0, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		loader.play("Boot", function()
			if state.visible and not state.destroyed then
				welcomeNotify()
			end
		end)
	else
		mainScale.Scale = 1
		slideIn()
		welcomeNotify()
	end

	----------------------------------------------------------------
	-- Public Window object
	----------------------------------------------------------------
	local configFolder = cfg.ConfigFolder or cfg.Folder or "NovaUI"
	local tabObjects: { [TabState]: Tab } = {}
	local window: any
	window = {
		Gui = gui,
		Flags = ctx.flags,
		AddTab = function(_: any, c: TabConfig): Tab
			local tabState, tab = buildTab(ctx, tabsScroll, pages, c, #tabs + 1, selectTab, sidebarNav)
			table.insert(tabs, tabState)
			tabObjects[tabState] = tab
			if #tabs == 1 then
				selectTab(tabState)
			end
			return tab
		end,
		SelectTab = function(_: any, target: any)
			for tabState, tab in tabObjects do
				if tab == target or tabState.name == target then
					selectTab(tabState)
					return
				end
			end
		end,
		SetSidebar = function(_: any, expanded: boolean?)
			state.sidebarAuto = false
			setSidebar(if expanded == nil then true else expanded == true)
		end,
		ToggleSidebar = function(_: any)
			toggleSidebar()
		end,
		SetTheme = function(_: any, newTheme: string | Theme)
			applyTheme(ctx, newTheme)
		end,
		Show = function(_: any)
			setVisible(true)
		end,
		Hide = function(_: any)
			setVisible(false)
		end,
		Toggle = function(_: any)
			setVisible(not state.visible)
		end,
		Minimize = function(_: any, minimized: boolean?)
			if minimized == nil then
				setMinimized(not state.minimized)
			else
				setMinimized(minimized)
			end
		end,
		Maximize = function(_: any, maximized: boolean?)
			if maximized == nil then
				setMaximized(not state.maximized)
			else
				setMaximized(maximized)
			end
		end,
		SetToggleKey = function(_: any, key: Enum.KeyCode?)
			setToggleKey(key)
		end,
		Tag = function(_: any, tagCfg: any)
			addTag(tagCfg)
		end,
		Notify = function(_: any, c: any)
			if state.destroyed then
				return
			end
			notify(ctx, c)
		end,
		Confirm = function(_: any, c: any)
			if state.destroyed then
				return
			end
			confirmDialog(c)
		end,
		CloseConfirm = function(_: any)
			closeConfirm(false)
		end,
		ExportConfig = function(_: any): string
			return exportConfig(ctx)
		end,
		ImportConfig = function(_: any, json: string): boolean
			return importConfig(ctx, json)
		end,
		SaveConfig = function(_: any, name: string): boolean
			local write = ENV.writefile
			if type(write) ~= "function" then
				warn("[NovaUI] SaveConfig needs writefile (not available here). Use ExportConfig() instead.")
				return false
			end
			local isfolder, makefolder = ENV.isfolder, ENV.makefolder
			if
				type(isfolder) == "function"
				and type(makefolder) == "function"
				and not (isfolder :: any)(configFolder)
			then
				pcall(makefolder :: any, configFolder)
			end
			local ok = pcall(write, configPath(configFolder, name), exportConfig(ctx))
			return ok
		end,
		LoadConfig = function(_: any, name: string): boolean
			local read, isfile = ENV.readfile, ENV.isfile
			if type(read) ~= "function" then
				return false
			end
			local path = configPath(configFolder, name)
			if type(isfile) == "function" and not (isfile :: any)(path) then
				return false
			end
			local ok, content = pcall(read, path)
			if not ok or type(content) ~= "string" then
				return false
			end
			return importConfig(ctx, content)
		end,
		ListConfigs = function(_: any): { string }
			local list = ENV.listfiles
			local names: { string } = {}
			if type(list) ~= "function" then
				return names
			end
			local ok, files = pcall(list, configFolder)
			if ok and type(files) == "table" then
				for _, file in files do
					local base = tostring(file):match("([^/\\]+)%.json$")
					if base then
						table.insert(names, base)
					end
				end
			end
			return names
		end,
		Destroy = function(_: any)
			if state.destroyed then
				return
			end
			state.destroyed = true
			dialogClose = nil
			closePopup(ctx)
			ctx.maid:Clean()
			gui:Destroy()
			local index = table.find(NovaUI.Windows, window)
			if index then
				table.remove(NovaUI.Windows, index)
			end
		end,
	}
	window.Tab = window.AddTab
	table.insert(NovaUI.Windows, window)
	return window
end

NovaUI.CreateWindow = function(selfOrCfg: any, maybeCfg: any?): Window
	local raw: any = if selfOrCfg == NovaUI then maybeCfg else selfOrCfg
	local cfg = (if type(raw) == "table" then raw else {}) :: WindowConfig
	return createWindow(cfg)
end

NovaUI.Notify = function(_: any, cfg: any)
	for _, w in NovaUI.Windows do
		w:Notify(cfg)
	end
end

NovaUI.SetTheme = function(_: any, theme: string | Theme)
	for _, w in NovaUI.Windows do
		w:SetTheme(theme)
	end
end

----------------------------------------------------------------------
-- Built-in demo (created when this file runs as a script)
----------------------------------------------------------------------

local function buildDemo(): Window
	local window = NovaUI:CreateWindow({
		Title = "NovaUI",
		Icon = "layout-grid",
		Subtitle = "Single-file UI library",
		Badge = "v" .. NovaUI.Version,
		ToggleKey = Enum.KeyCode.RightShift,
		Theme = "Crimson",
		Size = Vector2.new(920, 600),
		FooterText = "NovaUI demo",
		Intro = true,
		Welcome = true,
		-- Windows 11 style title-bar controls are the default. Use Buttons = "Mac" for traffic lights.
		Buttons = "Windows",
	})

	local home = window:Tab({
		Title = "Home",
		Desc = "Demo elements. Press RightShift to hide or show the window.",
		Icon = "house",
	})

	local general = home:Section({ Title = "General", Icon = "sliders-horizontal" })
	general:Toggle({
		Title = "Enable feature",
		Desc = "A simple on/off switch",
		Flag = "demo_toggle",
		Default = true,
		Callback = function(value)
			print("[NovaUI] toggle:", value)
		end,
	})
	general:Slider({
		Title = "Volume",
		Desc = "Slider example",
		Flag = "demo_slider",
		Value = { Min = 0, Max = 100, Default = 50 },
		Step = 1,
		Suffix = "%",
		Callback = function(value)
			print("[NovaUI] slider:", value)
		end,
	})
	general:Dropdown({
		Title = "Mode",
		Desc = "Dropdown example",
		Flag = "demo_mode",
		Values = { "Fast", "Balanced", "Quality" },
		Default = "Balanced",
		Callback = function(value)
			print("[NovaUI] dropdown:", value)
		end,
	})
	general:Input({
		Title = "Display name",
		Desc = "Input example",
		Flag = "demo_name",
		Default = "Player",
		Placeholder = "Type a name...",
		Callback = function(value)
			print("[NovaUI] input:", value)
		end,
	})
	local keybind = general:Keybind({
		Title = "Feature key",
		Desc = "Press to test the keybind",
		Flag = "demo_key",
		Default = Enum.KeyCode.F,
	})
	keybind:OnChanged(function(key)
		print("[NovaUI] keybind:", if key then key.Name else "None")
	end)
	general:Button({
		Title = "Show a toast",
		Variant = "Primary",
		Icon = "bell",
		Callback = function()
			window:Notify({
				Title = "Hello",
				Content = "NovaUI is running.",
				Type = "Success",
				Duration = 3,
			})
		end,
	})

	local about = home:Section({ Title = "About", Icon = "info" })
	about:Paragraph({
		Title = "NovaUI",
		Text = "Single-file UI library for Roblox. The usage is similar to WindUI.",
	})
	about:Divider()
	about:Label("Click the key chip in the footer to change the toggle key.")

	local style = window:Tab({
		Title = "Style",
		Desc = "Theme and config helpers.",
		Icon = "palette",
	})
	local themeSection = style:Section({ Title = "Theme", Icon = "sun", Column = "Left" })
	themeSection:Button({
		Title = "Dark theme",
		Desc = "Charcoal surfaces with a violet glow",
		Icon = "moon",
		Callback = function()
			window:SetTheme("Dark")
		end,
	})
	themeSection:Button({
		Title = "Light theme",
		Desc = "Bright surfaces with soft contrast",
		Icon = "sun",
		Callback = function()
			window:SetTheme("Light")
		end,
	})
	themeSection:Button({
		Title = "Crimson theme",
		Desc = "Dark surfaces with a red accent",
		Icon = "palette",
		Callback = function()
			window:SetTheme("Crimson")
		end,
	})
	local configSection = style:Section({ Title = "Config", Icon = "save", Column = "Right" })
	configSection:Button({
		Title = "Export to output",
		Desc = "Print every flag as JSON to the console",
		Icon = "copy",
		Callback = function()
			print("[NovaUI] config:", window:ExportConfig())
		end,
	})
	configSection:Button({
		Title = "Import config",
		Desc = "Reload the exported JSON",
		Icon = "rotate-ccw",
		Callback = function()
			local json = window:ExportConfig()
			local ok = window:ImportConfig(json)
			window:Notify({
				Title = if ok then "Config imported" else "Config import failed",
				Type = if ok then "Success" else "Error",
			})
		end,
	})
	configSection:Button({
		Title = "Destroy window",
		Desc = "Remove the interface from your screen",
		Variant = "Danger",
		Icon = "trash-2",
		Callback = function()
			window:Confirm({
				Title = "Delete NovaUI?",
				Content = "This removes the whole interface from your screen. Run the script again to bring it back.",
				ConfirmText = "Delete",
				CancelText = "Cancel",
				Variant = "Danger",
				Icon = "trash-2",
				OnConfirm = function()
					window:Destroy()
				end,
			})
		end,
	})

	-- Elements can also be added directly on a tab, like WindUI.
	style:Toggle({
		Title = "Direct element on tab",
		Desc = "Added with Tab:Toggle()",
		Flag = "demo_direct",
		Default = false,
	})

	return window
end

NovaUI.Demo = buildDemo

-- When this file is a LocalScript (or run with loadstring), open the demo now.
-- When it is a ModuleScript, only return the library so other scripts can require it.
local runningAsModule = false
if script ~= nil then
	local ok, result = pcall(function()
		return (script :: any):IsA("ModuleScript")
	end)
	runningAsModule = ok and result == true
end

if not runningAsModule then
	task.spawn(function()
		local ok, err = xpcall(buildDemo, debug.traceback)
		if not ok then
			warn("[NovaUI] demo error: " .. tostring(err))
			print("[NovaUI] demo error: " .. tostring(err))
		end
	end)
end

return NovaUI
