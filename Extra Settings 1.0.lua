local version = "1.0 - Extra Settings"

function widget:GetInfo()
    return {
        name      = "Extra Settings",
        desc      = "Skyboxes, Post-Processing, and Environment settings.",
        author    = "[Grump]SunlessK",
        date      = "2026",
        layer     = -10000, 
        enabled   = true,
        depends   = {'gl4'}
    }
end

--------------------------------------------------------------------------------
-- SETTINGS & STATE
--------------------------------------------------------------------------------
local sp, g = Spring, gl
local vsx, vsy = sp.GetViewGeometry()
local userWidgetScale = 1.0
local widgetScale = math.max(0.6, vsy / 1080) * userWidgetScale

local font2
local isUIOpen = true
local isCompactMode = false
local isFullScreen = false
local isPerfMode = false
local activeCategory = 1 -- 1=Skybox, 2=PostFX, 3=Environment, 4=Favorites, 5=Info

local favorites = {} -- Dictionary of pinned settings "cfgName_id" -> true
local hoveredDesc = nil
local hoveredTitle = nil

-- Draggable Window State
local uiX = 20
local uiY = -1
local isGUIHidden = false
local isDragging = false
local wasDragged = false
local dragOffsetX, dragOffsetY = 0, 0

local isDraggingScroll = false
local scrollDragStartY = 0
local scrollDragStartOffset = 0
local scrollDragRatio = 1
local currentMaxScroll = 0

local hoverStates = {}
local lastDrawTime = os.clock()

local savedProfiles = {}
local categoryCollapsed = {}

local searchString = ""
local isSearchFocused = false
local hoveredSkyboxFile = nil
local isSkyboxLibraryOpen = false

local isDraggingSlider = false
local draggingSliderOpt = nil
local draggingSliderX1, draggingSliderX2 = 0, 0

local spGetTimer = Spring.GetTimer
local spDiffTimers = Spring.DiffTimers
local profilerTimerList = {}
local avgRenderMs = 0

local origLighting, origSunDir
local skyboxAvgColor = { 1.0, 1.0, 1.0 }
local avgTex 
local CYCLE_LEN = 120

local groundDir = "LuaUI/Images/ground/"
local groundFiles = {}
local activeGroundIndex = 0 
local activeGroundTex = nil
local activeGroundNormTex = nil
local activeGroundAOTex = nil
local activeGroundRoughTex = nil
local activeGroundDispTex = nil
local isGroundLibraryOpen = false
local fakeGroundOpt = { id="ground_scale", name="Texture Scale", idx=4, slider=true, vals={"0.1x", "0.5x", "1x", "2x", "4x", "10x"}, data={0.0005, 0.0025, 0.005, 0.01, 0.02, 0.05}, def=4, desc="Adjusts the size/tiling of the custom ground texture." }
local fakeGroundBlendOpt = { id="ground_blend", name="Blend Mode", idx=1, vals={"Replace", "Multiply", "Screen", "Overlay", "Soft Light"}, data={0.0, 1.0, 2.0, 3.0, 4.0}, def=1, desc="How the custom ground texture mixes with the original map terrain." }
local hoveredGroundFile = nil

local MAX_BEND_UNITS = 64
local unitBendPositions = {}
for i = 1, MAX_BEND_UNITS * 4 do unitBendPositions[i] = 0 end
local unitBendCount = 0

local spGetVisibleUnits = Spring.GetVisibleUnits
local spGetUnitPosition = Spring.GetUnitPosition
local spGetUnitDefID = Spring.GetUnitDefID
local spGetCameraPosition = Spring.GetCameraPosition

local unitBendRadius = {}
for unitDefID, unitDef in pairs(UnitDefs) do
	local isShip = unitDef.modCategories and unitDef.modCategories.ship
	if not unitDef.isBuilding and not unitDef.canFly and not isShip then
		local radius = unitDef.radius or 20
		if radius > 10 then unitBendRadius[unitDefID] = radius end
	end
end

local function scanUnitPositions()
	local cx, cy, cz = spGetCameraPosition()
	local visibleUnits = spGetVisibleUnits(-1, nil, false)
	local count = 0
	if visibleUnits then
		for i = 1, #visibleUnits do
			local unitID = visibleUnits[i]
			local unitDefID = spGetUnitDefID(unitID)
			if unitDefID then
				local radius = unitBendRadius[unitDefID]
				if radius then
					local ux, _, uz = spGetUnitPosition(unitID)
					if ux then
                        if math.abs(ux - cx) < 1500 and math.abs(uz - cz) < 1500 then
                            local offset = count * 4
                            unitBendPositions[offset + 1] = ux
                            unitBendPositions[offset + 2] = uz
                            unitBendPositions[offset + 3] = radius + 15
                            unitBendPositions[offset + 4] = 1.0
                            count = count + 1
                            if count >= MAX_BEND_UNITS then break end
                        end
					end
				end
			end
		end
	end
	unitBendCount = count
end

--------------------------------------------------------------------------------
-- CONFIGURATION ARRAYS
--------------------------------------------------------------------------------
local cfgSkybox = {
    { id = "mode",     name = "Projection Type", idx = 1, vals = {"Panorama", "Cubemap Cross", "Cubemap Row"}, data = {0, 1, 2}, def=1, desc="How the skybox image maps to the world." },
    { id = "flip",     name = "Flip Horizon",    idx = 1, vals = {"[ OFF ]", "[ ON ]"}, data = {0.0, 1.0}, def=1, desc="Mirror the skybox horizontally." },
    { id = "adaptive", name = "Adaptive Light",  idx = 1, vals = {"[ OFF ]", "[ ON ]"}, data = {0.0, 1.0}, def=1, desc="Change map lighting to match skybox colors." },
    { id = "daynight", name = "Day/Night Cycle", idx = 1, vals = {"[ OFF ]", "[ ON ]"}, data = {0.0, 1.0}, def=1, desc="Animate the sun moving across the sky." }
}

local cfgEnv = {
    { id = "water",    name = "Water Tint",     idx = 1, vals = {"[ Map Default ]", "Abyssal Blue", "Toxic Sludge", "Blood Ocean"}, data = {0.0, 1.0, 2.0, 3.0}, def=1, desc="Override water colors." },
    { id = "shadow",   name = "Shadow Tint",    idx = 1, vals = {"[ Map Default ]", "Cold Blue", "Purple Haze", "Martian Red"}, def=1, desc="Change the color of map shadows." },
    { id = "edge",     name = "Map Edge Skirt", idx = 1, vals = {"Solid Block", "Paper Thin (Void)"}, def=1, desc="Draw the edges of the map." },
    { id = "dynFov",   name = "Dynamic FOV",    idx = 1, vals = {"[ OFF ]", "Subtle Wide", "Extreme Drone Lens"}, data = {0.0, 1.0, 2.5}, def=1, desc="Widen camera FOV based on height." },
    { id = "depthFog", name = "Depth Fog",      idx = 1, vals = {"[ OFF ]", "Light Haze", "Dense Fog", "Silent Hill"}, data = {0.0, 0.4, 0.7, 1.2}, def=1, desc="Add height-based atmospheric fog." },
    { id = "biome",    name = "Biome Override", idx = 1, vals = {"[ OFF ]", "Winterize", "Corrupt (Purple)", "Martian (Red)"}, data = {0.0, 1.0, 2.0, 3.0}, def=1, desc="Change the terrain texture colors completely." },
    { id = "grass",    name = "3D Grass Preset",idx = 1, vals = {"[ OFF ]", "Spring Meadow", "Golden Wheat", "Alien Kelp", "Scorched Earth"}, data = {0.0, 1.0, 2.0, 3.0, 4.0}, def=1, desc="Adds lightweight 3D volumetric grass. Injects depth so units clip naturally." },
}

local cfgPostFX = {
    { cat="Color & Tone", id = "theme",       name = "Theme Preset",idx = 1, vals = {"[ NONE ]", "The Matrix", "Mars", "Noir", "Overwatch"}, data = {0.0, 1.0, 2.0, 3.0, 4.0}, def=1, desc="Quick color-grading presets." },
    { cat="Color & Tone", id = "colorBlind",  name = "Color Blind", idx = 1, vals = {"[ OFF ]", "Protanopia", "Deuteranopia", "Tritanopia"}, data = {0.0, 1.0, 2.0, 3.0}, def=1, desc="Simulates/Corrects for color vision deficiencies." },
    { cat="Color & Tone", id = "colorSplash", name = "Sin City",    idx = 1, vals = {"[ OFF ]", "Red Only", "Blue Only", "Green Only"}, data = {0.0, 1.0, 2.0, 3.0}, def=1, desc="Desaturate everything except the target color." },
    { cat="Color & Tone", id = "brightness",  name = "Brightness",  idx = 5, slider=true, vals = {"0%","25%","50%","75%","100%","125%","150%","175%","200%","250%","300%"}, data = {0.0,0.25,0.5,0.75,1.0,1.25,1.5,1.75,2.0,2.5,3.0}, def = 5, desc="Overall image brightness." },
    { cat="Color & Tone", id = "contrast",    name = "Contrast",    idx = 5, slider=true, vals = {"0%","25%","50%","75%","100%","125%","150%","200%","300%"}, data = {0.0,0.25,0.5,0.75,1.0,1.25,1.5,2.0,3.0}, def = 5, desc="Image contrast and pop." },
    { cat="Color & Tone", id = "vibrance",    name = "Vibrance",    idx = 5, slider=true, vals = {"0%","25%","50%","75%","100%","150%","200%","250%","300%"}, data = {0.0,0.25,0.5,0.75,1.0,1.5,2.0,2.5,3.0}, def = 5, desc="Smart saturation that boosts muted colors more." },
    { cat="Color & Tone", id = "saturation",  name = "Saturation",  idx = 5, slider=true, vals = {"0% (B&W)","25%","50%","75%","100%","150%","200%","300%","500%"}, data = {0.0,0.25,0.5,0.75,1.0,1.5,2.0,3.0,5.0}, def = 5, desc="Color intensity." },
    { cat="Color & Tone", id = "temperature", name = "Color Temp",  idx = 5, slider=true, vals = {"-4","-3","-2","-1","Neutral","+1","+2","+3","+4"}, data = {-0.4,-0.3,-0.2,-0.1,0.0,0.1,0.2,0.3,0.4}, def = 5, desc="Warm (orange) or Cool (blue) tint." },
    { cat="Color & Tone", id = "gamma",       name = "Gamma",       idx = 4, slider=true, vals = {"0.50","0.75","0.90","1.00","1.10","1.25","1.50"}, data = {0.5,0.75,0.9,1.0,1.1,1.25,1.5}, def = 4, desc="Midtone brightness." },
    { cat="Color & Tone", id = "lift",        name = "Shadow Lift", idx = 4, slider=true, vals = {"-30%","-20%","-10%","0%","+10%","+20%","+30%"}, data = {-0.3,-0.2,-0.1,0.0,0.1,0.2,0.3}, def = 4, desc="Raise or crush the black levels." },
    { cat="Color & Tone", id = "posterize",   name = "Color Depth", idx = 1, vals = {"[ SMOOTH ]","16-Bit","8-Bit","4-Bit","Gameboy"}, data = {0.0,32.0,16.0,8.0,4.0}, def = 1, desc="Reduce the number of colors." },
    { cat="Color & Tone", id = "tonemap",     name = "Tonemapper",  idx=1, vals = {"Linear", "Reinhard", "ACES", "Filmic"}, data = {0.0, 1.0, 2.0, 3.0}, def=1, desc="Curve used to map HDR colors to screen." },
    { cat="Color & Tone", id = "celShade",    name = "Cel Shading", idx = 1, slider=true, vals = {"[ OFF ]", "Light", "Medium", "Heavy", "Ink"}, data = {0.0, 0.2, 0.5, 0.8, 1.0}, def=1, desc="Draws comic-book style black outlines around geometry edges." },
    { cat="Color & Tone", id = "invert",      name = "Invert Colors", idx = 1, vals = {"[ OFF ]", "[ ON ]"}, data = {0.0, 1.0}, def=1, desc="Inverts all screen colors into a photo negative." },
    { cat="Color & Tone", id = "neonOverdrive", name = "Neon Overdrive", idx = 1, slider=true, vals = {"[ OFF ]", "Low", "Medium", "High", "Cyberpunk"}, data = {0.0, 0.4, 0.8, 1.5, 2.5}, def=1, desc="Heavily saturates and illuminates bright colors." },

    { cat="Lens & Distortion", id = "vhs",         name = "VHS Filter",  idx = 1, vals = {"[ OFF ]", "Subtle Retro", "Heavy Analog"}, data = {0.0, 1.0, 2.5}, def = 1, desc="Analog tape distortion and wobble." },
    { cat="Lens & Distortion", id = "vignette",    name = "Vignette",    idx = 1, slider=true, vals = {"[ OFF ]","10%","25%","50%","75%","100%","150%"}, data = {0.0,0.1,0.25,0.5,0.75,1.0,1.5}, def = 1, desc="Darken the corners of the screen." },
    { cat="Lens & Distortion", id = "chroma",      name = "Chroma Shift",idx = 1, slider=true, vals = {"[ OFF ]","Light","Medium","Heavy","Extreme","Acid"}, data = {0.0,0.005,0.015,0.03,0.06,0.15}, def = 1, desc="RGB color separation at the edges." },
    { cat="Lens & Distortion", id = "distortion",  name = "Lens Warp",   idx = 3, slider=true, vals = {"-50%","-25%","[ OFF ]","25%","50%","100%"}, data = {-0.5,-0.25,0.0,0.25,0.5,1.0}, def = 3, desc="Fisheye or pincushion lens distortion." },
    { cat="Lens & Distortion", id = "lensDirt",    name = "Lens Dirt",   idx = 1, slider=true, vals = {"[ OFF ]","Light Dust","Smudged","Filthy"}, data = {0.0,0.3,0.8,1.5}, def = 1, desc="Simulate a dirty camera lens." },
    { cat="Lens & Distortion", id = "heatHaze",    name = "Heat Haze",   idx = 1, slider=true, vals = {"[ OFF ]", "Subtle Mirage", "Desert Baking", "Exhaust Jets"}, data = {0.0, 1.0, 2.5, 5.0}, def = 1, desc="Wobbly air distortion, stronger near the ground." },
    { cat="Lens & Distortion", id = "tiltShift",   name = "Tilt-Shift",  idx = 1, slider=true, vals = {"[ OFF ]", "Light", "Medium", "Heavy", "Extreme"}, data = {0.0, 1.0, 2.0, 3.0, 5.0}, def = 1, desc="Fake miniature effect by blurring top and bottom." },
    { cat="Lens & Distortion", id = "lensBulge",   name = "CRT Bulge",   idx = 1, slider=true, vals = {"[ OFF ]", "Subtle", "Arcade Tube", "Heavy", "Sphere"}, data = {0.0, 0.1, 0.25, 0.5, 1.0}, def=1, desc="Bends the screen to simulate a curved glass monitor." },
    { cat="Lens & Distortion", id = "fisheye",     name = "GoPro Fisheye", idx = 1, slider=true, vals = {"[ OFF ]", "Subtle", "Action Cam", "Extreme", "Sphere"}, data = {0.0, 0.3, 0.6, 1.0, 1.5}, def=1, desc="True spherical fisheye lens distortion." },
    { cat="Lens & Distortion", id = "speedlines",  name = "Anime Speedlines", idx = 1, slider=true, vals = {"[ OFF ]", "Light", "Action", "HyperSpeed"}, data = {0.0, 0.3, 0.6, 1.0}, def=1, desc="Draws fast-moving radial lines from the screen edges." },
    { cat="Lens & Distortion", id = "frost",       name = "Lens Frost",  idx = 1, slider=true, vals = {"[ OFF ]", "Light", "Chilly", "Freezing"}, data = {0.0, 0.4, 0.7, 1.0}, def=1, desc="Adds a frozen, crystallized vignette to the lens." },

    { cat="Blur & Bloom", id = "atmosPersp",  name = "Atmos. Fog",  idx = 1, slider=true, vals = {"[ OFF ]", "Light Haze", "Dense Mist", "Silent Hill"}, data = {0.0, 1.0, 2.5, 5.0}, def=1, desc="Washes out colors in the distance." },
    { cat="Blur & Bloom", id = "edgeBlur",    name = "Edge Blur",   idx = 1, slider=true, vals = {"[ OFF ]","Light","Medium","Heavy","Blind"}, data = {0.0,0.25,0.5,1.0,4.0}, def = 1, desc="Blur the edges of the screen." },
    { cat="Blur & Bloom", id = "bloom",       name = "Core Bloom",  idx = 1, slider=true, vals = {"[ OFF ]","Soft","Medium","Heavy","Blinding"}, data = {0.0,0.5,1.0,2.0,4.0}, def = 1, desc="Glow effect on bright areas." },
    { cat="Blur & Bloom", id = "bloomQuality",name = "Unit Bloom Quality",idx = 1, vals = {"[ OFF ]","Low","Medium","High"}, data = {0,1,2,3}, def=1, desc="Controls BAR's built-in deferred bloom quality preset (requires Bloom Shader Deferred widget)." },
    { cat="Blur & Bloom", id = "bloomUnitStr",name = "Unit Bloom Glow",   idx = 3, slider=true, vals = {"25%","50%","75%","100%","150%","200%","300%","500%"}, data = {0.25,0.5,0.75,1.0,1.5,2.0,3.0,5.0}, def=4, desc="Brightness multiplier for unit bloom glow (requires Bloom Shader Deferred widget)." },
    { cat="Blur & Bloom", id = "fakeGI",      name = "Fake GI (Bounce)",idx = 1, slider=true, vals = {"[ OFF ]","Low","High","Extreme"}, data = {0.0,1.0,2.0,4.0}, def = 1, desc="Scatter glow from bright light sources onto terrain." },
    { cat="Blur & Bloom", id = "ssr",         name = "Wet Puddles (SSR)",idx= 1, slider=true, vals = {"[ OFF ]","Subtle","Wet Ground","Flooded","Storm"}, data = {0.0,0.3,0.6,0.85,1.0}, def = 1, desc="Screen-Space Reflections on wet terrain." },
    { cat="Blur & Bloom", id = "sharpen",     name = "Sharpen (CAS)",idx= 1, slider=true, vals = {"[ OFF ]","Light","Medium","High","Ultra"}, data = {0.0,0.25,0.6,1.0,2.0}, def = 1, desc="Contrast Adaptive Sharpening." },
    { cat="Blur & Bloom", id = "fauxAO",      name = "AO Boost",    idx = 1, slider=true, vals = {"[ OFF ]","Soft Depth","Deep Shadows","Extreme"}, data = {0.0,0.4,0.8,1.5}, def = 1, desc="Fake ambient occlusion (darken edges)." },
    { cat="Blur & Bloom", id = "clarity",     name = "Detail Clarity",idx= 1, slider=true, vals = {"[ OFF ]","Low","Medium","High","HDR"}, data = {0.0,0.2,0.5,0.8,1.2}, def = 1, desc="Local contrast boost." },
    { cat="Blur & Bloom", id = "anamorphic",  name = "Anamorphic Flares", idx = 1, slider=true, vals = {"[ OFF ]", "Subtle", "Cinematic", "JJ Abrams"}, data = {0.0, 0.5, 1.0, 2.0}, def=1, desc="Horizontal blue light streaks from bright highlights." },
    { cat="Blur & Bloom", id = "godrays",     name = "Godrays (Screen)", idx = 1, slider=true, vals = {"[ OFF ]", "Soft", "Divine", "Blinding"}, data = {0.0, 0.3, 0.6, 1.0}, def=1, desc="Radial light beams emanating from the top of the screen." },

    { cat="Film & Retro", id = "grain",       name = "Film Grain",  idx = 1, slider=true, vals = {"[ OFF ]","5%","10%","20%","40%","80%"}, data = {0.0,0.05,0.1,0.2,0.4,0.8}, def = 1, desc="Cinematic noise/static." },
    { cat="Film & Retro", id = "scanlines",   name = "Scanlines",   idx = 1, slider=true, vals = {"[ OFF ]","20%","40%","60%","80%","100%"}, data = {0.0,0.2,0.4,0.6,0.8,1.0}, def = 1, desc="CRT monitor horizontal lines." },
    { cat="Film & Retro", id = "crtGlow",     name = "CRT Phosphor",idx = 1, slider=true, vals = {"[ OFF ]", "Soft Bleed", "Arcade Tube", "Overblown"}, data = {0.0, 1.0, 2.0, 4.0}, def=1, desc="Adds a bright bleeding glow to intense colors." },
    { cat="Film & Retro", id = "letterbox",   name = "Letterbox",   idx = 1, vals = {"[ OFF ]","16:9","Cinematic","Ultra-Wide"}, data = {0.0,0.05,0.12,0.20}, def = 1, desc="Black cinematic bars." },
    { cat="Film & Retro", id = "halftone",    name = "Halftone Print",idx= 1, vals = {"[ OFF ]", "Fine Dots", "Medium Dots", "Coarse Dots"}, data = {0.0, 200.0, 100.0, 50.0}, def=1, desc="Renders the screen using a comic-book dot matrix." },
    { cat="Film & Retro", id = "infrared",    name = "Infrared Mode", idx=1, slider=true, vals = {"[ OFF ]", "Subtle Heat", "Thermal Vision", "Predator"}, data = {0.0, 0.4, 0.8, 1.5}, def=1, desc="Simulate thermal imaging." },
    { cat="Film & Retro", id = "pixelate",    name = "Pixelate",    idx=1, vals = {"[ OFF ]", "Mild", "Chunky", "Retro 8-bit"}, data = {0.0, 2.0, 4.0, 8.0}, def=1, desc="Lower the rendering resolution." },
    { cat="Film & Retro", id = "dither",      name = "Bayer Dither",idx= 1, slider=true, vals = {"[ OFF ]", "Anti-Banding", "Medium", "Heavy", "1-Bit Retro"}, data = {0.0, 0.03, 0.08, 0.20, 0.8}, def=1, desc="Ordered pixel dithering to eliminate color banding." },
    { cat="Film & Retro", id = "nvg",         name = "Night Vision", idx = 1, slider=true, vals = {"[ OFF ]", "Subtle", "Tactical", "Splinter Cell"}, data = {0.0, 0.4, 0.8, 1.0}, def=1, desc="Military green phosphor overlay." },
    { cat="Film & Retro", id = "glitch",      name = "Digital Glitch", idx = 1, slider=true, vals = {"[ OFF ]", "Light Tearing", "Corrupted", "Hacked"}, data = {0.0, 0.3, 0.6, 1.0}, def=1, desc="Random blocky horizontal video tearing (Datamoshing)." },
    { cat="Film & Retro", id = "mac1984",     name = "Macintosh 1984", idx = 1, vals = {"[ OFF ]", "[ ON ]"}, data = {0.0, 1.0}, def=1, desc="Ultra-strict 1-bit rendering (pure black and white)." },

    { cat="Layers & Blend", id = "maskColor",    name = "Color FX Target", idx = 1, vals = {"All", "Terrain Only", "Units Only", "Sky Only"}, data = {0.0, 1.0, 2.0, 3.0}, def=1, desc="Restrict color grading effects to a specific layer." },
    { cat="Layers & Blend", id = "maskBlur",     name = "Blur FX Target",  idx = 1, vals = {"All", "Terrain Only", "Units Only", "Sky Only"}, data = {0.0, 1.0, 2.0, 3.0}, def=1, desc="Restrict blur/bloom effects to a specific layer." },
    { cat="Layers & Blend", id = "maskFilm",     name = "Film FX Target",  idx = 1, vals = {"All", "Terrain Only", "Units Only", "Sky Only"}, data = {0.0, 1.0, 2.0, 3.0}, def=1, desc="Restrict film/retro effects to a specific layer." },
    { cat="Layers & Blend", id = "effectOrder",  name = "Effect Order",    idx = 1, vals = {"Standard", "Film First", "Blur First"}, data = {0.0, 1.0, 2.0}, def=1, desc="Change the order effects are applied in." },
}

--------------------------------------------------------------------------------
-- THEME & GUI VARIABLES (BAR Settings Style)
--------------------------------------------------------------------------------
local uiOpacity = tonumber(Spring.GetConfigFloat("ui_opacity", 0.66)) or 0.66
local COLOR_BG            = { 0.00, 0.00, 0.00, uiOpacity }
local COLOR_PANEL         = { 0.00, 0.00, 0.00, uiOpacity * 0.7 }
local COLOR_HEADER        = { 0.00, 0.00, 0.00, math.min(1.0, uiOpacity * 1.3) }
local COLOR_BORDER        = { 0.00, 0.00, 0.00, math.min(1.0, uiOpacity * 1.5) }
local COLOR_ACCENT        = { 0.00, 0.60, 1.00, 0.80 } 
local COLOR_BG            = { 0.05, 0.06, 0.08, uiOpacity * 0.75 } -- Deep tinted acrylic
local COLOR_PANEL         = { 0.02, 0.02, 0.03, uiOpacity * 0.40 } -- More transparent panels
local COLOR_HEADER        = { 0.08, 0.10, 0.14, uiOpacity * 0.95 } -- Frosted header
local COLOR_BORDER        = { 1.00, 1.00, 1.00, 0.15 }             -- Specular glass rim
local COLOR_ACCENT        = { 0.00, 0.75, 1.00, 0.80 } 
local COLOR_ACCENT_DIM    = { 0.00, 0.60, 1.00, 0.25 } 
local COLOR_HOVER         = { 1.00, 1.00, 1.00, 0.10 }
local COLOR_TEXT          = "\255\220\220\220"
local COLOR_TEXT_DIM      = "\255\150\150\150"
local COLOR_TEXT_ACCENT   = "\255\000\153\255" -- Text string equivalent of BAR Cyan

local hitboxes = {}
local scrollOffset = 0  -- scroll state for content area (in pixels, positive = scroll down)

local activeBlendLayer = 1  -- which layer the panel is editing

-- Gradient Scanning
local GRADIENT_DIR = "LuaUI/Images/gradients/"
local gradientFiles = {}

local function ScanGradients()
    gradientFiles = {}
    local pngs = VFS.DirList(GRADIENT_DIR, "*.png")
    local jpgs = VFS.DirList(GRADIENT_DIR, "*.jpg")
    local jpegs = VFS.DirList(GRADIENT_DIR, "*.jpeg")
    
    local allFiles = {}
    for _, f in ipairs(pngs) do allFiles[#allFiles+1] = f end
    for _, f in ipairs(jpgs) do allFiles[#allFiles+1] = f end
    for _, f in ipairs(jpegs) do allFiles[#allFiles+1] = f end

    for _, f in ipairs(allFiles) do
        gradientFiles[#gradientFiles+1] = f
    end
    table.sort(gradientFiles)
end
ScanGradients()

local MAX_BLEND_LAYERS = 4
local BLEND_MODE_NAMES = {"[ OFF ]", "Multiply", "Screen", "Overlay", "Soft Light", "Hard Light"}
local SHAPE_NAMES = {"Global", "Vignette", "Linear Grad", "Radial Grad", "Custom Tex"}
local blendLayers = {}
for i = 1, MAX_BLEND_LAYERS do
    blendLayers[i] = { mode=0, r=128, g=128, b=128, opacity=0.0, shape=0, gradIdx=0 }
end

--------------------------------------------------------------------------------
-- SKYBOX STATE
--------------------------------------------------------------------------------
local skyboxDir = "LuaUI/Images/skyboxes/"
local skyboxFiles = {}
local activeSkyboxIndex = 0 
local activeSkyboxTex = nil
local skyboxError = ""
local needsColorExtract = false
local needsLightingReset = false

--------------------------------------------------------------------------------
-- SHADER A: SKYBOX
--------------------------------------------------------------------------------
local skyVs = [[
#version 330
const vec2 vertices[3] = vec2[3](vec2(-1.0, -1.0), vec2(3.0, -1.0), vec2(-1.0, 3.0));
out vec2 uv;
void main() { 
    gl_Position = vec4(vertices[gl_VertexID], 0.99999, 1.0); 
    uv = vertices[gl_VertexID] * 0.5 + 0.5; 
}
]]

local skyFs = [[
#version 330
uniform sampler2D skyTex; uniform mat4 viewProjInv; uniform vec3 eyePos; 
uniform float skyboxMode; uniform float flipX; 
in vec2 uv; out vec4 fragColor;
const float PI = 3.14159265359; const float TWO_PI = 6.28318530718;

void main() {
    vec4 screenPos = vec4(uv * 2.0 - 1.0, 1.0, 1.0);
    vec3 rd = normalize((viewProjInv * screenPos).xyz / (viewProjInv * screenPos).w - eyePos);
    rd.x *= flipX; vec2 finalUV;
    
    if (skyboxMode > 1.5) { 
        vec3 a = abs(rd); float face; vec2 tileUV;
        if (a.x >= a.y && a.x >= a.z) { if (rd.x > 0.0) { tileUV = vec2(-rd.z, rd.y) / a.x; face = 0.0; } else { tileUV = vec2( rd.z, rd.y) / a.x; face = 1.0; } }
        else if (a.y >= a.x && a.y >= a.z) { if (rd.y > 0.0) { tileUV = vec2( rd.x,-rd.z) / a.y; face = 2.0; } else { tileUV = vec2( rd.x, rd.z) / a.y; face = 3.0; } }
        else { if (rd.z > 0.0) { tileUV = vec2( rd.x, rd.y) / a.z; face = 4.0; } else { tileUV = vec2(-rd.x, rd.y) / a.z; face = 5.0; } }
        tileUV = clamp(tileUV * 0.5 + 0.5, 0.002, 0.998); finalUV = vec2((tileUV.x + face) / 6.0, tileUV.y);
    } else if (skyboxMode > 0.5) { 
        vec3 a = abs(rd); vec2 tileUV; vec2 offset;
        if (a.x >= a.y && a.x >= a.z) { if (rd.x > 0.0) { tileUV = vec2(-rd.z, rd.y) / a.x; offset = vec2(2.0, 1.0); } else { tileUV = vec2( rd.z, rd.y) / a.x; offset = vec2(0.0, 1.0); } }
        else if (a.y >= a.x && a.y >= a.z) { if (rd.y > 0.0) { tileUV = vec2( rd.x,-rd.z) / a.y; offset = vec2(1.0, 2.0); } else { tileUV = vec2( rd.x, rd.z) / a.y; offset = vec2(1.0, 0.0); } }
        else { if (rd.z > 0.0) { tileUV = vec2( rd.x, rd.y) / a.z; offset = vec2(1.0, 1.0); } else { tileUV = vec2(-rd.x, rd.y) / a.z; offset = vec2(3.0, 1.0); } }
        tileUV = clamp(tileUV * 0.5 + 0.5, 0.002, 0.998); finalUV = (tileUV + offset) * vec2(0.25, 1.0 / 3.0);
    } else { 
        float lon = atan(rd.x, rd.z + 1e-6); float lat = asin(clamp(rd.y, -1.0, 1.0));
        finalUV = vec2(lon / TWO_PI + 0.5, lat / PI + 0.5);
    }
    fragColor = vec4(textureLod(skyTex, finalUV, 0.0).rgb, 1.0);
}
]]
local shSkybox

--------------------------------------------------------------------------------
-- SHADER B: POST PROCESSING
--------------------------------------------------------------------------------
local postVs = [[
#version 330
const vec2 vertices[3] = vec2[3](vec2(-1.0, -1.0), vec2(3.0, -1.0), vec2(-1.0, 3.0));
out vec2 uv;
void main() { 
    gl_Position = vec4(vertices[gl_VertexID], 0.0, 1.0); 
    uv = vertices[gl_VertexID] * 0.5 + 0.5; 
}
]]

local postFs = [[
#version 330
uniform sampler2D screenTex; uniform float time; uniform vec2 texelSize; 
uniform sampler2D mapDepthTex; uniform sampler2D modelDepthTex; uniform mat4 viewProjInv; uniform mat4 viewProj;

// Configs
uniform float brightness; uniform float contrast; uniform float saturation; uniform float temperature; uniform float gamma; uniform float lift;
uniform float vignette; uniform float chroma; uniform float distortion; uniform float edgeBlur; uniform float bloom; uniform float fakeGI; uniform float ssr;
uniform float grain; uniform float scanlines; uniform float posterize; uniform float lensDirt; uniform float letterbox;
uniform float sharpen; uniform float fauxAO; uniform float clarity; 
uniform float theme; uniform float vhs; uniform float depthFog;
uniform float biome;
uniform float infrared; uniform float pixelate; uniform float tonemap;
uniform float colorBlind; uniform float colorSplash; uniform float vibrance;
uniform float crtGlow; uniform float halftone; uniform float heatHaze;
uniform float tiltShift;
uniform float dither;

uniform float atmosPersp;

uniform float celShade; uniform float invert; uniform float neonOverdrive;
uniform float lensBulge; uniform float speedlines; uniform float frost;
uniform float anamorphic; uniform float godrays;
uniform float nvg; uniform float glitch; uniform float mac1984; uniform float fisheye;

// Layering System - 4 independent blend layers (Photoshop-style)
uniform float blendMode[4]; uniform vec3 blendColor[4]; uniform float blendOpacity[4];
uniform float maskColor; uniform float maskBlur; uniform float maskFilm;
uniform float effectOrder;

uniform float layerShape[4];
uniform sampler2D layerGradTex[4]; // Now supports 4 independent gradients!
uniform float layerHasGrad[4];

// Custom Ground
uniform sampler2D customGroundTex;
uniform sampler2D customGroundNormTex;
uniform sampler2D customGroundAOTex;
uniform sampler2D customGroundRoughTex;
uniform sampler2D customGroundDispTex;
uniform float useCustomGround;
uniform float hasGroundNorm;
uniform float hasGroundAO;
uniform float hasGroundRough;
uniform float hasGroundDisp;
uniform float groundTexScale;
uniform vec3 sunDir;
uniform float groundBlendMode;


uniform vec3 eyePos;
uniform float waterLevel;
uniform float waterTintMode;

in vec2 uv; out vec4 fragColor;

// ======================= BLEND MODE FUNCTIONS =======================
vec3 blendMultiply(vec3 base, vec3 blend) { return base * blend; }
vec3 blendScreen(vec3 base, vec3 blend) { return 1.0 - (1.0 - base) * (1.0 - blend); }
vec3 blendOverlay(vec3 base, vec3 blend) {
    return mix(2.0 * base * blend, 1.0 - 2.0 * (1.0 - base) * (1.0 - blend), step(0.5, base));
}
vec3 blendSoftLight(vec3 base, vec3 blend) {
    return mix(2.0*base*blend + base*base*(1.0 - 2.0*blend), sqrt(base)*(2.0*blend-1.0) + 2.0*base*(1.0-blend), step(0.5, blend));
}
vec3 blendHardLight(vec3 base, vec3 blend) { return blendOverlay(blend, base); }

vec3 applyBlend(vec3 col, float mode, vec3 bCol, float opacity, float shape, vec2 uv, int layerIdx) {
    if (mode < 0.5 || opacity < 0.01) return col;
    
    vec4 mask = vec4(1.0);
    if (shape > 0.5) {
        if (shape < 1.5) { // Vignette
            vec2 vuv = uv * (1.0 - uv.yx);
            float m = pow(vuv.x * vuv.y * 15.0, 0.5);
            mask = vec4(1.0 - m);
        } else if (shape < 2.5) { // Linear Grad
            mask = vec4(uv.y);
        } else if (shape < 3.5) { // Radial Grad
            float m = 1.0 - distance(uv, vec2(0.5)) * 2.0;
            mask = vec4(clamp(m, 0.0, 1.0));
        } else if (shape < 4.5) { // Custom Texture
            mask = texture(layerGradTex[layerIdx], uv);
        }
    }

    vec3 targetColor = bCol * mask.rgb;
    float finalAlpha = opacity * mask.a;
    if (shape < 4.5 && shape > 0.5 && shape != 4.0) {
        // Shapes 1-3 act as masks for the color
        finalAlpha = opacity * mask.r;
    }

    vec3 result = col;
    if (mode < 1.5)      result = blendMultiply(col, targetColor);
    else if (mode < 2.5) result = blendScreen(col, targetColor);
    else if (mode < 3.5) result = blendOverlay(col, targetColor);
    else if (mode < 4.5) result = blendSoftLight(col, targetColor);
    else                 result = blendHardLight(col, targetColor);
    
    return mix(col, result, finalAlpha);
}

// ======================= LAYER MASK HELPER =======================
float getLayerMask(float maskMode, float zMap, float zMod) {
    if (maskMode < 0.5) return 1.0;
    float zMin = min(zMap, zMod);
    if (maskMode < 1.5) return (zMap < 0.9999 && zMap < zMod) ? 1.0 : 0.0;
    if (maskMode < 2.5) return (zMod < zMap && zMin < 0.9999) ? 1.0 : 0.0;
    return (zMin >= 0.9999) ? 1.0 : 0.0;
}

// ======================= EFFECT BLOCKS =======================
vec3 runChromaBlock(vec3 col, vec2 uv) {
    if (chroma <= 0.0) return col;
    float dist = length(uv - 0.5);
    vec2 offset = (uv - 0.5) * chroma * dist;
    float r = texture(screenTex, uv - offset).r;
    float g = texture(screenTex, uv).g;
    float b = texture(screenTex, uv + offset).b;
    return vec3(r, g, b);
}

vec3 runColorBlock(vec3 col, vec3 wPos, float zFinal, float zMap, float zMod, vec2 uv) {
    vec3 res = col;
    if (wPos.y <= waterLevel && zFinal < 0.9999) {
        float depth = clamp((waterLevel - wPos.y) / 200.0, 0.0, 1.0);
        vec3 wTint = vec3(1.0);
        if (waterTintMode == 1.0) wTint = vec3(0.0, 0.2, 0.6);
        else if (waterTintMode == 2.0) wTint = vec3(0.2, 0.8, 0.1);
        else if (waterTintMode == 3.0) wTint = vec3(0.8, 0.0, 0.0);
        if (waterTintMode > 0.0) {
            res = mix(res, res * wTint * 2.5, depth * 0.95);
            res += wTint * depth * 0.15;
        }
    }
    res = res + lift * (vec3(1.0) - res);
    res = (res - 0.5) * contrast + 0.5;
    res *= brightness;
    res = max(res, 0.0); if (abs(gamma - 1.0) > 0.01) res = pow(res, vec3(1.0 / gamma));
    if (colorSplash > 0.0) {
        float l = dot(res, vec3(0.299, 0.587, 0.114));
        float f = 0.0;
        if (colorSplash == 1.0) f = smoothstep(0.1, 0.3, res.r - max(res.g, res.b));
        else if (colorSplash == 2.0) f = smoothstep(0.1, 0.3, res.b - max(res.r, res.g));
        else if (colorSplash == 3.0) f = smoothstep(0.1, 0.3, res.g - max(res.r, res.b));
        res = mix(vec3(l * 0.8), res, f);
    }
    float luma = dot(res, vec3(0.299, 0.587, 0.114));
    res = mix(vec3(luma), res, saturation);
    if (abs(vibrance - 1.0) > 0.01) {
        float mxC = max(res.r, max(res.g, res.b)), mnC = min(res.r, min(res.g, res.b));
        res = mix(res, mix(vec3(luma), res, 2.0), (1.0 - (mxC - mnC)) * (vibrance - 1.0));
    }
    res.r += temperature * 0.15 * luma; res.b -= temperature * 0.15 * luma;
    if (colorBlind > 0.0) {
        if (colorBlind == 1.0) res = mat3(0.567, 0.433, 0.0, 0.558, 0.442, 0.0, 0.0, 0.242, 0.758) * res;
        else if (colorBlind == 2.0) res = mat3(0.625, 0.375, 0.0, 0.7, 0.3, 0.0, 0.0, 0.3, 0.7) * res;
        else if (colorBlind == 3.0) res = mat3(0.95, 0.05, 0.0, 0.0, 0.433, 0.567, 0.0, 0.475, 0.525) * res;
    }
    if (theme == 1.0) { res = mix(res, vec3(0.1, 0.9, 0.2) * luma, 0.7); res = smoothstep(0.05, 0.9, res); } 
    else if (theme == 2.0) res = mix(res, vec3(0.9, 0.4, 0.1) * luma, 0.6);
    else if (theme == 3.0) { res = vec3(luma); res = smoothstep(0.1, 0.8, res); } 
    else if (theme == 4.0) { res = res * 1.15 + vec3(0.05, 0.02, 0.0); res = smoothstep(0.05, 0.95, res); }
    if (depthFog > 0.0) {
        vec3 fCol = vec3(0.6, 0.65, 0.7);
        if (theme == 2.0) fCol = vec3(0.8, 0.4, 0.2); else if (theme == 1.0) fCol = vec3(0.1, 0.4, 0.1); else if (theme == 3.0) fCol = vec3(0.2);
        res = mix(res, fCol, smoothstep(0.3, 1.0, uv.y) * depthFog);
    }
    if (biome > 0.0 && zMap < 0.9999 && zMap < zMod) {
        float bl = dot(res, vec3(0.299, 0.587, 0.114)); float sM = smoothstep(0.05, 0.25, bl);
        if (biome == 1.0) res = mix(res, vec3(smoothstep(0.0, 0.5, bl)), sM * 0.85);
        else if (biome == 2.0) res = mix(res, vec3(bl * 1.5, bl * 0.4, bl * 1.8), sM * 0.8);
        else if (biome == 3.0) res = mix(res, vec3(bl * 1.8, bl * 0.6, bl * 0.2), sM * 0.8);
    }
    
    if (useCustomGround > 0.0) {
        vec3 geoNormal = normalize(cross(dFdx(wPos), dFdy(wPos)));
        if (zMap < 0.9999 && zMap < zMod) {
            float dist = length(wPos - eyePos);
            vec3 blend = abs(geoNormal);
            blend = pow(blend, vec3(4.0));
            blend /= dot(blend, vec3(1.0)); 
            
            vec3 samplePos = wPos;
            
            if (hasGroundDisp > 0.5 && dist < 6000.0) {
                vec3 viewDir = normalize(wPos - eyePos);
                float numLayers = mix(mix(25.0, 8.0, abs(dot(geoNormal, viewDir))), 2.0, clamp(dist/4000.0, 0.0, 1.0));
                float layerDepth = 1.0 / numLayers;
                float currentLayerDepth = 0.0;
                
                float parallaxScale = 0.04 / groundTexScale; 
                parallaxScale *= mix(1.0, 0.0, clamp((dist - 4000.0) / 2000.0, 0.0, 1.0));
                
                vec3 deltaP = viewDir * (parallaxScale / max(-dot(viewDir, geoNormal), 0.05)) / numLayers;
                vec3 currentP = wPos;
                
                float dX = 0.0; float dY = 0.0; float dZ = 0.0;
                if (blend.x > 0.01) dX = texture(customGroundDispTex, currentP.zy * groundTexScale).r;
                if (blend.y > 0.01) dY = texture(customGroundDispTex, currentP.xz * groundTexScale).r;
                if (blend.z > 0.01) dZ = texture(customGroundDispTex, currentP.xy * groundTexScale).r;
                float currentHeight = 1.0 - (dX * blend.x + dY * blend.y + dZ * blend.z);

                for(int i = 0; i < 25; i++) {
                    if(float(i) >= numLayers || currentLayerDepth >= currentHeight) break;
                    currentP += deltaP;
                    currentLayerDepth += layerDepth;
                    
                    if (blend.x > 0.01) dX = texture(customGroundDispTex, currentP.zy * groundTexScale).r;
                    if (blend.y > 0.01) dY = texture(customGroundDispTex, currentP.xz * groundTexScale).r;
                    if (blend.z > 0.01) dZ = texture(customGroundDispTex, currentP.xy * groundTexScale).r;
                    currentHeight = 1.0 - (dX * blend.x + dY * blend.y + dZ * blend.z);
                }
                
                vec3 prevP = currentP - deltaP;
                float afterDepth  = currentLayerDepth - currentHeight;
                
                if (blend.x > 0.01) dX = texture(customGroundDispTex, prevP.zy * groundTexScale).r;
                if (blend.y > 0.01) dY = texture(customGroundDispTex, prevP.xz * groundTexScale).r;
                if (blend.z > 0.01) dZ = texture(customGroundDispTex, prevP.xy * groundTexScale).r;
                float beforeHeight = 1.0 - (dX * blend.x + dY * blend.y + dZ * blend.z);
                
                float beforeDepth = beforeHeight - (currentLayerDepth - layerDepth);
                float weight = afterDepth / (afterDepth + beforeDepth);
                samplePos = mix(currentP, prevP, weight);
            }
            
            vec3 colX = vec3(0.0); vec3 colY = vec3(0.0); vec3 colZ = vec3(0.0);
            if (blend.x > 0.01) colX = texture(customGroundTex, samplePos.zy * groundTexScale).rgb;
            if (blend.y > 0.01) colY = texture(customGroundTex, samplePos.xz * groundTexScale).rgb;
            if (blend.z > 0.01) colZ = texture(customGroundTex, samplePos.xy * groundTexScale).rgb;
            vec3 albedo = colX * blend.x + colY * blend.y + colZ * blend.z;

            float ao = 1.0;
            if (hasGroundAO > 0.5) {
                float aoX = 1.0; float aoY = 1.0; float aoZ = 1.0;
                if (blend.x > 0.01) aoX = texture(customGroundAOTex, samplePos.zy * groundTexScale).r;
                if (blend.y > 0.01) aoY = texture(customGroundAOTex, samplePos.xz * groundTexScale).r;
                if (blend.z > 0.01) aoZ = texture(customGroundAOTex, samplePos.xy * groundTexScale).r;
                ao = aoX * blend.x + aoY * blend.y + aoZ * blend.z;
            }
            
            float rough = 0.8;
            if (hasGroundRough > 0.5) {
                float rX = 0.8; float rY = 0.8; float rZ = 0.8;
                if (blend.x > 0.01) rX = texture(customGroundRoughTex, samplePos.zy * groundTexScale).r;
                if (blend.y > 0.01) rY = texture(customGroundRoughTex, samplePos.xz * groundTexScale).r;
                if (blend.z > 0.01) rZ = texture(customGroundRoughTex, samplePos.xy * groundTexScale).r;
                rough = rX * blend.x + rY * blend.y + rZ * blend.z;
            }

            float diffuseLight = 1.0;
            float specLight = 0.0;
            vec3 finalNormal = geoNormal;
            if (hasGroundNorm > 0.5) {
                vec3 nX = vec3(0.5, 0.5, 1.0);
                vec3 nY = vec3(0.5, 0.5, 1.0);
                vec3 nZ = vec3(0.5, 0.5, 1.0);
                if (blend.x > 0.01) nX = texture(customGroundNormTex, samplePos.zy * groundTexScale).rgb;
                if (blend.y > 0.01) nY = texture(customGroundNormTex, samplePos.xz * groundTexScale).rgb;
                if (blend.z > 0.01) nZ = texture(customGroundNormTex, samplePos.xy * groundTexScale).rgb;
                
                nX = nX * 2.0 - 1.0;
                nY = nY * 2.0 - 1.0;
                nZ = nZ * 2.0 - 1.0;
                
                vec3 texNormal = vec3(nX.z, nX.y, nX.x) * blend.x + vec3(nY.x, nY.z, nY.y) * blend.y + vec3(nZ.x, nZ.y, nZ.z) * blend.z;
                float normFade = mix(1.5, 0.2, clamp(dist/6000.0, 0.0, 1.0));
                finalNormal = normalize(geoNormal + texNormal * normFade);
            }
            
            diffuseLight = max(dot(finalNormal, sunDir), 0.0) * 0.7 + 0.3;
            
            vec3 viewDir = normalize(eyePos - wPos);
            vec3 halfDir = normalize(sunDir + viewDir);
            float specDot = max(dot(finalNormal, halfDir), 0.0);
            float shininess = mix(300.0, 10.0, rough); 
            specLight = pow(specDot, shininess) * (1.0 - rough) * 1.5;
            
            diffuseLight *= ao;
            albedo *= ao;
            vec3 finalColor = albedo * diffuseLight + vec3(1.0, 0.95, 0.8) * specLight;

            if (groundBlendMode < 0.5) {
                // SMART REPLACE: Overrides ground but preserves UI, lasers, and decals
                float origLuma = dot(res, vec3(0.299, 0.587, 0.114));
                
                // 1. Preserve deep shadows (craters, scorch marks, dark decals)
                float shadow = smoothstep(0.25, 0.0, origLuma);
                
                // 2. Preserve bright effects (explosions, white UI lines)
                float highlight = smoothstep(0.80, 0.95, origLuma);
                
                // 3. Preserve neon/saturated effects (team colored rings, building grids, lasers)
                float cMax = max(res.r, max(res.g, res.b));
                float cMin = min(res.r, min(res.g, res.b));
                float sat = smoothstep(0.15, 0.35, cMax - cMin);
                
                float preserveMask = max(highlight, sat);
                
                // Mix the new ground with original FX
                vec3 newGround = finalColor * (1.0 - shadow * 0.8);
                res = mix(newGround, res, preserveMask);
            } else {
                vec3 blendTex = finalColor;
                if (groundBlendMode < 1.5)      res = blendMultiply(res, blendTex);
                else if (groundBlendMode < 2.5) res = blendScreen(res, blendTex);
                else if (groundBlendMode < 3.5) res = blendOverlay(res, blendTex);
                else if (groundBlendMode < 4.5) res = blendSoftLight(res, blendTex);
            }
        }
    }

    if (tonemap == 1.0) res = res / (1.0 + res);
    else if (tonemap == 2.0) { float a=2.51, b=0.03, c=2.43, d=0.59, e=0.14; res = clamp((res*(a*res+b))/(res*(c*res+d)+e), 0.0, 1.0); }
    else if (tonemap == 3.0) { vec3 x = max(vec3(0.0), res - 0.004); res = (x*(6.2*x+0.5))/(x*(6.2*x+1.7)+0.06); }
    if (posterize > 0.0) res = floor(res * posterize + 0.5) / posterize;

    if (celShade > 0.0 && zFinal < 0.9999) {
        float d1 = texture(mapDepthTex, uv + vec2(texelSize.x, 0)).r;
        float d2 = texture(mapDepthTex, uv - vec2(texelSize.x, 0)).r;
        float d3 = texture(mapDepthTex, uv + vec2(0, texelSize.y)).r;
        float d4 = texture(mapDepthTex, uv - vec2(0, texelSize.y)).r;
        float edge = abs(zFinal - d1) + abs(zFinal - d2) + abs(zFinal - d3) + abs(zFinal - d4);
        res = mix(res, vec3(0.0), clamp(edge * 5000.0 * celShade, 0.0, 1.0));
    }
    if (invert > 0.0) res = mix(res, vec3(1.0) - res, invert);
    if (neonOverdrive > 0.0) { vec3 neonColor = res * res * 2.0; res = mix(res, neonColor + res * 0.5, neonOverdrive * smoothstep(0.2, 0.8, dot(res, vec3(0.333)))); }

    return mix(col, res, getLayerMask(maskColor, zMap, zMod));
}

vec3 runBlurBlock(vec3 col, vec2 dUv, vec2 cUv, float r2, float zMap, float zMod, vec3 wPos) {
    vec3 res = col;
    if (edgeBlur > 0.0) {
        float bStr = r2 * edgeBlur * 0.02;
        vec3 blurCol = (texture(screenTex, dUv + vec2(bStr, bStr)).rgb + texture(screenTex, dUv + vec2(-bStr, bStr)).rgb + texture(screenTex, dUv + vec2(bStr, -bStr)).rgb + texture(screenTex, dUv + vec2(-bStr, -bStr)).rgb) * 0.25;
        res = mix(res, blurCol, smoothstep(0.0, 0.4, r2 * edgeBlur * 5.0));
    }
    if (sharpen > 0.0 || fauxAO > 0.0 || clarity > 0.0) {
        vec3 n = texture(screenTex, dUv + vec2(0, texelSize.y)).rgb, s = texture(screenTex, dUv - vec2(0, texelSize.y)).rgb, e = texture(screenTex, dUv + vec2(texelSize.x, 0)).rgb, w = texture(screenTex, dUv - vec2(texelSize.x, 0)).rgb;
        if (sharpen > 0.0) res = res - ((n + s + e + w) * 0.25 - res) * sharpen * 2.0;
        if (fauxAO > 0.0 || clarity > 0.0) {
            vec3 blur3 = (texture(screenTex, dUv + texelSize*2.0).rgb + texture(screenTex, dUv - texelSize*2.0).rgb + texture(screenTex, dUv + vec2(-texelSize.x, texelSize.y)*2.0).rgb + texture(screenTex, dUv + vec2(texelSize.x, -texelSize.y)*2.0).rgb) * 0.25;
            if (fauxAO > 0.0) res -= clamp(dot(blur3, vec3(0.333)) - dot(res, vec3(0.333)), 0.0, 1.0) * fauxAO * 1.5;
            if (clarity > 0.0) res += (res - blur3) * clarity * 0.5;
        }
    }
    if (bloom > 0.0) {
        vec3 bAccum = vec3(0.0); float radius = 0.02 * bloom;
        for (float x = -2.0; x <= 2.0; x++) for (float y = -2.0; y <= 2.0; y++) bAccum += texture(screenTex, dUv + vec2(x,y)*radius).rgb;
        res += max(vec3(0.0), bAccum / 25.0 - 0.5) * bloom;
    }
    if (fakeGI > 0.0) {
        vec3 giAccum = vec3(0.0); float radius = 0.06 * fakeGI, gA = 2.3999632, tW = 0.0;
        for(float i=1.0; i<=16.0; i++){
            float r = sqrt(i / 16.0) * radius; float theta = i * gA;
            vec2 oUv = dUv + vec2(cos(theta), sin(theta) * (texelSize.x / texelSize.y)) * r;
            vec3 sC = texture(screenTex, clamp(oUv, 0.0, 1.0)).rgb;
            float w = smoothstep(0.7, 1.0, dot(sC, vec3(0.333))) * (1.0 - r/radius);
            giAccum += sC * w; tW += w;
        }
        if(tW > 0.0) res += (giAccum / 16.0) * 1.5 * fakeGI;
    }
    if (tiltShift > 0.0) {
        float bA = smoothstep(0.15, 0.45, abs(cUv.y)) * tiltShift;
        if (bA > 0.0) {
            vec3 tsAccum = vec3(0.0); float rad = 0.01 * bA;
            for(float i=0.0; i<16.0; i++) { float r = sqrt((i + 0.5) / 16.0) * rad; float theta = i * 2.3999632; tsAccum += texture(screenTex, dUv + vec2(cos(theta), sin(theta) * (texelSize.y / texelSize.x)) * r).rgb; }
            res = mix(res, tsAccum / 16.0, clamp(bA * 1.5, 0.0, 1.0));
        }
    }
    if (atmosPersp > 0.0 && min(zMap, zMod) < 1.0) {
        res = mix(res, vec3(0.5, 0.7, 0.9), clamp(length(wPos - eyePos) / 20000.0 * atmosPersp, 0.0, 1.0));
    }
    if (anamorphic > 0.0) {
        vec3 aAccum = vec3(0.0); float aStep = texelSize.x * 4.0;
        for(float i = -5.0; i <= 5.0; i++) {
            vec3 sC = texture(screenTex, clamp(dUv + vec2(i * aStep, 0.0), 0.0, 1.0)).rgb;
            aAccum += sC * smoothstep(0.8, 1.0, dot(sC, vec3(0.333)));
        }
        res += (aAccum / 11.0) * vec3(0.2, 0.5, 1.0) * anamorphic * 1.5;
    }
    if (godrays > 0.0) {
        vec2 deltaCoord = (dUv - vec2(0.5, 1.0)) * (1.0 / 12.0); vec2 rayUv = dUv; vec3 rayAccum = vec3(0.0); float decay = 1.0;
        for(int i=0; i < 12; i++) {
            rayUv -= deltaCoord;
            vec3 rC = texture(screenTex, clamp(rayUv, 0.0, 1.0)).rgb;
            rayAccum += rC * decay * smoothstep(0.7, 1.0, dot(rC, vec3(0.333))); decay *= 0.85;
        }
        res += (rayAccum / 12.0) * godrays * vec3(1.0, 0.9, 0.7);
    }
    return mix(col, res, getLayerMask(maskBlur, zMap, zMod));
}

vec3 runFilmBlock(vec3 col, vec2 uv, vec2 dUv, vec2 cUv, float zMap, float zMod) {
    vec3 res = col;
    if (crtGlow > 0.0) {
        vec3 glowCol = (texture(screenTex, dUv + vec2(0.004, 0.0)).rgb + texture(screenTex, dUv - vec2(0.004, 0.0)).rgb + texture(screenTex, dUv + vec2(0.0, 0.004)).rgb + texture(screenTex, dUv - vec2(0.0, 0.004)).rgb) * 0.25;
        res += glowCol * smoothstep(0.4, 0.9, dot(glowCol, vec3(0.333))) * crtGlow * 0.5;
    }
    if (lensDirt > 0.0) res += res * (smoothstep(0.95, 1.0, fract(sin(dot(dUv * 5.0, vec2(12.9898, 78.233))) * 43758.5453)) + smoothstep(0.6, 1.0, fract(sin(dot(dUv * 2.0, vec2(39.346, 11.135))) * 43758.5453)) * 0.3) * lensDirt;
    float vig = smoothstep(1.5, 0.5 - vignette * 0.4, length(cUv) * (1.0 + vignette));
    if (vhs > 0.0) vig *= smoothstep(1.5, 0.2, length(cUv) * 1.2); 
    res *= mix(1.0, vig, step(0.01, vignette + vhs));
    if (scanlines > 0.0 || vhs > 0.0) res -= sin(dUv.y * 1200.0) * 0.04 * (scanlines > 0.0 ? scanlines : vhs * 0.3);
    if (grain > 0.0) {
        vec2 pxCd = mod(dUv / texelSize, 512.0); float fT = mod(floor(time * 24.0), 100.0);
        float n1 = fract(sin(dot(pxCd + fT * 17.0, vec2(12.9898, 78.233))) * 43758.5453);
        float n2 = fract(sin(dot(pxCd - fT * 11.0, vec2(39.346, 11.135))) * 43758.5453);
        res += ((n1 + n2) * 0.5 - 0.5) * grain * (0.2 + 0.8 * (1.0 - abs(dot(res, vec3(0.333)) - 0.5) * 2.0));
    }
    if (halftone > 0.0) {
        vec2 htUv = uv * vec2(texelSize.y / texelSize.x, 1.0) * halftone; float radius = dot(res, vec3(0.333)) * 0.7;
        res *= smoothstep(radius, radius - 0.1, length(htUv - floor(htUv) - 0.5));
    }
    if (infrared > 0.0) {
        float il = dot(res, vec3(0.3, 0.5, 0.2));
        vec3 hC = mix(vec3(0.1, 0.0, 0.3), vec3(smoothstep(0.1, 0.8, il), smoothstep(0.4, 0.9, il), smoothstep(0.7, 1.0, il)), smoothstep(0.0, 0.3, il));
        res = mix(res, hC * 1.5, infrared * 0.66);
    }
    if (nvg > 0.0) {
        float nLuma = dot(res, vec3(0.333));
        vec3 nvgCol = vec3(0.1, 0.95, 0.2) * nLuma * 1.5;
        res = mix(res, nvgCol + sin(dUv.y * 800.0 - time * 10.0) * 0.1, nvg);
    }
    if (speedlines > 0.0) {
        float slNoise = fract(sin(floor(atan(cUv.y, cUv.x) * 40.0) * 12.9898 + floor(time * 20.0)) * 43758.5453);
        res += vec3(1.0) * smoothstep(0.2, 0.5, length(cUv)) * step(0.9, slNoise) * speedlines;
    }
    if (frost > 0.0) {
        float fNoise = fract(sin(dot(floor(uv * 600.0), vec2(12.9898, 78.233))) * 43758.5453);
        res = mix(res, vec3(0.8, 0.9, 1.0), smoothstep(0.3, 0.7, length(cUv)) * fNoise * frost * 0.5);
    }
    if (mac1984 > 0.0) {
        float mLuma = dot(res, vec3(0.299, 0.587, 0.114));
        mLuma = clamp((mLuma - 0.1) * 1.2, 0.0, 1.0);
        float mBayer[16] = float[](
            0.0/16.0, 8.0/16.0, 2.0/16.0, 10.0/16.0,
            12.0/16.0, 4.0/16.0, 14.0/16.0, 6.0/16.0,
            3.0/16.0, 11.0/16.0, 1.0/16.0, 9.0/16.0,
            15.0/16.0, 7.0/16.0, 13.0/16.0, 5.0/16.0
        );
        int mx = int(mod(floor(dUv.x / texelSize.x), 4.0));
        int my = int(mod(floor(dUv.y / texelSize.y), 4.0));
        res = vec3(step(mBayer[mx + my * 4], mLuma));
    }

    return mix(col, res, getLayerMask(maskFilm, zMap, zMod));
}

float ssr_hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float ssr_noise(vec2 p) {
    vec2 i = floor(p), f = fract(p), u = f*f*(3.0-2.0*f);
    return mix(mix(ssr_hash(i), ssr_hash(i+vec2(1.0,0.0)), u.x),
               mix(ssr_hash(i+vec2(0.0,1.0)), ssr_hash(i+vec2(1.0,1.0)), u.x), u.y);
}
float ssr_fbm(vec2 p) {
    float f = 0.0, amp = 0.5;
    for(int i=0; i<3; i++) { f += amp * ssr_noise(p); p *= 2.0; amp *= 0.5; }
    return f;
}

void main() {
    float zMap = texture(mapDepthTex, uv).r;
    float zMod = texture(modelDepthTex, uv).r;
    float zFinal = min(zMap, zMod);
    vec4 wPos4 = viewProjInv * vec4(uv * 2.0 - 1.0, zFinal, 1.0);
    vec3 wPos = wPos4.xyz / wPos4.w;

    vec2 cUv = uv - 0.5; float r2 = dot(cUv, cUv);
    vec2 dUv = uv;
    
    if (pixelate > 0.0) {
        vec2 res = vec2(1.0 / texelSize.x, 1.0 / texelSize.y) / pixelate;
        dUv = floor(dUv * res) / res; cUv = dUv - 0.5; r2 = dot(cUv, cUv);
    }
    if (glitch > 0.0) {
        float gTrig = fract(sin(floor(uv.y * 24.0) * 12.9898 + floor(time * 8.0)) * 43758.5453);
        if (gTrig > 0.95) dUv.x += (fract(sin(time * 15.0) * 43758.5453) - 0.5) * 0.1 * glitch;
    }
    if (lensBulge > 0.0) {
        vec2 dc = dUv - 0.5;
        dUv += dc * dot(dc, dc) * lensBulge * 0.5;
    }
    if (fisheye > 0.0) {
        float k = fisheye * -0.6;
        float scale = 1.0 + k * 0.25;
        dUv = 0.5 + cUv * ((1.0 + k * r2) / scale);
        cUv = dUv - 0.5; 
        r2 = dot(cUv, cUv);
    }
    if (vhs > 0.0) {
        dUv.x += (sin(uv.y * 15.0 + time * 5.0) * 0.002 + sin(uv.y * 4.0 - time * 2.0) * 0.004) * vhs;
        dUv.x += smoothstep(0.95, 1.0, fract(uv.y - time * 0.2)) * 0.01 * vhs;
    }
    if (heatHaze > 0.0) {
        float hStr = clamp((500.0 - wPos.y)/500.0, 0.0, 1.0);
        dUv.y += sin(dUv.x * 200.0 + time * 10.0) * cos(dUv.y * 150.0 - time * 8.0) * 0.002 * heatHaze * hStr * zFinal;
    }
    cUv = dUv - 0.5; r2 = dot(cUv, cUv);
    dUv = dUv + cUv * (r2 * distortion);
    if (dUv.x < 0.0 || dUv.x > 1.0 || dUv.y < 0.0 || dUv.y > 1.0) { fragColor = vec4(0.0, 0.0, 0.0, 1.0); return; }

    vec3 col = texture(screenTex, dUv).rgb;
    col = runChromaBlock(col, dUv);

    if (ssr > 0.0 && zMap < 0.9999 && zMap < zMod) {
        float puddleNoise = ssr_fbm(wPos.xz * 0.015);
        float pMin = 1.0 - ssr;
        float puddle = smoothstep(pMin, pMin + 0.2, puddleNoise);
        if (puddle > 0.01) {
            col *= mix(1.0, 0.4, puddle); 
            
            float rx = ssr_fbm(wPos.xz * 1.5 - vec2(time * 1.5, 0.0));
            float rz = ssr_fbm(wPos.xz * 1.5 + vec2(0.0, time * 1.2));
            vec3 pNormal = normalize(vec3((rx - 0.5) * 0.03, 1.0, (rz - 0.5) * 0.03));
            
            vec3 rd = normalize(wPos - eyePos);
            vec3 R = normalize(reflect(rd, pNormal));
            vec3 marchPos = wPos + R * 2.0;
            float stepSize = 4.0;
            bool hit = false;
            vec3 reflCol = vec3(0.0);
            
            for(int i = 0; i < 25; i++) {
                marchPos += R * stepSize;
                vec4 clip = viewProj * vec4(marchPos, 1.0);
                if(clip.w < 0.0) break;
                
                vec2 sampleUV = (clip.xy / clip.w) * 0.5 + 0.5;
                if(sampleUV.x < 0.0 || sampleUV.x > 1.0 || sampleUV.y < 0.0 || sampleUV.y > 1.0) break;
                
                float zBuff = texture(mapDepthTex, sampleUV).r;
                if (zBuff < 0.9999) {
                    vec4 wBuff4 = viewProjInv * vec4(sampleUV * 2.0 - 1.0, zBuff, 1.0);
                    vec3 wBuff = wBuff4.xyz / wBuff4.w;
                    if (marchPos.y < wBuff.y && wBuff.y - marchPos.y < 35.0) {
                        reflCol = texture(screenTex, sampleUV).rgb;
                        hit = true; break;
                    }
                }
                stepSize *= 1.15; 
            }
            if (!hit) reflCol = mix(vec3(0.05, 0.1, 0.15), vec3(0.4, 0.6, 0.8), clamp(R.y, 0.0, 1.0));
            
            float fresnel = pow(1.0 - max(dot(vec3(0.0, 1.0, 0.0), -rd), 0.0), 3.0);
            float reflectStrength = mix(0.15, 0.95, fresnel) * puddle;
            col = mix(col, reflCol, reflectStrength);
        }
    }

    if (effectOrder < 0.5) {
        col = runColorBlock(col, wPos, zFinal, zMap, zMod, uv);
        col = runBlurBlock(col, dUv, cUv, r2, zMap, zMod, wPos);
        col = runFilmBlock(col, uv, dUv, cUv, zMap, zMod);
    } else if (effectOrder < 1.5) {
        col = runFilmBlock(col, uv, dUv, cUv, zMap, zMod);
        col = runColorBlock(col, wPos, zFinal, zMap, zMod, uv);
        col = runBlurBlock(col, dUv, cUv, r2, zMap, zMod, wPos);
    } else {
        col = runBlurBlock(col, dUv, cUv, r2, zMap, zMod, wPos);
        col = runFilmBlock(col, uv, dUv, cUv, zMap, zMod);
        col = runColorBlock(col, wPos, zFinal, zMap, zMod, uv);
    }

    // Apply all 4 blend layers bottom-to-top (Photoshop-style stack)
    for (int li = 0; li < 4; li++) {
        col = applyBlend(col, blendMode[li], blendColor[li], blendOpacity[li], layerShape[li], uv, li);
    }

    if (letterbox > 0.0) { if (uv.y < letterbox || uv.y > 1.0 - letterbox) col = vec3(0.0); }
    
    if (dither > 0.0) {
        const float bayer[16] = float[16](
            0.0/16.0, 8.0/16.0, 2.0/16.0, 10.0/16.0,
            12.0/16.0, 4.0/16.0, 14.0/16.0, 6.0/16.0,
            3.0/16.0, 11.0/16.0, 1.0/16.0, 9.0/16.0,
            15.0/16.0, 7.0/16.0, 13.0/16.0, 5.0/16.0
        );
        int dx = int(mod(floor(dUv.x / texelSize.x), 4.0));
        int dy = int(mod(floor(dUv.y / texelSize.y), 4.0));
        float ditherValue = bayer[dx + dy * 4] - 0.5;
        
        if (dither > 0.5) {
            // Deep color crush for the 1-bit retro look
            vec3 steps = vec3(3.0);
            col = floor(col * steps + ditherValue * 1.5) / steps;
        } else {
            // Smooth noise blending to eliminate banding in shadows
            col += ditherValue * dither;
        }
    }

    fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}

]]
local shPost, shGrass, fullTexQuad, screenCopyTex

--------------------------------------------------------------------------------
-- SHADER C: LIGHTWEIGHT 3D GRASS
--------------------------------------------------------------------------------
local grassVs = [[
#version 330
const vec2 vertices[3] = vec2[3](vec2(-1.0, -1.0), vec2(3.0, -1.0), vec2(-1.0, 3.0));
out vec2 uv;
void main() { 
    gl_Position = vec4(vertices[gl_VertexID], 0.0, 1.0); 
    uv = vertices[gl_VertexID] * 0.5 + 0.5; 
}
]]

local grassFs = [[
#version 330
uniform sampler2D mapDepthTex;   
uniform mat4 viewProjInv;
uniform mat4 viewProj;
uniform float time;
uniform vec3 eyePos;
uniform float grassType;

uniform int unitBendCount;
uniform vec4 unitBendPositions[64];

in vec2 uv;
out vec4 fragColor;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
    vec2 i = floor(p); vec2 f = fract(p); vec2 u = f*f*(3.0-2.0*f);
    return mix(mix(hash(i+vec2(0.0,0.0)), hash(i+vec2(1.0,0.0)), u.x), mix(hash(i+vec2(0.0,1.0)), hash(i+vec2(1.0,1.0)), u.x), u.y);
}
float fbm(vec2 p) {
    float f = 0.0, amp = 0.5;
    for(int i=0; i<3; i++) { f += amp * noise(p); p *= 2.0; amp *= 0.5; }
    return f;
}

void main() {
    float zMap = texture(mapDepthTex, uv).r;
    if (zMap >= 0.9999 || grassType < 0.5) discard;

    vec4 screenPos = vec4(uv * 2.0 - 1.0, 1.0, 1.0);
    vec3 rd = normalize((viewProjInv * screenPos).xyz / (viewProjInv * screenPos).w - eyePos);
    vec4 wPos4 = viewProjInv * vec4(uv * 2.0 - 1.0, zMap, 1.0);
    vec3 wPos = wPos4.xyz / wPos4.w;

    if (rd.y > -0.005) discard;

    vec3 colDark = vec3(0.05, 0.20, 0.05); vec3 colLight = vec3(0.30, 0.70, 0.20);
    float gHeight = 12.0; float gThick = 0.5;
    
    if (grassType == 2.0) { colDark = vec3(0.35, 0.15, 0.05); colLight = vec3(0.95, 0.75, 0.15); gHeight = 18.0; gThick = 0.6; }
    else if (grassType == 3.0) { colDark = vec3(0.02, 0.10, 0.15); colLight = vec3(0.20, 0.80, 0.50); gHeight = 22.0; gThick = 0.4; }
    else if (grassType == 4.0) { colDark = vec3(0.10, 0.05, 0.02); colLight = vec3(0.40, 0.15, 0.05); gHeight = 10.0; gThick = 0.3; }

    float distInGrass = (gHeight * 1.3) / abs(rd.y);
    distInGrass = min(distInGrass, 300.0);
    
    float dt = distInGrass / 12.0; // Ultra-lightweight 12 iterations
    vec3 p = wPos - rd * distInGrass;
    p += rd * (hash(uv * 100.0) * dt); // Dither to hide banding

    bool hit = false; vec3 hitP; float hitRatio = 0.0;
    
    for(int i = 0; i < 12; i++) {
        float localY = p.y - wPos.y;
        if (localY > 0.0 && localY < gHeight * 1.3) {
            float clump = noise(p.xz * 0.04);
            if (clump > 0.35) {
                float varHeight = gHeight * (0.5 + 0.8 * clump); // Variation in height
                
                // UNIT BENDING LOGIC
                float bend = 0.0;
                vec2 bendDir = vec2(0.0);
                for(int j = 0; j < unitBendCount; j++) {
                    vec4 ubp = unitBendPositions[j];
                    vec2 diff = p.xz - ubp.xy;
                    float d2 = dot(diff, diff);
                    float r2 = ubp.z * ubp.z;
                    if(d2 < r2) {
                        float f = 1.0 - (d2 / r2);
                        bend += f;
                        bendDir += normalize(diff) * f;
                    }
                }
                varHeight *= max(0.1, 1.0 - bend); // Flatten grass under units

                if (localY < varHeight) {
                    vec2 wind = vec2(sin(p.x*0.05 + time*2.0), cos(p.z*0.05 + time*1.5)) * (localY * 0.06);
                    wind += bendDir * localY * 0.15; // Push grass away from units
                    float n = noise((p.xz + wind) * 0.8); // Faster 1-octave noise for stalks
                    float hRatio = localY / varHeight;
                    float varThick = gThick * (0.6 + 0.6 * clump); // Variation in thickness
                    if (n - hRatio * varThick > 0.25) { hit = true; hitP = p; hitRatio = hRatio; break; }
                }
            }
        }
        p += rd * dt;
    }

    if (hit) {
        vec3 finalCol = mix(colDark, colLight, hitRatio);
        finalCol *= mix(0.3, 1.1, hitRatio); 
        float fog = 1.0 - exp(-max(length(hitP - eyePos) - 500.0, 0.0) * 0.0002);
        fragColor = vec4(mix(finalCol, vec3(0.5, 0.6, 0.7), fog), 1.0);
        vec4 clipPos = viewProj * vec4(hitP, 1.0);
        gl_FragDepth = (clipPos.z / clipPos.w) * 0.5 + 0.5; // Inject exact 3D depth
    } else {
        discard;
    }
}
]]

--------------------------------------------------------------------------------
-- INITIALIZATION & HELPERS
--------------------------------------------------------------------------------
local function ScanForSkyboxes()
    skyboxFiles = {}
    for _, ext in ipairs({"*.jpg", "*.png", "*.dds"}) do
        for _, f in ipairs(VFS.DirList(skyboxDir, ext)) do table.insert(skyboxFiles, f) end
    end
end

local function LoadSkyboxTexture(index)
    skyboxError = ""
    activeSkyboxTex = nil
    if index == 0 then activeSkyboxIndex = 0; return end
    if index < 1 or index > #skyboxFiles then return end
    
    activeSkyboxTex = skyboxFiles[index]
    activeSkyboxIndex = index
    needsColorExtract = true
end

local function ScanForGroundTex()
    groundFiles = {}
    for _, ext in ipairs({"*.jpg", "*.png", "*.dds"}) do
        for _, f in ipairs(VFS.DirList(groundDir, ext)) do
            local l = f:lower()
            if not (l:match("_norm") or l:match("normal") or l:match("_ao") or l:match("ambientocclusion") or l:match("_rough") or l:match("roughness") or l:match("_disp") or l:match("displacement") or l:match("_height") or l:match("height")) then
                table.insert(groundFiles, f)
            end
        end
    end
end

local function FindPBRMap(base, suffixes)
    for _, suf in ipairs(suffixes) do
        for _, ext in ipairs({"png", "jpg", "dds", "jpeg", "tga"}) do
            local testPath = base .. suf .. "." .. ext
            if VFS.FileExists(testPath) then return testPath end
        end
    end
    return nil
end

local function LoadGroundTex(index)
    activeGroundTex = nil
    activeGroundNormTex = nil
    activeGroundAOTex = nil
    activeGroundRoughTex = nil
    activeGroundDispTex = nil
    
    if index == 0 then activeGroundIndex = 0; return end
    if index < 1 or index > #groundFiles then return end
    
    local f = groundFiles[index]
    activeGroundTex = f
    
    local baseName = f:match("(.+)%.[^%.]+$")
    if baseName then
        local cleanBase = baseName:gsub("_[dD]iffuse$", ""):gsub("_[aA]lbedo$", ""):gsub("_[cC]olor$", ""):gsub("Diffuse$", ""):gsub("Albedo$", ""):gsub("Color$", "")
        
        activeGroundNormTex  = FindPBRMap(cleanBase, {"_norm", "_normal", "_Normal", "_Normal_GL", "_gl", "Normal"})
        activeGroundAOTex    = FindPBRMap(cleanBase, {"_ao", "_AO", "_ambientocclusion", "_AmbientOcclusion", "AO"})
        activeGroundRoughTex = FindPBRMap(cleanBase, {"_rough", "_roughness", "_Roughness", "Roughness"})
        activeGroundDispTex  = FindPBRMap(cleanBase, {"_disp", "_displacement", "_Height", "_height", "Displacement", "Height"})
    end
    activeGroundIndex = index
end

local function ExtractAdaptiveColor()
    if not avgTex or not activeSkyboxTex then return end
    gl.RenderToTexture(avgTex, function()
        gl.MatrixMode(GL.PROJECTION); gl.PushMatrix(); gl.LoadIdentity()
        gl.MatrixMode(GL.MODELVIEW); gl.PushMatrix(); gl.LoadIdentity()
        gl.Color(1, 1, 1, 1); gl.Texture(0, activeSkyboxTex); gl.TexRect(-1, -1, 1, 1, 0, 0, 1, 1); gl.Texture(0, false)
        local px = gl.ReadPixels(0, 0, 4, 4)
        if type(px) == "table" and #px >= 64 then
            local sumR, sumG, sumB, validPx = 0, 0, 0, 0
            for i = 1, 16 do
                local r, g, b = px[(i-1)*4 + 1], px[(i-1)*4 + 2], px[(i-1)*4 + 3]
                if (r + g + b) > 0.05 then sumR = sumR + r; sumG = sumG + g; sumB = sumB + b; validPx = validPx + 1 end
            end
            if validPx == 0 then validPx = 1 end
            local avgR, avgG, avgB = sumR/validPx, sumG/validPx, sumB/validPx
            local maxV = math.max(avgR, math.max(avgG, avgB))
            if maxV > 0.01 then avgR = avgR / maxV; avgG = avgG / maxV; avgB = avgB / maxV else avgR, avgG, avgB = 1, 1, 1 end
            skyboxAvgColor = { avgR * 0.8 + 0.2, avgG * 0.8 + 0.2, avgB * 0.8 + 0.2 }
        end
        gl.MatrixMode(GL.PROJECTION); gl.PopMatrix(); gl.MatrixMode(GL.MODELVIEW); gl.PopMatrix()
    end)
end

function widget:Initialize()
    if not gl.CreateShader then return end
    
    WG['extrasettings'] = {
        isvisible = function() return isUIOpen and not isGUIHidden end,
        toggle = function(state)
            if state == nil then
                isUIOpen = not isUIOpen
            else
                isUIOpen = state
            end
            if isUIOpen then isGUIHidden = false end
        end
    }
    
    widget:ViewResize()
    ScanForSkyboxes()
    ScanForGroundTex()
    
    if Spring.SetSunManualControl then Spring.SetSunManualControl(true) end
    local ar, ag, ab = gl.GetSun("ambient"); local dr, dg, db = gl.GetSun("diffuse"); local sr, sg, sb = gl.GetSun("specular")
    origSunDir = {gl.GetSun("pos")}
    origLighting = { groundAmbientColor={ar,ag,ab}, groundDiffuseColor={dr,dg,db}, groundSpecularColor={sr,sg,sb}, unitAmbientColor={ar,ag,ab}, unitDiffuseColor={dr,dg,db}, unitSpecularColor={sr,sg,sb} }

    avgTex = gl.CreateTexture(4, 4, { fbo = true, min_filter = GL.LINEAR, mag_filter = GL.LINEAR, wrap_s = GL.CLAMP_TO_EDGE, wrap_t = GL.CLAMP_TO_EDGE })
    shSkybox = gl.LuaShader({ vertex = skyVs, fragment = skyFs, uniformInt = { skyTex = 0 } }, "SkyboxUnified")
    shPost   = gl.LuaShader({ vertex = postVs, fragment = postFs, uniformInt = { screenTex = 0, mapDepthTex = 1, modelDepthTex = 2, ["layerGradTex[0]"] = 3, ["layerGradTex[1]"] = 4, ["layerGradTex[2]"] = 5, ["layerGradTex[3]"] = 6, customGroundTex = 7, customGroundNormTex = 8, customGroundAOTex = 9, customGroundRoughTex = 10, customGroundDispTex = 11 } }, "PostFXUnified")
    shGrass  = gl.LuaShader({ vertex = grassVs, fragment = grassFs, uniformInt = { mapDepthTex = 0 } }, "GrassUnified")

    if not shSkybox:Initialize() or not shPost:Initialize() or not shGrass:Initialize() then widgetHandler:RemoveWidget(self) end
    if gl.GetVAO then fullTexQuad = gl.GetVAO() end
end

--------------------------------------------------------------------------------
-- ENVIRONMENT LOGIC (Lighting, FOV)
--------------------------------------------------------------------------------
local lastEnvState = { shadow = 1, edge = 1, wasFovModified = false }

function widget:Update()
    local edgeOpt = cfgEnv[3].idx
    if edgeOpt ~= lastEnvState.edge then
        Spring.SendCommands("mapborder " .. (edgeOpt == 1 and "1" or "0"))
        lastEnvState.edge = edgeOpt
    end

    local fovOpt = cfgEnv[4].idx
    if fovOpt > 1 then
        local cx, cy, cz = Spring.GetCameraPosition()
        local cs = Spring.GetCameraState()
        if cy and cs and Spring.SetCameraState then
            local targetFov = 45.0 + (cy / 2000.0) * (15.0 * cfgEnv[4].data[fovOpt])
            targetFov = math.min(120.0, math.max(30.0, targetFov))
            if math.abs((cs.fov or 45.0) - targetFov) > 0.2 then
                cs.fov = targetFov
                Spring.SetCameraState(cs)
                lastEnvState.wasFovModified = true
            end
        end
    elseif lastEnvState.wasFovModified then
        local cs = Spring.GetCameraState()
        if cs and cs.fov and Spring.SetCameraState then
            cs.fov = 45.0
            Spring.SetCameraState(cs)
            lastEnvState.wasFovModified = false
        end
    end

    -- Sync with BAR's built-in Bloom Shader Deferred widget
    if WG and WG['bloomdeferred'] then
        -- Find the bloomQuality and bloomUnitStr entries by ID
        for _, opt in ipairs(cfgPostFX) do
            if opt.id == "bloomQuality" then
                local q = opt.data[opt.idx]
                if q > 0 then
                    WG['bloomdeferred'].setPreset(math.max(1, math.min(3, math.floor(q))))
                end
            elseif opt.id == "bloomUnitStr" then
                WG['bloomdeferred'].setBrightness(opt.data[opt.idx])
            end
        end
    end
end

function widget:GameFrame(n)
    if n % 2 == 0 then
        local grassType = 0
        for _, opt in ipairs(cfgEnv) do
            if opt.id == "grass" then grassType = opt.data[opt.idx]; break end
        end
        if grassType > 0.0 then
            scanUnitPositions()
        end
    end

    if n % 3 ~= 0 then return end
    
    local optAdapt = cfgSkybox[3].data[cfgSkybox[3].idx]
    local optDay = cfgSkybox[4].data[cfgSkybox[4].idx]
    local sOpt = cfgEnv[2].idx
    
    if optAdapt < 0.5 and optDay < 0.5 and sOpt == 1 then
        if needsLightingReset then
            if Spring.SetSunLighting then Spring.SetSunLighting(origLighting) end
            if Spring.SetSunDirection then Spring.SetSunDirection(origSunDir[1], origSunDir[2], origSunDir[3]) end
            needsLightingReset = false
        end
        return
    end

    needsLightingReset = true
    local baseR, baseG, baseB = origLighting.groundDiffuseColor[1], origLighting.groundDiffuseColor[2], origLighting.groundDiffuseColor[3]
    if optAdapt > 0.5 and activeSkyboxTex then baseR, baseG, baseB = skyboxAvgColor[1], skyboxAvgColor[2], skyboxAvgColor[3] end

    local sR, sG, sB = 1.0, 1.0, 1.0
    if sOpt == 2 then sR, sG, sB = 0.5, 0.7, 1.2 
    elseif sOpt == 3 then sR, sG, sB = 0.8, 0.5, 1.2 
    elseif sOpt == 4 then sR, sG, sB = 1.3, 0.4, 0.3 end 

    if optDay > 0.5 then
        local a = (Spring.GetGameSeconds() % CYCLE_LEN) / CYCLE_LEN * math.pi * 2
        local y = math.cos(a)
        if Spring.SetSunDirection then Spring.SetSunDirection(math.sin(a), math.max(0.01, y), 0.5) end
        local l = math.max(0, y)
        local amb = { (0.05 + 0.35 * l) * baseR * sR, (0.05 + 0.35 * l) * baseG * sG, (0.10 + 0.35 * l) * baseB * sB }
        local dif = { (0.10 + 0.90 * l) * baseR, (0.12 + 0.90 * l) * baseG, (0.20 + 0.90 * l) * baseB }
        if Spring.SetSunLighting then Spring.SetSunLighting({ groundAmbientColor=amb, groundDiffuseColor=dif, unitAmbientColor=amb, unitDiffuseColor=dif }) end
    else
        if Spring.SetSunDirection then Spring.SetSunDirection(origSunDir[1], origSunDir[2], origSunDir[3]) end
        local amb = { baseR * 0.45 * sR, baseG * 0.45 * sG, baseB * 0.45 * sB }
        local dif = { baseR * 0.95, baseG * 0.95, baseB * 0.95 }
        if Spring.SetSunLighting then Spring.SetSunLighting({ groundAmbientColor=amb, groundDiffuseColor=dif, unitAmbientColor=amb, unitDiffuseColor=dif }) end
    end
end

function widget:DrawWorld()
    if not pcall(function() gl.Texture(0, activeSkyboxTex) end) then skyboxError = "OOM ERROR!"; activeSkyboxTex = nil; activeSkyboxIndex = 0; return end
    if needsColorExtract then ExtractAdaptiveColor(); needsColorExtract = false end
    
    gl.DepthTest(GL.LEQUAL); gl.DepthMask(false); gl.Blending(false)
    gl.MatrixMode(GL.PROJECTION); gl.PushMatrix(); gl.LoadIdentity()
    gl.MatrixMode(GL.MODELVIEW); gl.PushMatrix(); gl.LoadIdentity()
    
    shSkybox:Activate()
    shSkybox:SetUniformMatrix("viewProjInv", "viewprojectioninverse")
    local cx, cy, cz = Spring.GetCameraPosition()
    shSkybox:SetUniform("eyePos", cx, cy, cz)
    shSkybox:SetUniform("skyboxMode", cfgSkybox[1].data[cfgSkybox[1].idx])
    shSkybox:SetUniform("flipX", cfgSkybox[2].data[cfgSkybox[2].idx] > 0.5 and -1.0 or 1.0)
    
    if fullTexQuad and fullTexQuad.DrawArrays then fullTexQuad:DrawArrays(GL.TRIANGLES, 3)
    else gl.BeginEnd(GL.TRIANGLES, function() gl.Vertex(-1, -1); gl.Vertex( 3, -1); gl.Vertex(-1,  3) end) end
    
    shSkybox:Deactivate()
    gl.MatrixMode(GL.PROJECTION); gl.PopMatrix(); gl.MatrixMode(GL.MODELVIEW); gl.PopMatrix()
    gl.Texture(0, false); gl.Blending(GL.SRC_ALPHA, GL.ONE_MINUS_SRC_ALPHA); gl.DepthTest(true); gl.DepthMask(true)
end

function widget:DrawWorldPreUnit()
    local grassType = 0
    for _, opt in ipairs(cfgEnv) do
        if opt.id == "grass" then
            grassType = opt.data[opt.idx]
            break
        end
    end
    
    if grassType <= 0.0 or isPerfMode then return end
    
    local currVsx, currVsy, currVpx, currVpy = sp.GetViewGeometry()
    if currVpx ~= 0 or currVpy ~= 0 then return end
    
    gl.Texture(0, "$map_gbuffer_zvaltex")
    gl.DepthTest(false)
    gl.DepthMask(true)
    gl.Blending(false)
    
    gl.MatrixMode(GL.PROJECTION); gl.PushMatrix(); gl.LoadIdentity()
    gl.MatrixMode(GL.MODELVIEW); gl.PushMatrix(); gl.LoadIdentity()
    
    shGrass:Activate()
    shGrass:SetUniformMatrix("viewProjInv", "viewprojectioninverse")
    shGrass:SetUniformMatrix("viewProj", "viewprojection")
    
    local cx, cy, cz = sp.GetCameraPosition()
    shGrass:SetUniform("eyePos", cx, cy, cz)
    shGrass:SetUniform("time", os.clock())
    shGrass:SetUniform("grassType", grassType)
    
    shGrass:SetUniformInt("unitBendCount", unitBendCount)
    for i = 0, unitBendCount - 1 do
        local offset = i * 4
        shGrass:SetUniform("unitBendPositions[" .. i .. "]", unitBendPositions[offset + 1], unitBendPositions[offset + 2], unitBendPositions[offset + 3], unitBendPositions[offset + 4])
    end

    if fullTexQuad and fullTexQuad.DrawArrays then fullTexQuad:DrawArrays(GL.TRIANGLES, 3)
    else gl.BeginEnd(GL.TRIANGLES, function() gl.Vertex(-1, -1); gl.Vertex( 3, -1); gl.Vertex(-1,  3) end) end
    
    shGrass:Deactivate()
    gl.MatrixMode(GL.PROJECTION); gl.PopMatrix(); gl.MatrixMode(GL.MODELVIEW); gl.PopMatrix()
    gl.Texture(0, false); gl.Blending(GL.SRC_ALPHA, GL.ONE_MINUS_SRC_ALPHA); gl.DepthTest(true); gl.DepthMask(true)
end

function widget:DrawScreenEffects()
    local startTimer = spGetTimer()
    if not screenCopyTex then return end
    
    local isDefault = true
    for _, opt in ipairs(cfgPostFX) do
        if math.abs(opt.data[opt.idx] - opt.data[opt.def]) > 0.001 then isDefault = false; break end
    end
    -- Check Env options that affect post processing too
    for _, opt in ipairs(cfgEnv) do
        if (opt.id == "depthFog" or opt.id == "water" or opt.id == "biome") and math.abs(opt.data[opt.idx] - opt.data[opt.def]) > 0.001 then isDefault = false; break end
    end
    
    if isDefault then
        for i = 1, MAX_BLEND_LAYERS do
            if blendLayers[i].mode > 0 and blendLayers[i].opacity > 0.001 then isDefault = false; break end
        end
    end
    
    if activeGroundTex then isDefault = false end

    if isDefault or isPerfMode then return end

    gl.CopyToTexture(screenCopyTex, 0, 0, 0, 0, vsx, vsy)
    gl.Texture(0, screenCopyTex)
    gl.Texture(1, "$map_gbuffer_zvaltex")
    gl.Texture(2, "$model_gbuffer_zvaltex")
    
    gl.DepthTest(false); gl.DepthMask(false); gl.Blending(false)
    
    shPost:Activate()
    shPost:SetUniformMatrix("viewProjInv", "viewprojectioninverse")
    shPost:SetUniformMatrix("viewProj", "viewprojection")
    local cx, cy, cz = Spring.GetCameraPosition()
    shPost:SetUniform("eyePos", cx, cy, cz)
    
    for _, opt in ipairs(cfgPostFX) do
        if opt.id ~= "bloomQuality" and opt.id ~= "bloomUnitStr" and opt.id ~= "blendR" and opt.id ~= "blendG" and opt.id ~= "blendB" then
            shPost:SetUniform(opt.id, opt.data[opt.idx])
        end
    end
    for _, opt in ipairs(cfgEnv) do 
        if opt.id == "depthFog" or opt.id == "biome" then shPost:SetUniform(opt.id, opt.data[opt.idx]) end
    end
    
    shPost:SetUniform("time", os.clock())
    shPost:SetUniform("texelSize", 1.0/vsx, 1.0/vsy)
    
    -- Pass layering system uniforms (4-layer arrays)
    for i = 1, MAX_BLEND_LAYERS do
        local L = blendLayers[i]
        local idx = i - 1
        shPost:SetUniform("blendMode[" .. idx .. "]", L.mode)
        shPost:SetUniform("blendColor[" .. idx .. "]", L.r/255, L.g/255, L.b/255)
        shPost:SetUniform("blendOpacity[" .. idx .. "]", L.opacity)
        shPost:SetUniform("layerShape[" .. idx .. "]", L.shape)
        if L.shape == 4 and L.gradIdx > 0 and gradientFiles[L.gradIdx] then
            gl.Texture(3 + idx, gradientFiles[L.gradIdx])
        end
    end
    
    for _, opt in ipairs(cfgPostFX) do
        if opt.id == "maskColor" then shPost:SetUniform("maskColor", opt.data[opt.idx])
        elseif opt.id == "maskBlur" then shPost:SetUniform("maskBlur", opt.data[opt.idx])
        elseif opt.id == "maskFilm" then shPost:SetUniform("maskFilm", opt.data[opt.idx])
        elseif opt.id == "effectOrder" then shPost:SetUniform("effectOrder", opt.data[opt.idx])
        end
    end
    
    -- Pass water tint settings to the shader
    local wl = Spring.GetWaterPlaneLevel and Spring.GetWaterPlaneLevel() or 0
    shPost:SetUniform("waterLevel", wl)
    shPost:SetUniform("waterTintMode", cfgEnv[1].idx - 1)
    
    if activeGroundTex then
        gl.Texture(7, activeGroundTex)
        shPost:SetUniform("useCustomGround", 1.0)
        shPost:SetUniform("groundTexScale", fakeGroundOpt.data[fakeGroundOpt.idx])
        shPost:SetUniform("groundBlendMode", fakeGroundBlendOpt.data[fakeGroundBlendOpt.idx])
        local sx, sy, sz = gl.GetSun("pos"); shPost:SetUniform("sunDir", sx, sy, sz)
        if activeGroundNormTex then gl.Texture(8, activeGroundNormTex); shPost:SetUniform("hasGroundNorm", 1.0) else shPost:SetUniform("hasGroundNorm", 0.0) end
        if activeGroundAOTex then gl.Texture(9, activeGroundAOTex); shPost:SetUniform("hasGroundAO", 1.0) else shPost:SetUniform("hasGroundAO", 0.0) end
        if activeGroundRoughTex then gl.Texture(10, activeGroundRoughTex); shPost:SetUniform("hasGroundRough", 1.0) else shPost:SetUniform("hasGroundRough", 0.0) end
        if activeGroundDispTex then gl.Texture(11, activeGroundDispTex); shPost:SetUniform("hasGroundDisp", 1.0) else shPost:SetUniform("hasGroundDisp", 0.0) end
    else
        shPost:SetUniform("useCustomGround", 0.0)
    end

    if fullTexQuad and fullTexQuad.DrawArrays then fullTexQuad:DrawArrays(GL.TRIANGLES, 3)
    else gl.BeginEnd(GL.TRIANGLES, function() gl.Vertex(-1, -1); gl.Vertex( 3, -1); gl.Vertex(-1,  3) end) end
    
    shPost:Deactivate()
    gl.Texture(0, false); gl.Texture(1, false); gl.Texture(2, false); gl.Texture(3, false); gl.Texture(4, false); gl.Texture(5, false); gl.Texture(6, false)
    if activeGroundTex then gl.Texture(7, false) end
    if activeGroundNormTex then gl.Texture(8, false) end
    if activeGroundAOTex then gl.Texture(9, false) end
    if activeGroundRoughTex then gl.Texture(10, false) end
    if activeGroundDispTex then gl.Texture(11, false) end
    gl.Blending(GL.SRC_ALPHA, GL.ONE_MINUS_SRC_ALPHA)
    
    local ms = spDiffTimers(spGetTimer(), startTimer) * 1000.0
    table.insert(profilerTimerList, ms)
    if #profilerTimerList >= 60 then
        local sum = 0
        for _, v in ipairs(profilerTimerList) do sum = sum + v end
        avgRenderMs = sum / 60
        profilerTimerList = {}
    end
end

--------------------------------------------------------------------------------
-- UNIFIED UI & DRAG LOGIC (BAR STYLE)
--------------------------------------------------------------------------------
local function DrawRoundedRect(x1, y1, x2, y2, r, divs)
	r = math.max(0, math.min(r, math.min((x2 - x1) * 0.5, (y2 - y1) * 0.5)))
	if r <= 0 then gl.Rect(x1, y1, x2, y2); return end
	gl.BeginEnd(GL.POLYGON, function()
		for i = 0, divs do local a = math.pi - (math.pi * 0.5) * (i / divs); gl.Vertex(x1 + r + math.cos(a) * r, y2 - r + math.sin(a) * r) end
		for i = 0, divs do local a = (math.pi * 0.5) - (math.pi * 0.5) * (i / divs); gl.Vertex(x2 - r + math.cos(a) * r, y2 - r + math.sin(a) * r) end
		for i = 0, divs do local a = 0.0 - (math.pi * 0.5) * (i / divs); gl.Vertex(x2 - r + math.cos(a) * r, y1 + r + math.sin(a) * r) end
		for i = 0, divs do local a = -math.pi * 0.5 - (math.pi * 0.5) * (i / divs); gl.Vertex(x1 + r + math.cos(a) * r, y1 + r + math.sin(a) * r) end
	end)
end

local function DrawRoundedRectOutline(x1, y1, x2, y2, r, divs)
	r = math.max(0, math.min(r, math.min((x2 - x1) * 0.5, (y2 - y1) * 0.5)))
	if r <= 0 then gl.BeginEnd(GL.LINE_LOOP, function() gl.Vertex(x1, y1); gl.Vertex(x2, y1); gl.Vertex(x2, y2); gl.Vertex(x1, y2) end) return end
	gl.BeginEnd(GL.LINE_LOOP, function()
		for i = 0, divs do local a = math.pi - (math.pi * 0.5) * (i / divs); gl.Vertex(x1 + r + math.cos(a) * r, y2 - r + math.sin(a) * r) end
		for i = 0, divs do local a = (math.pi * 0.5) - (math.pi * 0.5) * (i / divs); gl.Vertex(x2 - r + math.cos(a) * r, y2 - r + math.sin(a) * r) end
		for i = 0, divs do local a = 0.0 - (math.pi * 0.5) * (i / divs); gl.Vertex(x2 - r + math.cos(a) * r, y1 + r + math.sin(a) * r) end
		for i = 0, divs do local a = -math.pi * 0.5 - (math.pi * 0.5) * (i / divs); gl.Vertex(x1 + r + math.cos(a) * r, y1 + r + math.sin(a) * r) end
	end)
end

local function DrawBARButton(x1, y1, x2, y2, hoverT, rTL, rTR, rBR, rBL)
    if WG.FlowUI and WG.FlowUI.Draw and WG.FlowUI.Draw.RectRound then
        local c1 = {1, 1, 1, 0.05 + 0.15 * hoverT}
        local c2 = {1, 1, 1, 0.10 + 0.20 * hoverT}
        WG.FlowUI.Draw.RectRound(x1, y1, x2, y2, 4*widgetScale, rTL or 0, rTR or 0, rBR or 0, rBL or 0, c1, c2)
        if WG.FlowUI.Draw.RectRoundOutline then
            WG.FlowUI.Draw.RectRoundOutline(x1, y1, x2, y2, 4*widgetScale, 1, rTL or 0, rTR or 0, rBR or 0, rBL or 0, {1,1,1,0.05}, {1,1,1,0.15})
        end
    else
        if hoverT > 0 then gl.Color(1, 1, 1, 0.2 * hoverT); gl.Rect(x1, y1, x2, y2) end
    end
end

local categoryNames = {"Skybox Editor", "FX", "Environment", "Favorites", "Instructions"}
hitboxes = {}

function widget:DrawScreen()
    local currTime = os.clock()
    local dt = math.min(0.1, currTime - lastDrawTime)
    lastDrawTime = currTime
    local HOVER_SPEED = 12.0
    
    local function GetHoverT(id, isHovered)
        local t = hoverStates[id] or 0.0
        if isHovered then t = math.min(1.0, t + dt * HOVER_SPEED)
        else t = math.max(0.0, t - dt * HOVER_SPEED) end
        if t <= 0.001 then hoverStates[id] = nil else hoverStates[id] = t end
        return t
    end

    if Spring.IsGUIHidden() then return end
    local mx, my = Spring.GetMouseState()
    if not mx or not my then return end

    hitboxes = {}
    
    if isGUIHidden then return end
    
    local pad = 10 * widgetScale
    local colWidth = 360 * widgetScale
    
    local x1, x2, y1, y2
    local winH = math.min(vsy - 65 * widgetScale, 850 * widgetScale)
    local winW = colWidth
    local maxCols = 1
    
    local topBarY = vsy
    if WG and WG['topbar'] and WG['topbar'].GetPosition then
        local tbPos = WG['topbar'].GetPosition()
        if tbPos and tbPos[2] then topBarY = tbPos[2] end
    end
    
    if isFullScreen then
        maxCols = math.floor((vsx - 100 * widgetScale) / colWidth)
        if maxCols > 4 then maxCols = 4 end
        if maxCols < 2 then maxCols = 2 end
        
        winW = maxCols * colWidth + pad * 3
        winH = math.min(topBarY - 100 * widgetScale, 850 * widgetScale)
        
        x1 = math.floor((vsx - winW) / 2)
        x2 = x1 + winW
        y2 = math.floor(topBarY - (topBarY - winH) / 2)
        if y2 > topBarY - 20 * widgetScale then y2 = topBarY - 20 * widgetScale end
        y1 = y2 - winH
    else
        if uiY > vsy - 45 * widgetScale then uiY = vsy - 45 * widgetScale end
        if uiY - winH < 15 * widgetScale then uiY = winH + 15 * widgetScale end

        if uiX > vsx - winW then uiX = vsx - winW end
        if uiX < 0 then uiX = 0 end
        
        x1 = uiX
        x2 = uiX + winW
        y2 = uiY
        y1 = uiY - winH
    end

    if not isUIOpen then
        if WG['guishader'] then 
            WG['guishader'].RemoveRect('extrasettings_bg') 
            WG['guishader'].RemoveRect('extrasettings_fsblur') 
        end
        return
    end

    if isFullScreen then
        if WG['guishader'] then
            WG['guishader'].RemoveRect('extrasettings_bg')
            WG['guishader'].InsertRect(0, 0, vsx, topBarY, 'extrasettings_fsblur')
        end
        gl.Color(0, 0, 0, 0.6)
        gl.Rect(0, 0, vsx, topBarY)
    end

    -- Background Drag Area (Fallback so you can drag anywhere empty)
    if not isFullScreen then
        hitboxes[#hitboxes+1] = { x1=x1, y1=y1, x2=x2, y2=y2, action="drag" }
    else
        if WG['guishader'] then
            WG['guishader'].RemoveRect('extrasettings_fsblur')
            WG['guishader'].InsertRect(x1, y1, x2, y2, 'extrasettings_bg')
        end
    end

    -- Main Panel Background
    if WG.FlowUI and WG.FlowUI.Draw and WG.FlowUI.Draw.RectRound then
        WG.FlowUI.Draw.RectRound(x1, y1, x2, y2, 6*widgetScale, 1, 1, 1, 1, {COLOR_BG[1], COLOR_BG[2], COLOR_BG[3], 0.85}, {COLOR_BG[1], COLOR_BG[2], COLOR_BG[3], 0.95})
        if WG.FlowUI.Draw.RectRoundOutline then
            WG.FlowUI.Draw.RectRoundOutline(x1, y1, x2, y2, 6*widgetScale, 1, 1, 1, 1, 1, {1,1,1,0.05}, {1,1,1,0.15})
        end
    else
        -- 1. Main Frosted Tint (Acrylic Base)
        gl.Color(COLOR_BG[1], COLOR_BG[2], COLOR_BG[3], COLOR_BG[4])
        gl.Rect(x1, y1, x2, y2)
        gl.LineWidth(1.5); gl.Color(COLOR_BORDER[1], COLOR_BORDER[2], COLOR_BORDER[3], 1)
        gl.BeginEnd(GL.LINES, function() gl.Vertex(x1, y1); gl.Vertex(x1, y2) end)
        
        -- 2. Specular Edge Highlight (Inner glowing rim)
        gl.LineWidth(1.0)
        gl.Color(COLOR_BORDER[1], COLOR_BORDER[2], COLOR_BORDER[3], COLOR_BORDER[4])
        gl.BeginEnd(GL.LINE_LOOP, function()
            gl.Vertex(x1 + 1, y1 + 1)
            gl.Vertex(x2 - 1, y1 + 1)
            gl.Vertex(x2 - 1, y2 - 1)
            gl.Vertex(x1 + 1, y2 - 1)
        end)
        
        -- 3. Outer Dark Shadow Border
        gl.LineWidth(2.0)
        gl.Color(0.0, 0.0, 0.0, 0.8)
        gl.BeginEnd(GL.LINE_LOOP, function()
            gl.Vertex(x1, y1); gl.Vertex(x2, y1); gl.Vertex(x2, y2); gl.Vertex(x1, y2)
        end)
        gl.LineWidth(1.0)
        
        -- 4. Top-down light gradient (Simulates environmental light catching the glass)
        gl.Blending(GL.SRC_ALPHA, GL.ONE)
        gl.BeginEnd(GL.QUADS, function()
            gl.Color(1.0, 1.0, 1.0, 0.05); gl.Vertex(x1, y2)
            gl.Color(1.0, 1.0, 1.0, 0.05); gl.Vertex(x2, y2)
            gl.Color(1.0, 1.0, 1.0, 0.00); gl.Vertex(x2, y2 - 250 * widgetScale)
            gl.Color(1.0, 1.0, 1.0, 0.00); gl.Vertex(x1, y2 - 250 * widgetScale)
        end)
        gl.Blending(GL.SRC_ALPHA, GL.ONE_MINUS_SRC_ALPHA)
    end
    
    local headH = 40 * widgetScale
    if WG.FlowUI and WG.FlowUI.Draw and WG.FlowUI.Draw.Element then
        gl.Color(0, 0, 0, 0.3)
        gl.Rect(x1, y2 - headH, x2, y2)
    else
        gl.Color(COLOR_HEADER[1], COLOR_HEADER[2], COLOR_HEADER[3], COLOR_HEADER[4])
        gl.Rect(x1, y2 - headH, x2, y2)
    end
    
    if font2 then 
        gl.Color(1,1,1,1)
        font2:Print("\255\000\210\255EXTRA SETTINGS", x1 + pad, y2 - headH * 0.7, 16*widgetScale, "o") 
    end
    
    -- Close Button
    local cbX1 = x2 - headH
    local cbY1 = y2 - headH
    hitboxes[#hitboxes+1] = { x1=cbX1, y1=cbY1, x2=x2, y2=y2, action="toggle" }
    local hoverCb = (mx >= cbX1 and mx <= x2 and my >= cbY1 and my <= y2)
    local hTCb = GetHoverT("btn_close", hoverCb)
    DrawBARButton(cbX1, cbY1, x2, y2, hTCb, 0, 1, 0, 0)
    if font2 then font2:Print("X", cbX1 + headH*0.35, cbY1 + headH*0.3, 16*widgetScale, "o") end
    
    -- Perf Toggle Button
    local perfW = 80 * widgetScale
    local perfX1 = cbX1 - perfW
    hitboxes[#hitboxes+1] = { x1=perfX1, y1=cbY1, x2=cbX1, y2=y2, action="perf_toggle" }
    local hoverPerf = (mx >= perfX1 and mx <= cbX1 and my >= cbY1 and my <= y2)
    local hTPerf = GetHoverT("btn_perf", hoverPerf)
    DrawBARButton(perfX1, cbY1, cbX1, y2, hTPerf, 0, 0, 0, 0)
    if font2 then font2:Print(isPerfMode and "\255\100\255\100FPS [OFF]" or string.format("FPS: %.1fms", avgRenderMs), perfX1 + 10*widgetScale, cbY1 + headH*0.3, 14*widgetScale, "o") end


    -- Scale Plus/Minus Buttons
    local scalePW = 30 * widgetScale
    local scalePX1 = perfX1 - scalePW
    hitboxes[#hitboxes+1] = { x1=scalePX1, y1=cbY1, x2=perfX1, y2=y2, action="scale_plus" }
    local hoverSPlus = (mx >= scalePX1 and mx <= perfX1 and my >= cbY1 and my <= y2)
    local hTSPlus = GetHoverT("btn_splus", hoverSPlus)
    DrawBARButton(scalePX1, cbY1, perfX1, y2, hTSPlus, 0, 0, 0, 0)
    if font2 then font2:Print("S+", scalePX1 + scalePW*0.2, cbY1 + headH*0.3, 14*widgetScale, "o") end

    -- Scale Minus Button
    local scaleMW = 30 * widgetScale
    local scaleMX1 = scalePX1 - scaleMW
    hitboxes[#hitboxes+1] = { x1=scaleMX1, y1=cbY1, x2=scalePX1, y2=y2, action="scale_minus" }
    local hoverSMinus = (mx >= scaleMX1 and mx <= scalePX1 and my >= cbY1 and my <= y2)
    local hTSMinus = GetHoverT("btn_sminus", hoverSMinus)
    DrawBARButton(scaleMX1, cbY1, scalePX1, y2, hTSMinus, 0, 0, 0, 0)
    if font2 then font2:Print("S-", scaleMX1 + scaleMW*0.2, cbY1 + headH*0.3, 14*widgetScale, "o") end
    
    -- Full Screen Toggle Button
    local fullW = 30 * widgetScale
    local fullX1 = scaleMX1 - fullW
    hitboxes[#hitboxes+1] = { x1=fullX1, y1=cbY1, x2=scaleMX1, y2=y2, action="full_toggle" }
    local hoverFull = (mx >= fullX1 and mx <= scaleMX1 and my >= cbY1 and my <= y2)
    local hTFull = GetHoverT("btn_full", hoverFull)
    DrawBARButton(fullX1, cbY1, scaleMX1, y2, hTFull, 0, 0, 0, 0)
    if font2 then font2:Print("FS", fullX1 + fullW*0.1, cbY1 + headH*0.3, 14*widgetScale, "o") end
    
    -- Header Drag Area
    if not isFullScreen then
        hitboxes[#hitboxes+1] = { x1=x1, y1=cbY1, x2=fullX1, y2=y2, action="drag" }
    end

    local cntX = x1 + pad
    local optW = winW - pad * 3 -- scrollbar space
    local contentTop = y2 - headH - pad * 2
    
    -- Search Bar
    local searchH = 26*widgetScale
    local searchY1 = contentTop - searchH
    local searchY2 = contentTop
    
    hitboxes[#hitboxes+1] = { x1=cntX, y1=searchY1, x2=cntX+optW, y2=searchY2, action="focus_search" }
    
    if WG.FlowUI and WG.FlowUI.Draw and WG.FlowUI.Draw.RectRound then
        WG.FlowUI.Draw.RectRound(cntX, searchY1, cntX+optW, searchY2, 4*widgetScale, 1, 1, 1, 1, {0,0,0,0.6}, {0,0,0,0.8})
        if isSearchFocused then
            WG.FlowUI.Draw.RectRoundOutline(cntX, searchY1, cntX+optW, searchY2, 4*widgetScale, 1, 1, 1, 1, 1, {COLOR_ACCENT[1], COLOR_ACCENT[2], COLOR_ACCENT[3], 0.6}, {COLOR_ACCENT[1], COLOR_ACCENT[2], COLOR_ACCENT[3], 0.2})
        end
    else
        gl.Color(0,0,0,0.5)
        DrawRoundedRectOutline(cntX, searchY1, cntX+optW, searchY2, 3, 4)
        if isSearchFocused then
            gl.Color(COLOR_HOVER[1], COLOR_HOVER[2], COLOR_HOVER[3], 0.3)
            gl.Rect(cntX, searchY1, cntX+optW, searchY2)
        end
    end
    if font2 then
        local dispStr = searchString
        if isSearchFocused then dispStr = dispStr .. "|" end
        if dispStr == "" and not isSearchFocused then dispStr = "Search..." end
        font2:Print(COLOR_TEXT .. dispStr, cntX + 10*widgetScale, searchY1 + 6*widgetScale, 14*widgetScale, "o")
    end
    
    contentTop = searchY1 - pad
    
    local contentBot = y1 + pad
    local contentH = contentTop - contentBot
    local rowH = 26 * widgetScale

    local function clampScroll(totalH)
        currentMaxScroll = math.max(0, totalH - contentH)
        if scrollOffset > currentMaxScroll then scrollOffset = currentMaxScroll end
        if scrollOffset < 0 then scrollOffset = 0 end
    end

    local cntY = contentTop + scrollOffset

    local colIndex = 0
    local function ForceNewLine()
        if colIndex > 0 then
            cntY = cntY - rowH - 2*widgetScale
            colIndex = 0
        end
    end

    local function DrawCategoryHeader(name)
        ForceNewLine()
        local ry1 = cntY - 30 * widgetScale
        local ry2 = cntY
        local isSearching = (searchString ~= "")
        local isOpen = (not categoryCollapsed[name]) or isSearching
        
        if ry2 > contentBot and ry1 < contentTop then
            hitboxes[#hitboxes+1] = { x1=x1, y1=ry1, x2=x2, y2=ry2, action="toggle_cat", catName=name }
            local isHovered = (mx >= x1 and mx <= x2 and my >= ry1 and my <= ry2)
            local hTCat = GetHoverT("cat_" .. name, isHovered)
            
            if WG.FlowUI and WG.FlowUI.Draw and WG.FlowUI.Draw.RectRound then
                local c1 = {0.1, 0.1, 0.1, 0.8 + 0.2*hTCat}
                local c2 = {0.15, 0.15, 0.15, 0.8 + 0.2*hTCat}
                WG.FlowUI.Draw.RectRound(x1, math.max(ry1, contentBot), x2, math.min(ry2, contentTop), 0, 0, 0, 0, 0, c1, c2)
            else
                gl.Color(COLOR_HEADER[1], COLOR_HEADER[2], COLOR_HEADER[3], 0.9)
                gl.Rect(x1, math.max(ry1, contentBot), x2, math.min(ry2, contentTop))
                if hTCat > 0 then
                    gl.Color(1, 1, 1, 0.1 * hTCat)
                    gl.Rect(x1, math.max(ry1, contentBot), x2, math.min(ry2, contentTop))
                end
            end
            local prefix = isOpen and "▼ " or "▶ "
            if font2 then font2:Print(COLOR_TEXT_ACCENT .. prefix .. name, cntX, ry1 + 8*widgetScale, 14*widgetScale, "o") end
        end
        cntY = ry1 - 2*widgetScale
        return isOpen
    end

    local function DrawRow(idx, label, valStr, actionOverride, optRef, forceFullWidth)
        local useFullWidth = forceFullWidth or (not isFullScreen)
        if useFullWidth then ForceNewLine() end
        
        local currentOptW = useFullWidth and optW or (colWidth - pad)
        local currentX = cntX + (colIndex * colWidth)

        local ry1 = cntY - rowH
        local ry2 = cntY

        local visible = ry2 > contentBot and ry1 < contentTop
        if visible then
            local isSlider = optRef and optRef.slider and not actionOverride
            local action = actionOverride or "opt"

            if mx >= currentX and mx <= currentX+currentOptW and my >= ry1 and my <= ry2 and my <= contentTop and my >= contentBot then
                gl.Color(COLOR_HOVER[1], COLOR_HOVER[2], COLOR_HOVER[3], COLOR_HOVER[4])
                gl.Rect(currentX, math.max(ry1, contentBot), currentX+currentOptW, math.min(ry2, contentTop))
                if optRef and optRef.desc then 
                    hoveredDesc = optRef.desc 
                    hoveredTitle = label
                end
                if action == "file" then hoveredSkyboxFile = skyboxFiles[idx] end
                if action == "toggle_skylib" and activeSkyboxIndex > 0 then hoveredSkyboxFile = skyboxFiles[activeSkyboxIndex] end

                if action == "file_ground" then hoveredGroundFile = groundFiles[idx] end
                if action == "toggle_groundlib" and activeGroundIndex > 0 then hoveredGroundFile = groundFiles[activeGroundIndex] end
            end

            if isSlider and optRef then
                -- SLIDER RENDERING
                local labelW = currentOptW * 0.40
                local trackX1 = currentX + labelW
                local trackX2 = currentX + currentOptW - pad * 4
                local trackW = trackX2 - trackX1
                local trackY = ry1 + rowH * 0.5
                local trackH = 4 * widgetScale
                local thumbR = 7 * widgetScale
                local n = #optRef.vals
                local idxVal = tonumber(optRef.idx) or 1
                local t = (idxVal - 1) / math.max(1, n - 1)
                local thumbX = trackX1 + t * trackW

                hitboxes[#hitboxes+1] = { x1=trackX1-thumbR, y1=ry1, x2=trackX2+thumbR, y2=ry2, action="slider_click", optRef=optRef, trackX1=trackX1, trackX2=trackX2 }
                hitboxes[#hitboxes+1] = { x1=currentX, y1=ry1, x2=trackX1-thumbR, y2=ry2, action="cycle", idx=idx, optRef=optRef }

                -- Track background
                local isActiveThumb = isDraggingSlider and draggingSliderOpt == optRef
                local knobColor = isActiveThumb and {1, 1, 1, 1} or {COLOR_ACCENT[1], COLOR_ACCENT[2], COLOR_ACCENT[3], 1.0}
                
                if WG.FlowUI and WG.FlowUI.Draw and WG.FlowUI.Draw.RectRound then
                    WG.FlowUI.Draw.RectRound(trackX1, trackY - trackH*0.5, trackX2, trackY + trackH*0.5, 2 * widgetScale, 1, 1, 1, 1, {0.1, 0.1, 0.1, 0.8}, {0.15, 0.15, 0.15, 0.8})
                    if thumbX > trackX1 + 1 then
                        WG.FlowUI.Draw.RectRound(trackX1, trackY - trackH*0.5, thumbX, trackY + trackH*0.5, 2 * widgetScale, 1, 1, 1, 1, {COLOR_ACCENT_DIM[1], COLOR_ACCENT_DIM[2], COLOR_ACCENT_DIM[3], 0.7}, {COLOR_ACCENT[1], COLOR_ACCENT[2], COLOR_ACCENT[3], 0.9})
                    end
                    if WG.FlowUI.Draw.SliderKnob then
                        WG.FlowUI.Draw.SliderKnob(thumbX, trackY, thumbR, knobColor)
                    end
                else
                    gl.Color(0.15, 0.15, 0.15, 0.8)
                    DrawRoundedRect(trackX1, trackY - trackH*0.5, trackX2, trackY + trackH*0.5, 2, 4)
                    gl.Color(COLOR_ACCENT[1], COLOR_ACCENT[2], COLOR_ACCENT[3], 0.7)
                    if thumbX > trackX1 + 1 then
                        DrawRoundedRect(trackX1, trackY - trackH*0.5, thumbX, trackY + trackH*0.5, 2, 4)
                    end
                    if isActiveThumb then gl.Color(1, 1, 1, 1) else gl.Color(COLOR_ACCENT[1], COLOR_ACCENT[2], COLOR_ACCENT[3], 1.0) end
                    DrawRoundedRect(thumbX - thumbR, trackY - thumbR, thumbX + thumbR, trackY + thumbR, thumbR, 8)
                    gl.Color(0.05, 0.05, 0.05, 1.0)
                    local innerR = thumbR * 0.45
                    DrawRoundedRect(thumbX - innerR, trackY - innerR, thumbX + innerR, trackY + innerR, innerR, 6)
                end

                gl.Color(0.4, 0.4, 0.4, 0.5)
                for si = 1, n do
                    local st = (si - 1) / math.max(1, n - 1)
                    local sx = trackX1 + st * trackW
                    gl.Rect(sx - 0.5, trackY - trackH - 2*widgetScale, sx + 0.5, trackY - trackH)
                end

                if font2 then
                    gl.Color(1,1,1,1)
                    local labelColor = COLOR_TEXT_DIM
                    local fStar = favorites[optRef.id] and "\255\255\215\000* " or ""
                    font2:Print(fStar .. labelColor .. label, currentX + pad, ry1 + rowH*0.3, 14*widgetScale, "o")
                    local valText = valStr or optRef.vals[optRef.idx] or ""
                    font2:Print(COLOR_TEXT_ACCENT .. valText, trackX2 + pad, ry1 + rowH*0.3, 12*widgetScale, "o")
                end
            else
                hitboxes[#hitboxes+1] = { x1=currentX, y1=ry1, x2=currentX+currentOptW, y2=ry2, action=action or "cycle", idx=idx, optRef=optRef }
                if font2 then
                    gl.Color(1,1,1,1)
                    local labelColor = actionOverride and COLOR_TEXT_ACCENT or COLOR_TEXT_DIM
                    local fStar = (optRef and favorites[optRef.id]) and "\255\255\215\000* " or ""
                    font2:Print(fStar .. labelColor .. label, currentX + pad, ry1 + rowH*0.3, 14*widgetScale, "o")
                    if valStr then
                        font2:Print(COLOR_TEXT_ACCENT .. valStr, currentX + currentOptW - pad, ry1 + rowH*0.3, 14*widgetScale, "ro")
                    end
                end
            end
        end
        if not useFullWidth then
            colIndex = colIndex + 1
            if colIndex >= maxCols then
                colIndex = 0
                cntY = ry1 - 2*widgetScale
            end
        else
            cntY = ry1 - 2*widgetScale
        end
    end

    if font2 then font2:Begin() end

    -- DRAW ACCORDIONS
    if DrawCategoryHeader("Skybox & Lighting") then
        DrawRow(1, "Projection Type",       cfgSkybox[1].vals[cfgSkybox[1].idx], nil, cfgSkybox[1])
        DrawRow(2, "Flip Horizon",          cfgSkybox[2].vals[cfgSkybox[2].idx], nil, cfgSkybox[2])
        DrawRow(3, "Adaptive Map Lighting", cfgSkybox[3].vals[cfgSkybox[3].idx], nil, cfgSkybox[3])
        DrawRow(4, "Day/Night Cycle",       cfgSkybox[4].vals[cfgSkybox[4].idx], nil, cfgSkybox[4])

        ForceNewLine()
        cntY = cntY - pad
        DrawRow(nil, "Refresh Skybox Folder", nil, "refresh")

        if searchString == "" then
            local currentName = "None"
            if activeSkyboxIndex > 0 and skyboxFiles[activeSkyboxIndex] then
                currentName = skyboxFiles[activeSkyboxIndex]:match("([^/]+)$")
                if #currentName > 16 then currentName = currentName:sub(1, 13) .. "..." end
            end
            DrawRow(nil, "Skybox Library", currentName .. (isSkyboxLibraryOpen and "   [-]" or "   [+]"), "toggle_skylib")
            
            if isSkyboxLibraryOpen then
                DrawRow(nil, "   > Unload Skybox (Default)", nil, "unload")
                for i=1, #skyboxFiles do
                    local f = skyboxFiles[i]
                    local dName = f:match("([^/]+)$") or f
                    if #dName > 32 then dName = dName:sub(1, 29) .. "..." end
                    local isActive = (i == activeSkyboxIndex)
                    local activeMarker = isActive and "\255\000\200\255* " or "  "
                    DrawRow(i, "   " .. activeMarker .. dName, nil, "file")
                end
            end
        else
            DrawRow(nil, "Unload Custom Skybox",  nil, "unload")
            for i=1, #skyboxFiles do
                local f = skyboxFiles[i]
                local dName = f:match("([^/]+)$") or f
                if dName:lower():find(searchString:lower(), 1, true) then
                    if #dName > 35 then dName = dName:sub(1, 32) .. "..." end
                    local isActive = (i == activeSkyboxIndex)
                    local activeMarker = isActive and "* " or "  "
                    DrawRow(i, activeMarker .. dName, nil, "file")
                end
            end
        end
        ForceNewLine()
        cntY = cntY - pad
    end

    if DrawCategoryHeader("Custom Ground") then
        DrawRow(nil, "Refresh Ground Folder", nil, "refresh_ground")
        
        if searchString == "" then
            local currentName = "None"
            if activeGroundIndex > 0 and groundFiles[activeGroundIndex] then
                currentName = groundFiles[activeGroundIndex]:match("([^/]+)$")
                if #currentName > 16 then currentName = currentName:sub(1, 13) .. "..." end
            end
            DrawRow(nil, "Ground Library", currentName .. (isGroundLibraryOpen and "   [-]" or "   [+]"), "toggle_groundlib")
            
            if isGroundLibraryOpen then
                DrawRow(nil, "   > Unload Custom Ground", nil, "unload_ground")
                for i=1, #groundFiles do
                    local f = groundFiles[i]
                    local dName = f:match("([^/]+)$") or f
                    if #dName > 32 then dName = dName:sub(1, 29) .. "..." end
                    local isActive = (i == activeGroundIndex)
                    local activeMarker = isActive and "\255\000\200\255* " or "  "
                    DrawRow(i, "   " .. activeMarker .. dName, nil, "file_ground")
                end
            end
        else
            DrawRow(nil, "Unload Custom Ground",  nil, "unload_ground")
            for i=1, #groundFiles do
                local f = groundFiles[i]
                local dName = f:match("([^/]+)$") or f
                if dName:lower():find(searchString:lower(), 1, true) then
                    if #dName > 35 then dName = dName:sub(1, 32) .. "..." end
                    local isActive = (i == activeGroundIndex)
                    local activeMarker = isActive and "* " or "  "
                    DrawRow(i, activeMarker .. dName, nil, "file_ground")
                end
            end
        end
        
        if activeGroundIndex > 0 then
            cntY = cntY - pad
            DrawRow(1, "Texture Scale", fakeGroundOpt.vals[fakeGroundOpt.idx], nil, fakeGroundOpt)
            DrawRow(2, "Blend Mode", fakeGroundBlendOpt.vals[fakeGroundBlendOpt.idx], nil, fakeGroundBlendOpt)
        end
        cntY = cntY - pad
    end

    if DrawCategoryHeader("Environment") then
        for i, opt in ipairs(cfgEnv) do
            if searchString == "" or opt.name:lower():find(searchString:lower(), 1, true) then
                DrawRow(i, opt.name, opt.vals[opt.idx], nil, opt)
            end
        end
        cntY = cntY - pad
        DrawRow(nil, "Reset Environment", nil, "resetEnv")
        cntY = cntY - pad
    end

    if DrawCategoryHeader("Blend Layers") then
        if font2 then
            local size = 14 * widgetScale
            local tabW = optW / MAX_BLEND_LAYERS
            
            -- Draw Layer Selection Tabs
            for i = 1, MAX_BLEND_LAYERS do
                local tx1 = cntX + (i-1) * tabW
                local tx2 = tx1 + tabW - 2*widgetScale
                local ty1 = cntY - 25*widgetScale
                local ty2 = cntY
                
                if ty2 > contentBot and ty1 < contentTop then
                    hitboxes[#hitboxes+1] = { x1=tx1, y1=ty1, x2=tx2, y2=ty2, action="select_layer", idx=i }
                    local isHoveredTab = (mx >= tx1 and mx <= tx2 and my >= ty1 and my <= ty2)
                    local hTTab = GetHoverT("lay_tab_" .. i, isHoveredTab)
                    
                    if WG.FlowUI and WG.FlowUI.Draw and WG.FlowUI.Draw.RectRound then
                        local c1 = (i == activeBlendLayer) and {COLOR_ACCENT_DIM[1], COLOR_ACCENT_DIM[2], COLOR_ACCENT_DIM[3], 0.5} or {0.1 + 0.1*hTTab, 0.1 + 0.1*hTTab, 0.1 + 0.1*hTTab, 0.4 + 0.2*hTTab}
                        local c2 = (i == activeBlendLayer) and {COLOR_ACCENT_DIM[1], COLOR_ACCENT_DIM[2], COLOR_ACCENT_DIM[3], 0.8} or {0.15 + 0.15*hTTab, 0.15 + 0.15*hTTab, 0.15 + 0.15*hTTab, 0.5 + 0.2*hTTab}
                        WG.FlowUI.Draw.RectRound(tx1, ty1, tx2, ty2, 3*widgetScale, 1, 1, 1, 1, c1, c2)
                    else
                        if i == activeBlendLayer then
                            gl.Color(COLOR_ACCENT_DIM[1], COLOR_ACCENT_DIM[2], COLOR_ACCENT_DIM[3], 0.8)
                        else
                            gl.Color(0.1 + 0.15*hTTab, 0.1 + 0.15*hTTab, 0.1 + 0.15*hTTab, 0.6 + 0.2*hTTab)
                        end
                        DrawRoundedRect(tx1, ty1, tx2, ty2, 3, 4)
                    end
                    gl.Color(1,1,1,1)
                    font2:Print("Layer " .. i, tx1 + 10*widgetScale, ty1 + 6*widgetScale, size, "o")
                end
            end
            cntY = cntY - 35*widgetScale
            
            -- Active Layer Settings
            local L = blendLayers[activeBlendLayer]
            if not L.shape then L.shape = 0 end
            if not L.gradIdx then L.gradIdx = 0 end
            
            local function DrawLayerRow(label, value, action)
                local ry1 = cntY - rowH
                local ry2 = cntY
                if ry2 > contentBot and ry1 < contentTop then
                    DrawRow(nil, label, value, action)
                else
                    cntY = ry1 - 2*widgetScale -- Still decrement Y even if skipped
                end
            end

            -- Blend Mode Row
            local modeName = BLEND_MODE_NAMES[L.mode + 1]
            DrawLayerRow("Blend Mode", modeName, "layer_mode")
            
            -- Layer Shape Row
            local shapeName = SHAPE_NAMES[L.shape + 1]
            DrawLayerRow("Layer Shape", shapeName, "layer_shape")
            
            if L.shape == 4 then -- Custom Texture
                local gName = "None"
                if #gradientFiles > 0 and gradientFiles[L.gradIdx] then
                    gName = gradientFiles[L.gradIdx]:match("([^/]+)$")
                end
                DrawLayerRow("Gradient File", gName, "layer_grad")
            end
            
            -- Color & Opacity Sliders (Pseudo-opts for DrawRow compatibility)
            local function DrawLayerSlider(label, val, maxVal, action, forceFullWidth)
                local useFullWidth = forceFullWidth or (not isFullScreen)
                if useFullWidth then ForceNewLine() end
                
                local currentOptW = useFullWidth and optW or (colWidth - pad)
                local currentX = cntX + (colIndex * colWidth)
                
                local ry1 = cntY - rowH
                local ry2 = cntY
                if ry2 > contentBot and ry1 < contentTop then
                    local labelW = currentOptW * 0.45
                    local trackX1 = currentX + labelW
                    local trackX2 = currentX + currentOptW - pad * 5
                    local trackW = trackX2 - trackX1
                    local trackY = ry1 + rowH * 0.5
                    local t = val / maxVal
                    local thumbX = trackX1 + t * trackW
                    
                    hitboxes[#hitboxes+1] = { x1=trackX1, y1=ry1, x2=trackX2, y2=ry2, action=action, trackX1=trackX1, trackX2=trackX2, maxVal=maxVal }
                    
                    if WG.FlowUI and WG.FlowUI.Draw and WG.FlowUI.Draw.RectRound then
                        WG.FlowUI.Draw.RectRound(trackX1, trackY-2*widgetScale, trackX2, trackY+2*widgetScale, 2*widgetScale, 1, 1, 1, 1, {0.1, 0.1, 0.1, 0.8}, {0.15, 0.15, 0.15, 0.8})
                        if thumbX > trackX1 + 1 then
                            WG.FlowUI.Draw.RectRound(trackX1, trackY-2*widgetScale, thumbX, trackY+2*widgetScale, 2*widgetScale, 1, 1, 1, 1, {COLOR_ACCENT_DIM[1], COLOR_ACCENT_DIM[2], COLOR_ACCENT_DIM[3], 0.7}, {COLOR_ACCENT[1], COLOR_ACCENT[2], COLOR_ACCENT[3], 0.9})
                        end
                        if WG.FlowUI.Draw.SliderKnob then WG.FlowUI.Draw.SliderKnob(thumbX, trackY, 7*widgetScale, {COLOR_ACCENT[1], COLOR_ACCENT[2], COLOR_ACCENT[3], 1.0}) end
                    else
                        gl.Color(0.15, 0.15, 0.15, 0.8); DrawRoundedRect(trackX1, trackY-2*widgetScale, trackX2, trackY+2*widgetScale, 2, 4)
                        gl.Color(COLOR_ACCENT[1], COLOR_ACCENT[2], COLOR_ACCENT[3], 0.7); DrawRoundedRect(trackX1, trackY-2*widgetScale, thumbX, trackY+2*widgetScale, 2, 4)
                        gl.Color(COLOR_ACCENT[1], COLOR_ACCENT[2], COLOR_ACCENT[3], 1.0); DrawRoundedRect(thumbX-7*widgetScale, trackY-7*widgetScale, thumbX+7*widgetScale, trackY+7*widgetScale, 7*widgetScale, 8)
                    end
                    
                    font2:Print(COLOR_TEXT_DIM .. label, currentX + pad, ry1 + rowH*0.3, 14*widgetScale, "o")
                    font2:Print(COLOR_TEXT_ACCENT .. (action == "layer_op" and math.floor(val*100).."%" or math.floor(val)), trackX2 + pad, ry1 + rowH*0.3, 12*widgetScale, "o")
                end
                if not useFullWidth then
                    colIndex = colIndex + 1
                    if colIndex >= maxCols then
                        colIndex = 0
                        cntY = ry1 - 2*widgetScale
                    end
                else
                    cntY = ry1 - 2*widgetScale
                end
            end
            
            DrawLayerSlider("Overlay Red", L.r, 255, "layer_r")
            DrawLayerSlider("Overlay Green", L.g, 255, "layer_g")
            DrawLayerSlider("Overlay Blue", L.b, 255, "layer_b")
            DrawLayerSlider("Overlay Opacity", L.opacity, 1.0, "layer_op")
            
            ForceNewLine()
            cntY = cntY - pad
            DrawRow(nil, "Reset All Layers", nil, "resetLayers")
            ForceNewLine()
            cntY = cntY - pad
        end
    end

    local lastCat = nil
    local isCatOpen = false
    for i, opt in ipairs(cfgPostFX) do
        if opt.cat and opt.cat ~= lastCat then
            lastCat = opt.cat
            isCatOpen = DrawCategoryHeader(opt.cat)
        end
        if isCatOpen then
            if searchString == "" or opt.name:lower():find(searchString:lower(), 1, true) then
                DrawRow(i, opt.name, opt.vals[opt.idx], nil, opt)
            end
        end
    end
    if isCatOpen then
        ForceNewLine()
        cntY = cntY - pad
        DrawRow(nil, "Reset FX to Defaults", nil, "resetFX")
        ForceNewLine()
        cntY = cntY - pad
    end

    if DrawCategoryHeader("Favorites") then
        local count = 0
        for _, list in ipairs({cfgSkybox, cfgPostFX, cfgEnv}) do
            for _, opt in ipairs(list) do
                if favorites[opt.id] then
                    if searchString == "" or opt.name:lower():find(searchString:lower(), 1, true) then
                        DrawRow(opt.id, opt.name, opt.vals[opt.idx], nil, opt)
                        count = count + 1
                    end
                end
            end
        end
        if count == 0 and font2 then
            font2:Print(COLOR_TEXT_DIM.."No favorites pinned.", cntX, cntY - 20*widgetScale, 14*widgetScale, "o")
            font2:Print(COLOR_TEXT_DIM.."Middle-click an option to pin it.", cntX, cntY - 40*widgetScale, 14*widgetScale, "o")
            cntY = cntY - 40*widgetScale
        end
        ForceNewLine()
        cntY = cntY - pad
    end

    if DrawCategoryHeader("Profiles & Info") then
        if font2 then
            local ty = cntY - 15*widgetScale
            local size = 14*widgetScale
            local lh = 20*widgetScale
            
            local function SafePrint(text, x, y, s, opts)
                if y > contentBot and y < contentTop then font2:Print(text, x, y, s, opts) end
            end

            SafePrint(COLOR_TEXT_ACCENT.."How to use Custom Skyboxes:", cntX, ty, size, "o"); ty=ty-lh
            SafePrint(COLOR_TEXT.."1. Download any panoramic or cubemap image.", cntX+10, ty, size, "o"); ty=ty-lh
            SafePrint(COLOR_TEXT.."2. Place it in:  " .. COLOR_TEXT_ACCENT .. "LuaUI/Images/skyboxes/", cntX+10, ty, size, "o"); ty=ty-lh
            SafePrint(COLOR_TEXT.."3. Click 'Refresh Skybox Folder' in the Skybox Editor tab.", cntX+10, ty, size, "o"); ty=ty-lh*1.5

            SafePrint(COLOR_TEXT_ACCENT.."Controls:", cntX, ty, size, "o"); ty=ty-lh
            SafePrint(COLOR_TEXT_DIM.."[Left-Click]: "..COLOR_TEXT.."Cycle option forward", cntX+10, ty, size, "o"); ty=ty-lh
            SafePrint(COLOR_TEXT_DIM.."[Right-Click]: "..COLOR_TEXT.."Cycle option backward", cntX+10, ty, size, "o"); ty=ty-lh
            SafePrint(COLOR_TEXT_DIM.."[Middle-Click]: "..COLOR_TEXT.."Pin/unpin Favorite", cntX+10, ty, size, "o"); ty=ty-lh
            SafePrint(COLOR_TEXT_DIM.."[Scroll Wheel]: "..COLOR_TEXT.."Scroll long lists", cntX+10, ty, size, "o"); ty=ty-lh
            SafePrint(COLOR_TEXT_DIM.."[Chat]: "..COLOR_TEXT.."Type /extra to hide/show GUI", cntX+10, ty, size, "o"); ty=ty-lh*1.5
            
            ForceNewLine()
            cntY = ty
            
            SafePrint(COLOR_TEXT_ACCENT.."Share Settings:", cntX, cntY, size, "o"); cntY = cntY - lh
            local shareY1 = cntY - lh
            local shareY2 = cntY
            if shareY2 > contentBot and shareY1 < contentTop then
                hitboxes[#hitboxes+1] = { x1=cntX+10*widgetScale, y1=shareY1, x2=cntX+140*widgetScale, y2=shareY2, action="export_code" }
                hitboxes[#hitboxes+1] = { x1=cntX+150*widgetScale, y1=shareY1, x2=cntX+290*widgetScale, y2=shareY2, action="import_code" }
                
                local isHoveredExp = (mx >= cntX+10*widgetScale and mx <= cntX+140*widgetScale and my >= shareY1 and my <= shareY2)
                local hTExp = GetHoverT("btn_exp", isHoveredExp)
                gl.Color(COLOR_PANEL[1] + 0.25*hTExp, COLOR_PANEL[2] + 0.25*hTExp, COLOR_PANEL[3] + 0.25*hTExp, 1)
                DrawRoundedRect(cntX+10*widgetScale, shareY1, cntX+140*widgetScale, shareY2, 3, 4)
                font2:Print(COLOR_TEXT.."Copy to Clipboard", cntX+20*widgetScale, shareY1+6*widgetScale, size, "o")

                local isHoveredImp = (mx >= cntX+150*widgetScale and mx <= cntX+290*widgetScale and my >= shareY1 and my <= shareY2)
                local hTImp = GetHoverT("btn_imp", isHoveredImp)
                gl.Color(COLOR_PANEL[1] + 0.25*hTImp, COLOR_PANEL[2] + 0.25*hTImp, COLOR_PANEL[3] + 0.25*hTImp, 1)
                DrawRoundedRect(cntX+150*widgetScale, shareY1, cntX+290*widgetScale, shareY2, 3, 4)
                font2:Print(COLOR_TEXT.."Paste from Clipboard", cntX+160*widgetScale, shareY1+6*widgetScale, size, "o")
            end
            cntY = shareY1 - 10*widgetScale

            ForceNewLine()
            SafePrint(COLOR_TEXT_ACCENT.."Profiles:", cntX, cntY, size, "o"); cntY = cntY - lh
            for p=1,3 do
                local py1 = cntY - lh
                local py2 = cntY
                
                if py2 > contentBot and py1 < contentTop then
                    hitboxes[#hitboxes+1] = { x1=cntX+60*widgetScale, y1=py1, x2=cntX+120*widgetScale, y2=py2, action="save_prof", idx=p }
                    hitboxes[#hitboxes+1] = { x1=cntX+130*widgetScale, y1=py1, x2=cntX+190*widgetScale, y2=py2, action="load_prof", idx=p }
                    
                    font2:Print(COLOR_TEXT.."Slot "..p..":", cntX+10, py1+6*widgetScale, size, "o")
                    
                    local isHoveredSave = (mx >= cntX+60*widgetScale and mx <= cntX+120*widgetScale and my >= py1 and my <= py2)
                    local hTSave = GetHoverT("prof_save_" .. p, isHoveredSave)
                    gl.Color(COLOR_PANEL[1] + 0.25*hTSave, COLOR_PANEL[2] + 0.25*hTSave, COLOR_PANEL[3] + 0.25*hTSave, 1)
                    DrawRoundedRect(cntX+60*widgetScale, py1, cntX+120*widgetScale, py2, 3, 4)
                    font2:Print(COLOR_TEXT.."Save", cntX+75*widgetScale, py1+6*widgetScale, size, "o")

                    local isHoveredLoad = (mx >= cntX+130*widgetScale and mx <= cntX+190*widgetScale and my >= py1 and my <= py2)
                    local hTLoad = GetHoverT("prof_load_" .. p, isHoveredLoad)
                    gl.Color(COLOR_PANEL[1] + 0.25*hTLoad, COLOR_PANEL[2] + 0.25*hTLoad, COLOR_PANEL[3] + 0.25*hTLoad, 1)
                    DrawRoundedRect(cntX+130*widgetScale, py1, cntX+190*widgetScale, py2, 3, 4)
                    font2:Print(COLOR_TEXT.."Load", cntX+145*widgetScale, py1+6*widgetScale, size, "o")
                end
                
                cntY = py1 - 5*widgetScale
            end
        end
        ForceNewLine()
        cntY = cntY - pad
    end

    local totalH = contentTop + scrollOffset - cntY + pad
    clampScroll(totalH)

    do
        if totalH > contentH and totalH > 0 then
            local scrollBarX = x2 - pad * 1.5
            local barTrackH = contentH - pad * 2
            local barH = math.max(30*widgetScale, barTrackH * (contentH / totalH))
            local maxScroll = math.max(1, totalH - contentH)
            local barY = contentTop - pad - (scrollOffset / maxScroll) * (barTrackH - barH)
            
            if WG.FlowUI and WG.FlowUI.Draw and WG.FlowUI.Draw.RectRound then
                WG.FlowUI.Draw.RectRound(scrollBarX, contentBot + pad, scrollBarX + 6*widgetScale, contentTop - pad, 3*widgetScale, 1, 1, 1, 1, {0.1, 0.1, 0.1, 0.6}, {0.15, 0.15, 0.15, 0.6})
                WG.FlowUI.Draw.RectRound(scrollBarX, barY - barH, scrollBarX + 6*widgetScale, barY, 3*widgetScale, 1, 1, 1, 1, {0.4, 0.4, 0.4, 0.8}, {0.5, 0.5, 0.5, 0.8})
            else
                gl.Color(COLOR_BG[1]*0.5, COLOR_BG[2]*0.5, COLOR_BG[3]*0.5, 0.8)
                DrawRoundedRect(scrollBarX, contentBot + pad, scrollBarX + 6*widgetScale, contentTop - pad, 3, 4)
                gl.Color(COLOR_PANEL[1]*2, COLOR_PANEL[2]*2, COLOR_PANEL[3]*2, 1.0)
                DrawRoundedRect(scrollBarX, barY - barH, scrollBarX + 6*widgetScale, barY, 3, 4)
            end
            
            hitboxes[#hitboxes+1] = { x1=scrollBarX-10*widgetScale, y1=contentBot, x2=scrollBarX+16*widgetScale, y2=contentTop, action="scroll_drag", totalH=totalH, contentH=contentH, maxScroll=maxScroll, barTrackH=barTrackH, barH=barH }
        end
    end

    if font2 then font2:End() end
    gl.Color(1, 1, 1, 1)

    if hoveredDesc and isUIOpen then
        if WG['tooltip'] then
            -- Tap into official BAR tooltips. Using nil for x/y auto-binds it to the mouse cursor!
            WG['tooltip'].ShowTooltip('extrasettings_tip', hoveredDesc, nil, nil, hoveredTitle)
        else
            local tw = 250 * widgetScale
            local th = (hoveredTitle and 45 or 30) * widgetScale
            local tx = mx - tw - 15 -- tooltips pop out to the left
            local ty = my - 15 - th
            
            local approxLen = #hoveredDesc * 6 * widgetScale
            if approxLen > tw - 16*widgetScale then tw = approxLen + 16*widgetScale; tx = mx - tw - 15 end

            gl.Color(0.05, 0.05, 0.05, 0.95)
            DrawRoundedRect(tx, ty, tx+tw, ty+th, 4, 8)
            gl.LineWidth(1.0); gl.Color(COLOR_BORDER[1], COLOR_BORDER[2], COLOR_BORDER[3], 1); DrawRoundedRectOutline(tx, ty, tx+tw, ty+th, 4, 8)
            if font2 then 
                gl.Color(1,1,1,1)
                font2:Begin()
                if hoveredTitle then
                    font2:Print(COLOR_TEXT_ACCENT .. hoveredTitle, tx + 8*widgetScale, ty + th - 16*widgetScale, 14*widgetScale, "o")
                end
                font2:Print(hoveredDesc, tx + 8*widgetScale, ty + 8*widgetScale, 12*widgetScale, "o")
                font2:End()
            end
        end
    end

    if hoveredSkyboxFile and isUIOpen then
        local tw, th = 200*widgetScale, 100*widgetScale
        local tx = mx - tw - 20*widgetScale
        local ty = my - th - 20*widgetScale
        gl.Color(1,1,1,1)
        gl.Texture(hoveredSkyboxFile)
        gl.TexRect(tx, ty, tx+tw, ty+th)
        gl.Texture(false)
        
        gl.Color(COLOR_BORDER[1], COLOR_BORDER[2], COLOR_BORDER[3], 1)
        gl.LineWidth(2)
        DrawRoundedRectOutline(tx, ty, tx+tw, ty+th, 2, 4)
    end

    if hoveredGroundFile and isUIOpen then
        local tw, th = 200*widgetScale, 200*widgetScale
        local tx = mx - tw - 20*widgetScale
        local ty = my - th - 20*widgetScale
        gl.Color(1,1,1,1)
        gl.Texture(hoveredGroundFile)
        gl.TexRect(tx, ty, tx+tw, ty+th)
        gl.Texture(false)
        
        gl.Color(COLOR_BORDER[1], COLOR_BORDER[2], COLOR_BORDER[3], 1)
        gl.LineWidth(2)
        if WG.FlowUI and WG.FlowUI.Draw and WG.FlowUI.Draw.RectRoundOutline then
            WG.FlowUI.Draw.RectRoundOutline(tx, ty, tx+tw, ty+th, 2*widgetScale, 1, 1, 1, 1, 1, {COLOR_BORDER[1], COLOR_BORDER[2], COLOR_BORDER[3], 1}, {COLOR_BORDER[1], COLOR_BORDER[2], COLOR_BORDER[3], 1})
        else
            DrawRoundedRectOutline(tx, ty, tx+tw, ty+th, 2, 4)
        end
    end
    hoveredSkyboxFile = nil
    hoveredGroundFile = nil
    hoveredDesc = nil
    hoveredTitle = nil
end

function widget:MousePress(mx, my, button)
    if Spring.IsGUIHidden() then return false end
    if button ~= 1 and button ~= 2 and button ~= 3 then return false end
    
    for i = #hitboxes, 1, -1 do
        local hb = hitboxes[i]
        if mx >= hb.x1 and mx <= hb.x2 and my >= hb.y1 and my <= hb.y2 then
            if hb.action == "toggle" and button == 1 then 
                isUIOpen = not isUIOpen
                return true
            elseif hb.action == "focus_search" and button == 1 then
                isSearchFocused = true
                return true
            elseif hb.action == "toggle_cat" and button == 1 then
                categoryCollapsed[hb.catName] = not categoryCollapsed[hb.catName]
                return true
            elseif hb.action == "perf_toggle" and button == 1 then
                isPerfMode = not isPerfMode
                return true
            elseif hb.action == "scale_plus" and button == 1 then
                userWidgetScale = math.min(3.0, userWidgetScale + 0.1)
                widget:ViewResize()
                return true
            elseif hb.action == "scale_minus" and button == 1 then
                userWidgetScale = math.max(0.5, userWidgetScale - 0.1)
                widget:ViewResize()
                return true
            elseif hb.action == "full_toggle" and button == 1 then
                isFullScreen = not isFullScreen
                widget:ViewResize()
                return true
            elseif hb.action == "drag" and button == 1 then
                isDragging = true; dragOffsetX = mx - uiX; dragOffsetY = my - uiY; wasDragged = false
                return true
            elseif hb.action == "select_layer" and button == 1 then
                activeBlendLayer = hb.idx
                return true
            elseif hb.action == "layer_mode" then
                local L = blendLayers[activeBlendLayer]
                if button == 1 then L.mode = (L.mode + 1) % #BLEND_MODE_NAMES
                elseif button == 3 then L.mode = (L.mode - 1 + #BLEND_MODE_NAMES) % #BLEND_MODE_NAMES end
                return true
            elseif hb.action == "layer_shape" then
                local L = blendLayers[activeBlendLayer]
                if button == 1 then L.shape = (L.shape + 1) % #SHAPE_NAMES
                elseif button == 3 then L.shape = (L.shape - 1 + #SHAPE_NAMES) % #SHAPE_NAMES end
                return true
            elseif hb.action == "layer_grad" then
                local L = blendLayers[activeBlendLayer]
                if #gradientFiles > 0 then
                    if button == 1 then L.gradIdx = (L.gradIdx % #gradientFiles) + 1
                    elseif button == 3 then L.gradIdx = (L.gradIdx - 2 + #gradientFiles) % #gradientFiles + 1 end
                end
                return true
            elseif hb.action == "resetLayers" and button == 1 then
                for i = 1, MAX_BLEND_LAYERS do
                    blendLayers[i] = { mode=0, r=128, g=128, b=128, opacity=0.0, shape=0, gradIdx=0 }
                end
                return true
            elseif hb.action == "resetFX" and button == 1 then
                for _, opt in ipairs(cfgPostFX) do opt.idx = opt.def end
                return true
            elseif hb.action == "resetEnv" and button == 1 then
                for _, opt in ipairs(cfgEnv) do opt.idx = opt.def end
                return true
            elseif hb.action == "refresh" and button == 1 then
                ScanForSkyboxes()
                Spring.Echo("Skybox folder refreshed. Found " .. #skyboxFiles .. " images.")
                return true
            elseif hb.action == "toggle_skylib" and button == 1 then
                isSkyboxLibraryOpen = not isSkyboxLibraryOpen
                return true
            elseif hb.action == "unload" and button == 1 then
                LoadSkyboxTexture(0)
                return true
            elseif hb.action == "file" and button == 1 then
                LoadSkyboxTexture(hb.idx)
                return true
            elseif hb.action == "refresh_ground" and button == 1 then
                ScanForGroundTex()
                Spring.Echo("Ground folder refreshed. Found " .. #groundFiles .. " images.")
                return true
            elseif hb.action == "toggle_groundlib" and button == 1 then
                isGroundLibraryOpen = not isGroundLibraryOpen
                return true
            elseif hb.action == "unload_ground" and button == 1 then
                LoadGroundTex(0)
                return true
            elseif hb.action == "file_ground" and button == 1 then
                LoadGroundTex(hb.idx)
                return true
            elseif hb.action == "layer_r" or hb.action == "layer_g" or hb.action == "layer_b" or hb.action == "layer_op" then
                if button == 1 then
                    isDraggingLayerSlider = true
                    draggingLayerHB = hb
                    draggingLayerAction = hb.action
                    return true
                end
            elseif hb.action == "slider_click" and button == 1 and hb.optRef then
                -- Snap slider to click position and begin drag
                local opt = hb.optRef
                local n = #opt.vals
                local t = math.max(0, math.min(1, (mx - hb.trackX1) / (hb.trackX2 - hb.trackX1)))
                opt.idx = math.max(1, math.min(n, math.floor(t * (n - 1) + 0.5) + 1))
                isDraggingSlider = true
                draggingSliderOpt = opt
                draggingSliderX1 = hb.trackX1
                draggingSliderX2 = hb.trackX2
                return true
            elseif hb.action == "slider_click" and button == 2 and hb.optRef then
                -- Middle-click to fav
                favorites[hb.optRef.id] = not favorites[hb.optRef.id]
                return true
            elseif hb.action == "slider_click" and button == 3 and hb.optRef then
                -- Right-click: cycle backward
                local opt = hb.optRef
                opt.idx = (opt.idx <= 1) and #opt.vals or (opt.idx - 1)
                return true
            elseif hb.action == "scroll_drag" and button == 1 then
                isDraggingScroll = true
                scrollDragStartOffset = scrollOffset
                scrollDragStartY = my
                -- We drag in screen space (Y is UP in Spring coords). Moving mouse down (smaller Y) means scrolling down (higher offset).
                -- The thumb moves (barTrackH - barH) pixels. This corresponds to maxScroll.
                local travel = hb.barTrackH - hb.barH
                scrollDragRatio = hb.maxScroll / math.max(1, travel)
                return true
            elseif hb.action == "export_code" and button == 1 then
                local data = {}
                for _, opt in ipairs(cfgSkybox) do table.insert(data, opt.idx) end
                for _, opt in ipairs(cfgEnv) do table.insert(data, opt.idx) end
                for _, opt in ipairs(cfgPostFX) do table.insert(data, opt.idx) end
                for i = 1, MAX_BLEND_LAYERS do
                    local L = blendLayers[i]
                    table.insert(data, L.mode); table.insert(data, L.shape); table.insert(data, L.gradIdx)
                    table.insert(data, math.floor(L.r)); table.insert(data, math.floor(L.g)); table.insert(data, math.floor(L.b))
                    table.insert(data, math.floor(L.opacity * 255))
                end
                local hex = ""
                for _, v in ipairs(data) do hex = hex .. string.format("%02X", v or 0) end
                Spring.SetClipboard("BARFX-" .. hex)
                Spring.Echo("Settings code copied to clipboard!")
                return true
            elseif hb.action == "import_code" and button == 1 then
                local hex = Spring.GetClipboard()
                if not hex or type(hex) ~= "string" or not hex:match("^BARFX%-") then
                    Spring.Echo("Invalid settings code in clipboard!")
                    return true
                end
                hex = hex:sub(7)
                local data = {}
                for i = 1, #hex, 2 do table.insert(data, tonumber(hex:sub(i, i+1), 16) or 0) end
                local ptr = 1
                for _, opt in ipairs(cfgSkybox) do if data[ptr] then opt.idx = math.max(1, math.min(#opt.vals, data[ptr])) end; ptr = ptr + 1 end
                for _, opt in ipairs(cfgEnv) do if data[ptr] then opt.idx = math.max(1, math.min(#opt.vals, data[ptr])) end; ptr = ptr + 1 end
                for _, opt in ipairs(cfgPostFX) do if data[ptr] then opt.idx = math.max(1, math.min(#opt.vals, data[ptr])) end; ptr = ptr + 1 end
                for i = 1, MAX_BLEND_LAYERS do
                    if data[ptr] then blendLayers[i].mode = data[ptr] end; ptr = ptr + 1; if data[ptr] then blendLayers[i].shape = data[ptr] end; ptr = ptr + 1; if data[ptr] then blendLayers[i].gradIdx = data[ptr] end; ptr = ptr + 1
                    if data[ptr] then blendLayers[i].r = data[ptr] end; ptr = ptr + 1;    if data[ptr] then blendLayers[i].g = data[ptr] end; ptr = ptr + 1;    if data[ptr] then blendLayers[i].b = data[ptr] end; ptr = ptr + 1
                    if data[ptr] then blendLayers[i].opacity = data[ptr] / 255.0 end; ptr = ptr + 1
                end
                Spring.Echo("Settings imported successfully!")
                return true
            elseif hb.action == "save_prof" and button == 1 then
                savedProfiles[hb.idx] = { skybox={}, env={}, post={} }
                for i, v in ipairs(cfgSkybox) do savedProfiles[hb.idx].skybox[i] = v.idx end
                for i, v in ipairs(cfgEnv) do savedProfiles[hb.idx].env[i] = v.idx end
                for i, v in ipairs(cfgPostFX) do savedProfiles[hb.idx].post[i] = v.idx end
                Spring.Echo("Saved Profile to Slot " .. hb.idx)
            elseif hb.action == "load_prof" and button == 1 then
                if savedProfiles[hb.idx] then
                    if savedProfiles[hb.idx].skybox then for i, idx in pairs(savedProfiles[hb.idx].skybox) do if cfgSkybox[i] then cfgSkybox[i].idx = idx end end end
                    if savedProfiles[hb.idx].env then for i, idx in pairs(savedProfiles[hb.idx].env) do if cfgEnv[i] then cfgEnv[i].idx = idx end end end
                    if savedProfiles[hb.idx].post then for i, idx in pairs(savedProfiles[hb.idx].post) do if cfgPostFX[i] then cfgPostFX[i].idx = idx end end end
                    Spring.Echo("Loaded Profile from Slot " .. hb.idx)
                else
                    Spring.Echo("No Profile exists in Slot " .. hb.idx)
                end
                return true
            elseif (hb.action == "cycle" or hb.action == nil or hb.action == "opt") and hb.optRef then
                local opt = hb.optRef
                if button == 1 then
                    opt.idx = (opt.idx >= #opt.vals) and 1 or (opt.idx + 1)
                elseif button == 3 then
                    opt.idx = (opt.idx <= 1) and #opt.vals or (opt.idx - 1)
                elseif button == 2 then
                    favorites[opt.id] = not favorites[opt.id]
                end
                return true
            end
            if hb.action ~= "focus_search" then
                isSearchFocused = false
            end
            return true
        end
    end
    isSearchFocused = false
    if isFullScreen and isUIOpen then
        local topBarY = vsy
        if WG and WG['topbar'] and WG['topbar'].GetPosition then
            local tbPos = WG['topbar'].GetPosition()
            if tbPos and tbPos[2] then topBarY = tbPos[2] end
        end
        if my <= topBarY then return true end
    end
    return false
end

function widget:KeyPress(key, mods, isRepeat)
    if isSearchFocused then
        if key == 27 then -- ESC
            isSearchFocused = false
            return true
        elseif key == 8 then -- Backspace
            if string.len(searchString) > 0 then
                searchString = string.sub(searchString, 1, -2)
            end
            return true
        elseif key >= 32 and key <= 126 then
            local char = string.char(key)
            if mods and mods.shift then
                char = string.upper(char)
            end
            searchString = searchString .. char
            return true
        end
    end
    return false
end

function widget:MouseWheel(up, value)
    if Spring.IsGUIHidden() then return false end
    if not isUIOpen then return false end
    local mx, my = Spring.GetMouseState()
    local winW = 360 * widgetScale
    local x1 = uiX
    local x2 = uiX + winW
    local y1 = 0
    local y2 = vsy
    
    if isFullScreen then
        local topBarY = vsy
        if WG and WG['topbar'] and WG['topbar'].GetPosition then
            local tbPos = WG['topbar'].GetPosition()
            if tbPos and tbPos[2] then topBarY = tbPos[2] end
        end
        x1 = 0
        x2 = vsx
        y2 = topBarY
    end
    
    if mx >= x1 and mx <= x2 and my >= y1 and my <= y2 then
        local scrollAmt = 28 * widgetScale
        scrollOffset = scrollOffset + (up and -scrollAmt or scrollAmt)
        if currentMaxScroll and scrollOffset > currentMaxScroll then scrollOffset = currentMaxScroll end
        if scrollOffset < 0 then scrollOffset = 0 end
        return true
    end
    return false
end

function widget:MouseMove(mx, my, dx, dy, button)
    if isDraggingLayerSlider and draggingLayerHB then
        local L = blendLayers[activeBlendLayer]
        local t = math.max(0, math.min(1, (mx - draggingLayerHB.trackX1) / (draggingLayerHB.trackX2 - draggingLayerHB.trackX1)))
        local val = t * draggingLayerHB.maxVal
        if draggingLayerAction == "layer_r" then L.r = val
        elseif draggingLayerAction == "layer_g" then L.g = val
        elseif draggingLayerAction == "layer_b" then L.b = val
        elseif draggingLayerAction == "layer_op" then L.opacity = val end
        return true
    end
    if isDraggingSlider and draggingSliderOpt then
        local n = #draggingSliderOpt.vals
        local t = math.max(0, math.min(1, (mx - draggingSliderX1) / (draggingSliderX2 - draggingSliderX1)))
        draggingSliderOpt.idx = math.max(1, math.min(n, math.floor(t * (n - 1) + 0.5) + 1))
        return true
    end
    if isDraggingScroll then
        local dragDy = scrollDragStartY - my
        scrollOffset = scrollDragStartOffset + dragDy * scrollDragRatio
        if currentMaxScroll and scrollOffset > currentMaxScroll then scrollOffset = currentMaxScroll end
        if scrollOffset < 0 then scrollOffset = 0 end
        return true
    end
    if isDragging then 
        if math.abs(mx - dragOffsetX - uiX) > 2 or math.abs(my - dragOffsetY - uiY) > 2 then wasDragged = true end
        uiX = mx - dragOffsetX
        uiY = my - dragOffsetY
        local winW = 360 * widgetScale
        if not isFullScreen then
            local winH = math.min(vsy - 65 * widgetScale, 850 * widgetScale)
            if uiX < 0 then uiX = 0 end
            if uiX > vsx - winW then uiX = vsx - winW end
            if uiY > vsy - 45 * widgetScale then uiY = vsy - 45 * widgetScale end
            if uiY - winH < 15 * widgetScale then uiY = winH + 15 * widgetScale end
        end
        return true 
    end
    if isFullScreen and isUIOpen then
        local topBarY = vsy
        if WG and WG['topbar'] and WG['topbar'].GetPosition then
            local tbPos = WG['topbar'].GetPosition()
            if tbPos and tbPos[2] then topBarY = tbPos[2] end
        end
        if my <= topBarY then return true end
    end
    return false
end

function widget:MouseRelease(mx, my, button)
    if isDraggingLayerSlider then isDraggingLayerSlider = false; draggingLayerHB = nil; return true end
    if isDraggingSlider then isDraggingSlider = false; draggingSliderOpt = nil; return true end
    if isDraggingScroll then isDraggingScroll = false; return true end
    if isDragging then 
        isDragging = false
        if not wasDragged and not isUIOpen then isUIOpen = true end
        return true 
    end
    return false
end

--------------------------------------------------------------------------------
-- SAVE & LOAD SETTINGS
--------------------------------------------------------------------------------
function widget:GetConfigData()
    local data = { uiX = uiX, uiY = uiY, userWidgetScale = userWidgetScale, isUIOpen = isUIOpen, isGUIHidden = isGUIHidden, isCompactMode = isCompactMode, isPerfMode = isPerfMode, favorites = favorites, activeCategory = activeCategory, activeSkyboxIndex = activeSkyboxIndex, activeSkyboxTex = activeSkyboxTex, savedProfiles = savedProfiles, blendLayers = blendLayers, activeBlendLayer = activeBlendLayer, cfgSkybox = {}, cfgEnv = {}, cfgPostFX = {} }
    data.isFullScreen = isFullScreen
    data.activeGroundIndex = activeGroundIndex
    data.groundScaleIdx = fakeGroundOpt.idx
    data.groundBlendIdx = fakeGroundBlendOpt.idx
    for i, v in ipairs(cfgSkybox) do data.cfgSkybox[i] = v.idx end
    for i, v in ipairs(cfgEnv) do data.cfgEnv[i] = v.idx end
    for i, v in ipairs(cfgPostFX) do data.cfgPostFX[i] = v.idx end
    return data
end

function widget:SetConfigData(data)
    if data.uiX ~= nil then uiX = data.uiX end
    if data.uiY ~= nil then uiY = data.uiY end
    if data.userWidgetScale ~= nil then userWidgetScale = data.userWidgetScale end
    if data.isUIOpen ~= nil then isUIOpen = data.isUIOpen end
    if data.isGUIHidden ~= nil then isGUIHidden = data.isGUIHidden end
    if data.isCompactMode ~= nil then isCompactMode = data.isCompactMode end
    if data.isPerfMode ~= nil then isPerfMode = data.isPerfMode end
    if data.isFullScreen ~= nil then isFullScreen = data.isFullScreen end
    if data.favorites ~= nil then favorites = data.favorites end
    if data.savedProfiles ~= nil then savedProfiles = data.savedProfiles end
    if data.activeCategory ~= nil then activeCategory = data.activeCategory end
    if data.activeSkyboxIndex ~= nil then activeSkyboxIndex = data.activeSkyboxIndex end
    if data.activeSkyboxTex ~= nil then activeSkyboxTex = data.activeSkyboxTex; needsColorExtract = true end
    if data.blendLayers ~= nil then blendLayers = data.blendLayers end
    if data.activeBlendLayer ~= nil then activeBlendLayer = data.activeBlendLayer end
    
    if data.activeGroundIndex ~= nil then 
        ScanForGroundTex()
        LoadGroundTex(data.activeGroundIndex)
    end
    if data.groundScaleIdx ~= nil then fakeGroundOpt.idx = math.max(1, math.min(#fakeGroundOpt.vals, data.groundScaleIdx)) end
    if data.groundBlendIdx ~= nil then fakeGroundBlendOpt.idx = math.max(1, math.min(#fakeGroundBlendOpt.vals, data.groundBlendIdx)) end
    
    -- Ensure loaded layers have the new shape/gradIdx properties
    if blendLayers then
        for i = 1, MAX_BLEND_LAYERS do
            if blendLayers[i] then
                if blendLayers[i].r == nil then blendLayers[i].r = 128 end
                if blendLayers[i].g == nil then blendLayers[i].g = 128 end
                if blendLayers[i].b == nil then blendLayers[i].b = 128 end
                if blendLayers[i].opacity == nil then blendLayers[i].opacity = 0.0 end
                if blendLayers[i].shape == nil then blendLayers[i].shape = 0 end
                if blendLayers[i].gradIdx == nil then blendLayers[i].gradIdx = 0 end
                if blendLayers[i].mode == nil then blendLayers[i].mode = 0 end
            end
        end
    end

    if data.cfgSkybox then for i, idx in pairs(data.cfgSkybox) do if cfgSkybox[i] then cfgSkybox[i].idx = math.max(1, math.min(idx, #cfgSkybox[i].vals)) end end end
    if data.cfgEnv then for i, idx in pairs(data.cfgEnv) do if cfgEnv[i] then cfgEnv[i].idx = math.max(1, math.min(idx, #cfgEnv[i].vals)) end end end
    if data.cfgPostFX then for i, idx in pairs(data.cfgPostFX) do if cfgPostFX[i] then cfgPostFX[i].idx = math.max(1, math.min(idx, #cfgPostFX[i].vals)) end end end
end

function widget:TextCommand(command)
    if command:lower() == "extra" or command:lower() == "postp" then
        isGUIHidden = not isGUIHidden
        return true
    end
    return false
end

--------------------------------------------------------------------------------
-- CLEANUP
--------------------------------------------------------------------------------
function widget:Shutdown()
    WG['extrasettings'] = nil
    if WG['guishader'] then 
        WG['guishader'].RemoveRect('extrasettings_bg') 
        WG['guishader'].RemoveRect('extrasettings_fsblur')
    end
    Spring.SendCommands("mapborder 1")
    if Spring.SetSunManualControl then Spring.SetSunManualControl(false) end
    if origLighting and Spring.SetSunLighting then Spring.SetSunLighting(origLighting) end
    if origSunDir and Spring.SetSunDirection then Spring.SetSunDirection(origSunDir[1], origSunDir[2], origSunDir[3]) end
    if origWaterParams and Spring.SetMapRenderingParams then Spring.SetMapRenderingParams(origWaterParams) end
    
    if lastEnvState and lastEnvState.wasFovModified then
        local cs = Spring.GetCameraState()
        if cs and cs.fov and Spring.SetCameraState then cs.fov = 45.0; Spring.SetCameraState(cs) end
    end
    
    if screenCopyTex then gl.DeleteTexture(screenCopyTex) end
    if avgTex then gl.DeleteTexture(avgTex) end
    if shSkybox then shSkybox:Finalize() end
    if shPost then shPost:Finalize() end
    if shGrass then shGrass:Finalize() end
    if fullTexQuad and fullTexQuad.Delete then fullTexQuad:Delete() end
end

function widget:ViewResize()
    vsx, vsy = sp.GetViewGeometry()
    if not vsy or vsy <= 0 then return end
	widgetScale = math.max(0.6, vsy / 1080) * userWidgetScale
	if WG['fonts'] then font2 = WG['fonts'].getFont(2, 1.0) end
    
    if screenCopyTex then gl.DeleteTexture(screenCopyTex) end
    screenCopyTex = gl.CreateTexture(vsx, vsy, { format = GL.RGB8, min_filter = GL.LINEAR, mag_filter = GL.LINEAR, wrap_s = GL.CLAMP_TO_EDGE, wrap_t = GL.CLAMP_TO_EDGE })
    
    if uiY == -1 or uiY > vsy or uiY < 0 then 
        local winW = 360 * widgetScale
        uiX = vsx - winW
        uiY = vsy - 50 * widgetScale 
    end
end
