function string_to_seed(s)
    local h1 = -3750763034362895579  -- 0xCBF29CE484222325 (FNV offset basis)
    local h2 =  1387166160673069295  -- 0x13198A2E03707344 (π-derived, Threefish)

    for i = 1, #s do
        local b = string.byte(s, i)
        h1 = h1 ~ (b * 2654435761)
        h2 = h2 ~ (b * 2246822519)
        h1 = ((h1 << 27) | (h1 >> 37)) * 5 + h2
        h2 = ((h2 << 31) | (h2 >> 33)) * 5 + h1
    end

    -- Finalisation mix
    h1 = h1 ~ h2
    h2 = h2 ~ h1

    h1 = h1 ~ (h1 >> 33)
    h1 = h1 * (-49064778989728563)
    h1 = h1 ~ (h1 >> 33)

    h2 = h2 ~ (h2 >> 33)
    h2 = h2 * (-4265267296055464877)
    h2 = h2 ~ (h2 >> 33)

    return h1, h2
end

TileSet = {}
TileSet.__index = TileSet

function TileSet:new(size)
    local obj = {values = {}, pos = {}, count = size}
    for i = 1, size do
        obj.values[i] = i
        obj.pos[i] = i
    end
    return setmetatable(obj, TileSet)
end

-- Create a new TileSet from a table of values
function TileSet:new_from_table(table_values)
    local obj = {values = {}, pos = {}, count = 0}

    for i, value in ipairs(table_values) do
        -- Skip duplicates, not currently required, but perhaps good to have it there
        if not obj.pos[value] then
            obj.count = obj.count + 1
            obj.values[obj.count] = value
            obj.pos[value] = obj.count
        end
    end

    return setmetatable(obj, TileSet)
end

function TileSet:add(tile_index)
    -- Check if tile is already in the set
    if self.pos[tile_index] then
        return false  -- Already exists
    end

    -- Add to the end of values array
    self.count = self.count + 1
    self.values[self.count] = tile_index
    self.pos[tile_index] = self.count

    return true  -- Successfully added
end

function TileSet:remove(idx)
    local p = self.pos[idx]
    if not p then return end
    local last = self.values[self.count]
    self.values[p] = last
    self.pos[last] = p
    self.pos[idx] = nil
    self.count = self.count - 1
end

function TileSet:shuffle()
    local values = self.values
    local pos = self.pos
    local random = math.random

    for i = self.count, 2, -1 do
        local j = random(i)
        local a, b = values[i], values[j]
        values[i], values[j] = b, a
        pos[a], pos[b] = j, i
    end
end

-- Ultra-fast iterator: eliminate function call overhead entirely
function TileSet:iterate()
    return self.values, self.count  -- Return array and count directly
end

-- Alternative: Traditional iterator (much slower)
function TileSet:iterate_slow()
    local values = self.values
    local i = self.count + 1
    return function()
        i = i - 1
        return values[i]  -- Returns nil when i <= 0
    end
end

-- Direct access method
function TileSet:get_value(index)
    return self.values[index]
end

function TileSet:size()
    return self.count
end

function TileSet:contains(tile_index)
    return self.pos[tile_index] ~= nil
end

function TileSet:get_random()
    if self.count == 0 then return nil end
    return self.values[math.random(1, self.count)]
end

--User input
local map_seed = _debug.use_same_seed and _debug.last_map_seed or math.random(0,999999)
_debug.last_map_seed = map_seed
std_print("\n\n############################################\nMap generation random seed nr: " .. map_seed.."\n############################################\n" )
math.randomseed(map_seed)
map_width=40--100	--20 50 135 100
map_height=30--60	--20 30 65 60
map_width1= map_width + 1
map_width2=map_width + 2
map_height2=map_height + 2
CASTLE_SIZE = 6
all_tiles_count = map_width2 * map_height2
border_tiles_count =  2*(map_width2 + map_height)
randomize_factor=0--0.2 --0; 0.1; 0.5
roads_multiplier=3 --0 means no roads, 1 will make sure there is 1 road between each side/player, any more will just increase the amount
villages_multiplier=1 --roughly the number of villages per side on the map
camp_size=4
do_manmade_terrain=true

fully_randomize = _debug.fully_randomize ~= nil and _debug.fully_randomize --default value, will be set in the code, in the end we probbably will use number of presets anyways (each can be randomized ofc)

forest_grouping_factor = 2 -- 0 for regular randomness, higher parameter means higher parameter for the bell curve

mountain_terrain_portion=30
desert_terrain_portion=50
forest_terrain_portion=40	--doesn't battle with rest
seawater_terrain_portion=0
freshwater_terrain_portion=30
snow_terrain_portion=0		--doesn't battle with rest
swamp_terrain_portion=10
flatland_terrain_portion=120

villages_count = 0

leader_units = {}
units = {}
number_of_sides = #wesnoth.sides

local temperature_adjustment = 15 --For colder/warmer flora
local freeze_point,ford_freeze_point,shallow_water_freeze_point,deep_water_freeze_point

--Tile information
local terrain_type_sets={} --Auto adjusted
local all_tiles={} --Auto adjusted
local border_drain_map = {}
free_decoration_tiles = TileSet:new(all_tiles_count)
adjacency_array={}
iadjacency_array={}	--left, upper corner has index 0
tile_map={}
local tile_info_last_x,tile_info_last_y=0,0
local tile_info_last_base_index=0
local index_tag_count=0 --Auto adjusted
local tile_tags_numbered={} --Auto adjusted
local tile_tags_indices={
	terrain_tag_bitmask=1,
	terrain=2,
	overlay=3,
	item=4,
	height=5,
	water_height=6,
	height_change=7,
	water_height_change=8,
	water_flow=9,
	water_sediment=10,
	water_sediment_change=11,
	temperature=12,
	temperature_air=13,
	rain=14,
	soil_moisture=15,
	steepness=16,
	slope_direction=17,
	is_beach=18,
	rubble=19,
	stone=20,
	forest_type=21
}
local tile_terrain_tag_bits={ --1 << 63 is the limit

	--operational
	block_change=1<<0,
	overlay=1<<1,
	item=1<<2,
	manmade=1<<3,

	--natural terrain
	desert=1<<4,
	grass_dirt=1<<5,
    swamp=1<<6,
	water=1<<7,
	deep_water=1<<8,
	ice=1<<9,
	snow=1<<10,
	mountain=1<<11,
	hill=1<<12,
	flatland=1<<13,
	forest=1<<14,
	beach=1<<15,

	--manmade terrain
	camp=1<<16, --includes keeps
	castle=1<<17,
	keep=1<<18,
	road=1<<19,
	bridge=1<<20,
	village=1<<21,
	camp_adjacent=1<<22,	-- so two camps don't merge
	village_adjacent=1<<23,	-- looks just ugly to have two villages nex to each other in most cases
	oasis=1<<24,
	oasis_close=1<<25,
	lighthouse_close=1<<26,
	paving=1<<27,
	castle_tmp_block_change=1<<28,

	sea = 1<<29
}

--General vars
time = wesnoth.ms_since_init()
map_side_scale = math.max(map_width, map_height) / 50
map_area_scale = all_tiles_count / 1664


all_tiles = {}
border_tiles = {}	--border tiles, on indexes 1-border_tiles_count
border_tiles_index = {}	--returns index of passed border tile (basically a lookup table)

--Flatland vars

--Mountain ranges vars
desert_mountains_chosen=false --Auto adjusted
level_steepness_hills_min=0 --Auto adjusted
level_steepness_mountains_min=0 --Auto adjusted
level_steepness_impassable_mountains_min=0 --Auto adjusted

--Base height vars
map_smoothing_factor = 0.95	--0.35; 0.55; 0.99
map_max_noise_height = 500 + 50 * map_side_scale --10; 800; 1600 Mountains ranges and hills. Creates a more jagged map at high values
map_max_tilt_height = 1000 + 100 * map_side_scale --level_base_land_max-(map_max_noise_height/2)--1275 + 125*map_side_scale --1000; 1275; 1500
map_tilt_angle=0 --Auto adjusted
map_shape_factor_normal_slope=0.2
map_shape_factor_side_hill_isle=0.1
map_shape_factor_side_crater_lake=0.2 --TODO increase for small maps?
map_shape_factor_middle_hill_isle=0.1
map_shape_factor_middle_crater_lake=0.1
map_shape_factor_ridge=0.2
map_shape_factor_valley_river=0.2

--Water vars
level_water_shallow_min=15 --Auto adjusted
level_water_deep_min=60 --Auto adjusted
level_water_ford_min=1.5 --Auto adjusted
local level_sea_surface=0  --Auto adjusted
local water_simulation_iterations = (20+80*map_side_scale)--/2
local water_type=""
local reef_factor=1
local reef_placement_chance=0 --Auto adjusted

--Weather vars
local wind_angle=0 --Auto adjusted
-- max_temperature = math.random(0,20)
local average_rain=0.035/map_side_scale --0.005; 0.02; 0.1
local incoming_air_temp_offset=0 --Auto adjusted

--Dryland vars
level_moisture_desert_max=0 --Auto adjusted
level_moisture_dry_dirt_max=0 --Auto adjusted
level_moisture_dry_grass_max=0 --Auto adjusted
level_moisture_semi_dry_grass_max=0 --Auto adjusted
local dry_terrain_factor=0 --Auto adjusted
local level_beach_value_min=0 --Auto adjusted

--Wetland vars
swamp_sea_height_dif=50 --TODO
level_water_reed_min=1 --Auto adjusted
level_water_mud_min=0.5 --Auto adjusted
level_water_dark_dirt_min=0.8 --Auto adjusted
level_water_regular_dirt_min=0.4 --Auto adjusted

--Forest vars
local is_hot_climate=false --Auto adjusted
local is_autumn=false --Auto adjusted
local forest_avoid_sea_factor=1

--Detailed terrain vars
local water_lilies_factor=0.5
local flowers_factor=0.5
local mushroom_factor=0.5

--Terrain multipliers
mountain_terrain_goal=0 --Auto adjusted
local desert_terrain_goal=0 --Auto adjusted
local forest_terrain_goal=0 --Auto adjusted
local seawater_terrain_goal=0 --Auto adjusted
local freshwater_terrain_goal=0 --Auto adjusted
local snow_terrain_goal=0 --Auto adjusted
local swamp_terrain_goal=0 --Auto adjusted
flatland_terrain_goal=0 --Auto adjusted
local mountain_terrain_factor=0 --Auto adjusted
local desert_terrain_factor=0 --Auto adjusted
local forest_terrain_factor=0 --Auto adjusted
local seawater_terrain_factor=0 --Auto adjusted
local freshwater_terrain_factor=0 --Auto adjusted
local snow_terrain_factor=0 --Auto adjusted
local swamp_terrain_factor=0 --Auto adjusted
local flatland_terrain_factor=0 --Auto adjusted

--Player/AI vars
local map_split_data={} --Auto adjusted
team_1_data={} --Auto adjusted
team_2_data={} --Auto adjusted

local max_castle_villages = 2

--Manmade terrain vars
local road_data={} --Auto adjusted
local road_natural_factor=0.5
local manmade_stage=false --Auto adjusted

local function to_cubic(loc) -- Convert map coordinates to cubic coordinates
    local q = loc.x
    local r = loc.y - (loc.x + (loc.x % 2)) // 2
    local s = -q - r
    return {q = q, r = r, s = s}
end

local function from_cubic(h) -- Convert cubic coordinates back to map coordinates
    local x = h.q
    local y = h.r + (h.q + (h.q % 2)) // 2
    return {x = x, y = y}
end

local function cubic_round(cube) -- Helper function to round cube coordinates
	local rx = math.floor(cube.q + 0.5)
	local ry = math.floor(cube.s + 0.5)
	local rz = math.floor(cube.r + 0.5)

	local x_diff = math.abs(rx - cube.q)
	local y_diff = math.abs(ry - cube.s)
	local z_diff = math.abs(rz - cube.r)

	if x_diff > y_diff and x_diff > z_diff then
		rx = -ry - rz
	elseif y_diff > z_diff then
		ry = -rx - rz
	else
		rz = -rx - ry
	end

	return {q = rx, r = rz, s = ry}
end

local function is_on_map(loc, playable_area) -- if within map boundaries, the map size should be passed, for maximum clarity
    if playable_area and (loc.x < 1 or loc.x > map_width or loc.y < 1 or loc.y > map_height) then
		return false
	elseif loc.x < 0 or loc.x > map_width+1 or loc.y < 0 or loc.y > map_height+1 then
        return false
    end
    return true
end

local function get_dir(i,i2)
	local diff = i - i2
	if diff == map_width2 then
		return 0 -- north
	elseif diff == - map_width2 then
		return 3 --south
	elseif diff == map_width2 + 1 then
		return 5 -- nw
	elseif diff == map_width2 - 1 then
		return 1 -- ne
	elseif diff == -map_width2 + 1 then
		return 4 -- sw
	elseif diff == -map_width2 - 1 then
		return 2 -- se
	else
		if ((i-1)%map_width2)&1==0 then -- i is on the down column
			if i<i2 then
				return 1 -- ne
			else
				return 5 -- nw
			end
		else
			if i<i2 then
				return 2 -- se
			else
				return 4 -- sw
			end
		end
	end
end


local function get_next_in_dir(i,d) --Else returns old location, that is for the use good appraoch, if needed create second function
	local x = (i - 1) % map_width2
	if d == 0 then -- n
		return i - map_width2 > 0 and i - map_width2 or i
	elseif d == 3 then -- s
		return i + map_width2 <= all_tiles_count and i + map_width2 or i
	elseif d == 5 then -- nw
		if x > 0 then
			if x & 1 == 0 then
				return i - 1
			else
				return i - map_width2 > 0 and i - map_width2 - 1 or i
			end
		else
			return i
		end
	elseif d == 1 then-- ne
		if x <= map_width then
			if x & 1 == 0 then
				return i + 1
			else
				return i - map_width2 > 0 and i - map_width2 + 1 or i
			end
		else
			return i
		end
	elseif d == 4 then -- sw
		if x > 0 then
			if x & 1 == 1 then
				return i - 1
			else
				return i + map_width2 <= all_tiles_count and i + map_width2 - 1 or i
			end
		else
			return i
		end
	elseif d == 2 then -- se
		if x <= map_width then
			if x & 1 == 1 then
				return i + 1
			else
				return i + map_width2 <= all_tiles_count and i + map_width2 + 1 or i
			end
		else
			return i
		end
	else
		--Invalid direction
		return i
	end
end

-- n = 0, ne = 1, se = 2, s = 3, sw = 4, nw = 5
local function next_in_dir(i,d) -- else returns nil
	local x = (i - 1) % map_width2
	if d == 0 then -- n
		return i - map_width2 > 0 and i - map_width2
	elseif d == 3 then -- s
		return i + map_width2 <= all_tiles_count and i + map_width2
	elseif d == 5 then -- nw
		if x > 0 then
			if x & 1 == 0 then
				return i - 1
			else
				return i - map_width2 > 0 and i - map_width2 - 1
			end
		else
			return
		end
	elseif d == 1 then-- ne
		if x <= map_width then
			if x & 1 == 0 then
				return i + 1
			else
				return i - map_width2 > 0 and i - map_width2 + 1
			end
		else
			return
		end
	elseif d == 4 then -- sw
		if x > 0 then
			if x & 1 == 1 then
				return i - 1
			else
				return i + map_width2 <= all_tiles_count and i + map_width2 - 1
			end
		else
			return
		end
	elseif d == 2 then -- se
		if x <= map_width then
			if x & 1 == 1 then
				return i + 1
			else
				return i + map_width2 <= all_tiles_count and i + map_width2 + 1
			end
		else
			return
		end
	else
		--Invalid direction
		return
	end
end

local function get_next_tile_in_line(i,i2)
	local diff = i - i2
	if diff == map_width2 then
		if i2 > diff then return i2 - diff end
	elseif diff == - map_width2 then
		if i2 - diff <= all_tiles_count then return i2 - diff end
	elseif diff == map_width2 + 1 then
		if i2%map_width2 ~= 1 then return i2 - 1 end
	elseif diff == map_width2 - 1 then
		if i2%map_width2 ~= 0 then return i2 + 1 end
	elseif diff == -map_width2 + 1 then
		if i2%map_width2 ~= 1 then return i2 - 1 end
	elseif diff == -map_width2 - 1 then
		if i2%map_width2 ~= 0 then return i2 + 1 end
	else
		if ((i-1)%map_width2)&1==0 then -- i is on the down column
			if i<i2 then
				if i2 > map_width2 and i2%map_width2 ~= 0 then return i2 - map_width2 + 1 end
			else
				if i2 > map_width2 and i2%map_width2 ~= 1 then return i2 - map_width2 - 1 end
			end
		else
			if i<i2 then
				if i2 + map_width2 <= all_tiles_count and i2%map_width2 ~= 0 then return i2 + map_width2 + 1 end
			else
				if i2 + map_width2 <= all_tiles_count and i2%map_width2 ~= 1 then return i2 + map_width2 - 1 end
			end
		end
	end
	return false
end


local function iis_on_map(i)
	return i > 0 and i <= all_tiles_count
end

local function is_in_playable_area(i)
	return i > map_width2 and i <= map_width2 * (map_height + 1) and i%map_width2 ~= 1 and i %map_width2 ~= 0
end

adjacent_locations = {}
local function initialize_variables_1()
	for i = 1, all_tiles_count do
		all_tiles[i] = i
	end

	do --declade terrain code-to-tag relations
		terrain_type_sets[1]={["Mv"]=true} --block_change_terrain
		terrain_type_sets[2]={["Eff"]=true, ["Eqf"]=true, ["Eqp"]=true, ["Br|"]=true, ["Br/"]=true, ["Br\\"]=true} --block_change_overlay
		terrain_type_sets[3]={["Mdd"]=true, ["Hd"]=true, ["Dd"]=true} --desert
		terrain_type_sets[4]={["Gg"]=true, ["Gs"]=true, ["Gd"]=true, ["Gll"]=true, ["Rb"]=true, ["Re"]=true, ["Rd"]=true} --grass_dirt
		terrain_type_sets[5]={["Ss"]=true, ["Sm"]=true} --swamp
		terrain_type_sets[6]={["Wog"]=true, ["Wo"]=true, ["Wot"]=true, ["Wwg"]=true, ["Ww"]=true, ["Wwt"]=true, ["Wwf"]=true, ["Wwrg"]=true, ["Wwr"]=true, ["Wwrt"]=true} --water
		terrain_type_sets[7]={["Ai"]=true} --ice
		terrain_type_sets[8]={["Aa"]=true, ["Ha"]=true, ["Ms"]=true} --snow
		terrain_type_sets[9]={["Mm"]=true, ["Md"]=true, ["Ms"]=true, ["Mdd"]=true} --mountain
		terrain_type_sets[10]={["Ha"]=true, ["Hd"]=true, ["Hhd"]=true, ["Hh"]=true} --hill
		terrain_type_sets[11]={["Fet"]=true, ["Feta"]=true, ["Fetd"]=true, ["Feth"]=true, ["Ft"]=true, ["Ftr"]=true, ["Ftd"]=true, ["Ftp"]=true, ["Fts"]=true, ["Fp"]=true, ["Fpa"]=true, ["Fds"]=true, ["Fdf"]=true, ["Fdw"]=true, ["Fda"]=true, ["Fms"]=true, ["Fmf"]=true, ["Fmw"]=true, ["Fma"]=true, ["Qhhf"]=true, ["Qhuf"]=true} --forest
		terrain_type_sets[12]={["Ds"]=true} --beach
		terrain_type_sets[13]={["Ke"]=true, ["Ker"]=true, ["Ket"]=true, ["Kea"]=true, ["Ko"]=true, ["Koa"]=true, ["Kh"]=true, ["Kha"]=true, ["Kv"]=true, ["Kvr"]=true, ["Kva"]=true, ["Kud"]=true, ["Kf"]=true, ["Kfr"]=true, ["Kfa"]=true, ["Khr"]=true, ["Khw"]=true, ["Khs"]=true, ["Kd"]=true, ["Kdr"]=true, ["Kme"]=true, ["Kte"]=true, ["Km"]=true} --keep
		terrain_type_sets[14]={["Ce"]=true, ["Cer"]=true, ["Cea"]=true, ["Co"]=true, ["Coa"]=true, ["Ch"]=true, ["Cha"]=true, ["Cv"]=true, ["Cvr"]=true, ["Cva"]=true, ["Cud"]=true, ["Cf"]=true, ["Cfr"]=true, ["Cfa"]=true, ["Chr"]=true, ["Chw"]=true, ["Chs"]=true, ["Cd"]=true, ["Cdr"]=true, ["Cte"]=true, ["Cme"]=true, ["Cm"]=true} --castle
		terrain_type_sets[15]={["Rr"]=true, ["Rrc"]=true, ["Rrd"]=true, ["Rp"]=true, ["Rra"]=true} --road
		terrain_type_sets[16]={["Wwf"]=true, ["Rb"]=true, ["Re"]=true, ["Rd"]=true} --natural_road
		terrain_type_sets[17]={["Vda"]=true, ["Vdr"]=true, ["Vdt"]=true, ["Vct"]=true, ["Vo"]=true, ["Voa"]=true, ["Vea"]=true, ["Ve"]=true, ["Vh"]=true, ["Vha"]=true, ["Vhr"]=true, ["Vhc"]=true, ["Vwm"]=true, ["Vhca"]=true, ["Vhcr"]=true, ["Vhh"]=true, ["Vhha"]=true, ["Vhhr"]=true, ["Vht"]=true, ["Vd"]=true, ["Vka"]=true, ["Vu"]=true, ["Vud"]=true, ["Vc"]=true, ["Vca"]=true, ["Vl"]=true, ["Vla"]=true, ["Vaa"]=true, ["Vhs"]=true, ["Vm"]=true, ["Vov"]=true} --village
		terrain_type_sets[18]={["Do"]=true}--oasis
		terrain_type_sets[19]={["Wog"]=true, ["Wo"]=true, ["Wot"]=true} --deep water
	end
	 --precalculate adjacency map up to 5 radius range

	for y = 0, map_height+1 do	--TODO keep for debug, but shouldn't be in final version
		local y_part=y*(map_width+2) + 1
		for x = 0, map_width+1 do
			local index = y_part + x--good
			adjacency_array[index]={{},{},{},{},{},{}}
			adjacency_array[index][1]={{x=x,y=y}}
			adjacent_locations[index]={}
			-- local i = (index-1)*6
			-- iadjacency_array[i + 1] = {index} --tile itsefl, range 0
			-- iadjacency_array[i + 2] = {}
			-- iadjacency_array[i + 3] = {}
			-- iadjacency_array[i + 4] = {}
			-- iadjacency_array[i + 5] = {}
			-- iadjacency_array[i + 6] = {}
			local cubic_center = to_cubic({x=x,y=y}) -- Convert center location to cubic coordinates
			for dx = -5, 5 do
				for dy = math.max(-5, -dx - 5), math.min(5, -dx + 5) do
					local dz = -dx - dy
					-- Calculate Manhattan distance in cubic coordinates
					local distance = (math.abs(dx) + math.abs(dy) + math.abs(dz)) / 2
					-- Skip positions outside our min/max range
					if distance >= 1 and distance <= 5 then
						-- Create new cubic location
						local neighbor = {
							q = cubic_center.q + dx,
							r = cubic_center.r + dy,
							s = cubic_center.s + dz
						}
						-- Convert back to map coordinates and add to tiles
						local tile=from_cubic(neighbor)
						if is_on_map(tile) then
							-- table.insert(iadjacency_array[i + math.floor(distance+1.5)], (tile.y * (map_width + 2) + tile.x + 1) )
							table.insert(adjacency_array[index][math.floor(distance+1.5)], tile)
							if distance == 1 then --placeholder --TODO
								table.insert(adjacent_locations[index], (tile.y * (map_width + 2) + tile.x + 1) )
							end
						end
					end
				end
			end
		end
	end

	--TODO for distance 1 maybe use different algorithm? Not a big deal I guess

	-- Main adjacency building loop
	--Could be further micro optimized
	for y = 0, map_height + 1 do
		local y_part = y * map_width2 + 1
		for x = 0, map_width + 1 do
			local index = y_part + x
			local i = (index - 1) * 6

			-- Initialize adjacency arrays
			iadjacency_array[i + 1] = {index} -- tile itself, range 0
			iadjacency_array[i + 2] = {} -- range 1
			iadjacency_array[i + 3] = {} -- range 2
			iadjacency_array[i + 4] = {} -- range 3
			iadjacency_array[i + 5] = {} -- range 4
			iadjacency_array[i + 6] = {} -- range 5

			-- Process each distance ring
			local central_index = i + 1
			local starting_change_y = x&1==0
			for d = 1, 5 do
				local change_y = starting_change_y
				central_index=central_index + 1
				i = index - d * map_width2
				--TODO without perpetual checks, I can cauculate skipping points simply right at the start
				local iter1,iter2,iter3,iter4,iter5,iter6 = d,d,d,d,d,d
				local start1,start2,start3,start4,start5,start6 = 1,1,1,1,1,1
				local skip1,skip4 = false,false
				local skip,angled_skip,straight_skip = 0,0,0
				local skip01,skip12,skip34,skip25 = false,false,false,false
				if d > y then
					skip = d-y
					angled_skip = skip*2 + (change_y and -1 or 0)
					if angled_skip > d then
						straight_skip = skip -((d + (change_y and 1 or 0)) // 2)
						start1 = d + 1
						start2 = straight_skip
						iter5 = d - straight_skip
						iter6 = 0
						skip12 = true
					else
						start1 = angled_skip
						iter6 = d - angled_skip
						skip01 = true
					end
				end
				if y + d >= map_height2 then
					skip = y + d - map_height2 + 1
					angled_skip = skip*2 + (change_y and 0 or -1)
					if angled_skip > d then
						straight_skip = skip - ((d + (change_y and 0 or 1)) // 2)
						iter2 = d - straight_skip
						iter3 = 0
						start4 = d + 1
						start5 = straight_skip
						skip25 = true
					else
						iter3 = d - angled_skip
						start4 = angled_skip
						skip34 = true
					end
				end
				if d > x then
					iter1 = x
					start3 = d - x
					skip1 = true
				end
				if x + d >= map_width2 then
					local steps = map_width2 - x
					iter4 = steps - 1
					start6 = d - steps + 1
					skip4 = true
				end
				if skip01 then
					i = i - start1 + 1 + ((start1 - 1 + (change_y and 1 or 0)) // 2) * map_width2
					if start1 & 1 == 0 then
						change_y = not change_y
					end
				end
				for iter = start1, iter1 do
					if change_y then
						i=i+map_width2
						change_y = false
					else
						change_y = true
					end
					i=i-1
					table.insert(iadjacency_array[central_index], i)
				end
				if skip12 then
					i = i - d + (((d + (change_y and 1 or 0)) // 2) + start2 - 1) * map_width2 --start2 is bit hacky here
					if d & 1 == 1 then
						change_y = not change_y
					end
				end
				if skip1 then
					local max1 = math.max(iter1, start1 - 1)
					local max3 = -d + math.min(start3 - 1, iter3)
					local y_shift = max3 - max1
					i=i+(d-start2+iter2 + ((y_shift+(change_y and 3 or 2)) // 2))*map_width2 + max3 + max1
					if y_shift & 1 == 1 then
						change_y = not change_y
					end
					goto go_right
				end
				for iter = start2, iter2 do
					i=i+map_width2
					table.insert(iadjacency_array[central_index], i)
				end
				::go_right::

				if skip25 then
					i = i + map_width2 + 2 * d
					change_y = not change_y
					goto go_up
				end
				for iter = start3,iter3 do
					if change_y then
						i=i+map_width2
						change_y = false
					else
						change_y = true
					end
					i=i+1
					table.insert(iadjacency_array[central_index], i)
				end
				if skip34 then
					i = i - 1 + map_width2 + (d - iter3) * 2
				else
					change_y = not change_y
				end
				for iter = start4,iter4 do
					if change_y then
						i=i-map_width2
						change_y = false
					else
						change_y = true
					end
					i=i+1
					table.insert(iadjacency_array[central_index], i)
				end
				::go_up::
				if skip4 then
					local max4 = -math.max(iter4, start4-1)
    				local max6 = d - math.min(start6-1,iter6)
					local y_shift = max4-max6
					i=i+(-d+start5 - iter5 - ((y_shift+(change_y and 3 or 2)) // 2))*map_width2+max4+max6
					if y_shift & 1 == 1 then
						change_y = not change_y
					end
					goto go_left
				end
				for iter = start5, iter5 do
					i=i-map_width2
					table.insert(iadjacency_array[central_index], i)
				end
				::go_left::
				for iter = start6,iter6 do
					if change_y then
						i=i-map_width2
						change_y = false
					else
						change_y = true
					end
					i=i-1
					table.insert(iadjacency_array[central_index], i)
				end
			end
		end
	end

	local i = 1
	for iter = 1, border_tiles_count do
		border_tiles[iter] = i
		border_tiles_index[i] = iter
		if i < map_width2 then
			i = i + 1
		elseif i > all_tiles_count - map_width2 + 1 then
			i = i - 1
		elseif i % map_width2 == 0 then
			i = i + map_width2
		else
			i = i - map_width2
		end
	end

end

function multiplied_distance_map(index,multiplier)
	local x,y = (index-1)%map_width2,math.floor((index-1)/map_width2)
	local starting_change_y = x&1==0
	local sqrt = math.sqrt
    local three_fourths = 3/4
	local map = {[index] = 0}
	for d = 1, 1000 do--TODO
		local change_y = starting_change_y
		local i = index - d * map_width2
		local iter1,iter2,iter3,iter4,iter5,iter6 = d,d,d,d,d,d
		local start1,start2,start3,start4,start5,start6 = 1,1,1,1,1,1
		local skip1,skip4 = false,false
		local skip,angled_skip,straight_skip = 0,0,0
		local skip01,skip12,skip34,skip25 = false,false,false,false
		if d > y then
			skip = d-y
			angled_skip = skip*2 + (change_y and -1 or 0)
			if angled_skip > d then
				straight_skip = skip -((d + (change_y and 1 or 0)) // 2)
				start1 = d + 1
				start2 = straight_skip
				iter5 = d - straight_skip
				iter6 = 0
				skip12 = true
			else
				start1 = angled_skip
				iter6 = d - angled_skip
				skip01 = true
			end
		end
		if y + d >= map_height2 then
			skip = y + d - map_height2 + 1
			angled_skip = skip*2 + (change_y and 0 or -1)
			if angled_skip > d then
				straight_skip = skip - ((d + (change_y and 0 or 1)) // 2)
				iter2 = d - straight_skip
				iter3 = 0
				start4 = d + 1
				start5 = straight_skip
				skip25 = true
			else
				iter3 = d - angled_skip
				start4 = angled_skip
				skip34 = true
			end
		end
		if d > x then
			iter1 = x
			start3 = d - x
			skip1 = true
		end
		if x + d >= map_width2 then
			local steps = map_width2 - x
			iter4 = steps - 1
			start6 = d - steps + 1
			skip4 = true
		end
		if skip01 then
			i = i - start1 + 1 + ((start1 - 1 + (change_y and 1 or 0)) // 2) * map_width2
			if start1 & 1 == 0 then
				change_y = not change_y
			end
		end

		local d_inv = 1/d
        local d_mult = d * multiplier

		for iter = start1, iter1 do
			if change_y then
				i=i+map_width2
				change_y = false
			else
				change_y = true
			end
			i=i-1
			local temp = 0.5 - iter * d_inv
			map[i] = d_mult * sqrt(temp * temp + three_fourths)
		end
		if skip12 then
			i = i - d + (((d + (change_y and 1 or 0)) // 2) + start2 - 1) * map_width2 --start2 is bit hacky here
			if d & 1 == 1 then
				change_y = not change_y
			end
		end
		if skip1 then
			local max1 = math.max(iter1,start1-1)
			local max3 = -d + math.min(start3 - 1, iter3)
			local y_shift = max3-max1
			i=i+(d-start2+iter2 + ((y_shift+(change_y and 3 or 2)) // 2))*map_width2 + max3 + max1
			if y_shift & 1 == 1 then
				change_y = not change_y
			end
			goto go_right
		end

		for iter = start2, iter2 do
			i=i+map_width2
			local temp = 0.5 - iter * d_inv
			map[i] = d_mult * sqrt(temp * temp + three_fourths)
		end
		::go_right::

		if skip25 then
			i = i + map_width2 + 2 * d
			change_y = not change_y
			goto go_up
		end
		for iter = start3,iter3 do
			if change_y then
				i=i+map_width2
				change_y = false
			else
				change_y = true
			end
			i=i+1
			local temp = 0.5 - iter * d_inv
			map[i] = d_mult * sqrt(temp * temp + three_fourths)
		end
		if skip34 then
			i = i - 1 + map_width2 + (d - iter3) * 2
		else
			change_y = not change_y
		end

		for iter = start4,iter4 do
			if change_y then
				i=i-map_width2
				change_y = false
			else
				change_y = true
			end
			i=i+1
			local temp = 0.5 - iter * d_inv
			map[i] = d_mult * sqrt(temp * temp + three_fourths)
		end
		::go_up::
		if skip4 then
			local max4 = -math.max(iter4, start4-1)
			local max6 = d - math.min(start6-1,iter6)
			local y_shift = max4-max6
			i=i+(-d+start5 - iter5 - ((y_shift+(change_y and 3 or 2)) // 2))*map_width2+max4+max6
			if y_shift & 1 == 1 then
				change_y = not change_y
			end
			goto go_left
		end
		for iter = start5, iter5 do
			i=i-map_width2
			local temp = 0.5 - iter * d_inv
			map[i] = d_mult * sqrt(temp * temp + three_fourths)
		end
		::go_left::

		for iter = start6,iter6 do
			if change_y then
				i=i-map_width2
				change_y = false
			else
				change_y = true
			end
			i=i-1
			local temp = 0.5 - iter * d_inv
			map[i] = d_mult * sqrt(temp * temp + three_fourths)
		end
	end
	return map
end

local function get_all_directions(index) --TODO ???
	local x,y = (index-1)%map_width2,math.floor((index-1)/map_width2)
	local starting_change_y = x&1==0
	local sqrt = math.sqrt
    local three_fourths = 3/4
	for d = 1, 20 do--TODO
		local change_y = starting_change_y
		local i = index - d * map_width2
		--TODO without perpetual checks, I can cauculate skipping points simply right at the start
		local iter1,iter2,iter3,iter4,iter5,iter6 = d,d,d,d,d,d
		local start1,start2,start3,start4,start5,start6 = 1,1,1,1,1,1
		local skip1,skip4 = false,false
		local skip,angled_skip,straight_skip = 0,0,0
		local skip01,skip12,skip34,skip25 = false,false,false,false
		if d > y then
			skip = d-y
			angled_skip = skip*2 + (change_y and -1 or 0)
			if angled_skip > d then
				straight_skip = skip -((d + (change_y and 1 or 0)) // 2)
				start1 = d + 1
				start2 = straight_skip
				iter5 = d - straight_skip
				iter6 = 0
				skip12 = true
			else
				start1 = angled_skip
				iter6 = d - angled_skip
				skip01 = true
			end
		end
		if y + d >= map_height2 then
			skip = y + d - map_height2 + 1
			angled_skip = skip*2 + (change_y and 0 or -1)
			if angled_skip > d then
				straight_skip = skip - ((d + (change_y and 0 or 1)) // 2)
				iter2 = d - straight_skip
				iter3 = 0
				start4 = d + 1
				start5 = straight_skip
				skip25 = true
			else
				iter3 = d - angled_skip
				start4 = angled_skip
				skip34 = true
			end
		end
		if d > x then
			iter1 = x
			start3 = d - x
			skip1 = true
		end
		if x + d >= map_width2 then
			local steps = map_width2 - x
			iter4 = steps - 1
			start6 = d - steps + 1
			skip4 = true
		end
		if skip01 then
			i = i - start1 + 1 + ((start1 - 1 + (change_y and 1 or 0)) // 2) * map_width2
			if start1 & 1 == 0 then
				change_y = not change_y
			end
		end

		local d_inv = 1/d

		for iter = start1, iter1 do
			if change_y then
				i=i+map_width2
				change_y = false
			else
				change_y = true
			end
			i=i-1
			local temp = 0.5 - iter * d_inv
			-- distance = d * sqrt(temp * temp + three_fourths) --TODO what is this meant for?
		end
		if skip12 then
			i = i - d + (((d + (change_y and 1 or 0)) // 2) + start2 - 1) * map_width2 --start2 is bit hacky here
			if d & 1 == 1 then
				change_y = not change_y
			end
		end
		if skip1 then
			local max1 = math.max(iter1,start1-1)
			local max3 = -d + math.min(start3 - 1, iter3)
			local y_shift = max3-max1
			i=i+(d-start2+iter2 + ((y_shift+(change_y and 3 or 2)) // 2))*map_width2 + max3 + max1
			if y_shift & 1 == 1 then
				change_y = not change_y
			end
			goto go_right
		end

		for iter = start2, iter2 do
			i=i+map_width2
			table.insert(iadjacency_array[index], i)
		end
		::go_right::

		if skip25 then
			i = i + map_width2 + 2 * d
			change_y = not change_y
			goto go_up
		end
		for iter = start3,iter3 do
			if change_y then
				i=i+map_width2
				change_y = false
			else
				change_y = true
			end
			i=i+1
			table.insert(iadjacency_array[index], i)
		end
		if skip34 then
			i = i - 1 + map_width2 + (d - iter3) * 2
		else
			change_y = not change_y
		end

		for iter = start4,iter4 do
			if change_y then
				i=i-map_width2
				change_y = false
			else
				change_y = true
			end
			i=i+1
			table.insert(iadjacency_array[index], i)
		end
		::go_up::
		if skip4 then
			local max4 = -math.max(iter4, start4-1)
			local max6 = d - math.min(start6-1,iter6)
			local y_shift = max4-max6
			i=i+(-d+start5 - iter5 - ((y_shift+(change_y and 3 or 2)) // 2))*map_width2+max4+max6
			if y_shift & 1 == 1 then
				change_y = not change_y
			end
			goto go_left
		end
		for iter = start5, iter5 do
			i=i-map_width2
			table.insert(iadjacency_array[index], i)
		end
		::go_left::

		for iter = start6,iter6 do
			if change_y then
				i=i-map_width2
				change_y = false
			else
				change_y = true
			end
			i=i-1
			table.insert(iadjacency_array[index], i)
		end
	end
end

local function randomize_whole_number(number, factor) --factor 1 means random from 0 to double, 0.5 means from 0.5*value to 1.5*value
	factor = factor or 0
	return math.floor(number * (1 + (math.random() * 2 - 1) * factor) + math.random())
end

local function random_bell_curve(strength) --strength=0 is normal randomness, strength=10 will return numbers very close to 0.5
    local sum=0
	local iterations=1+math.floor(strength)
	local remainder=strength-iterations + 1
	if iterations>0 then
		for i=1,iterations do
			sum=sum+math.random()
		end
	end
	if remainder~=0 then
		sum=sum+(math.random()*remainder)
	end
    return sum/(strength + 1)
end

local function bool_to_int(value)
	return value and 1 or 0
end

local function get_flat_rhombus(index,min_d,max_d)-- TODO may be optimized a lot
	-- Main flat rhombus building loop
	--Could be further micro optimized
	local tiles = {}
	local tiles_index = 0
	if min_d == 0 then
		tiles_index = tiles_index + 1
		tiles[tiles_index] = index
	end

	local x = (index - 1) % map_width2
	local y = (index - 1) // map_width2

	-- Process each distance ring
	local starting_change_y = x&1==0
	for d = min_d * 2, max_d * 2, 2 do
		local change_y = starting_change_y
		local i = index - d/2 * map_width2
		local iter1,iter3,iter4,iter6 = d,d,d,d
		local start1,start3,start4,start6 = 1,1,1,1
		local skip1,skip4 = false,false
		local skip,angled_skip = 0,0
		local skip01,skip34 = false,false
		if d/2 > y then
			skip = d/2-y
			angled_skip = skip*2 + (change_y and -1 or 0)
			start1 = angled_skip
			iter6 = d - angled_skip
			skip01 = true
		end
		if y + d/2 >= map_height2 then
			skip = y + d/2 - map_height2 + 1
			angled_skip = skip*2 + (change_y and 0 or -1)
			iter3 = d - angled_skip
			start4 = angled_skip
			skip34 = true
		end
		if d > x then
			iter1 = x
			start3 = d - x
			skip1 = true
		end
		if x + d >= map_width2 then
			local steps = map_width2 - x
			iter4 = steps - 1
			start6 = d - steps + 1
			skip4 = true
		end
		if skip01 then
			i = i - start1 + 1 + ((start1 - 1 + (change_y and 1 or 0)) // 2) * map_width2
			if start1 & 1 == 0 then
				change_y = not change_y
			end
		end
		for iter = start1, iter1 do
			if change_y then
				i=i+map_width2
				change_y = false
			else
				change_y = true
			end
			i=i-1
			tiles_index = tiles_index + 1
			tiles[tiles_index] = i
		end
		if skip1 then
			local max1 = math.max(iter1,start1-1)
			local max3 = -d + math.min(start3 - 1, iter3)
			local y_shift = max3-max1
			i=i+((y_shift+2*d-2+(change_y and 3 or 2)) // 2)*map_width2 + max3 + max1
			if y_shift & 1 == 1 then
				change_y = not change_y
			end
		end
		for iter = start3,iter3 do
			if change_y then
				i=i+map_width2
				change_y = false
			else
				change_y = true
			end
			i=i+1
			tiles_index = tiles_index + 1
			tiles[tiles_index] = i
		end
		if skip34 then
			i = i - 1 + map_width2 + (d - iter3) * 2
		else
			change_y = not change_y
		end
		for iter = start4,iter4 do
			if change_y then
				i=i-map_width2
				change_y = false
			else
				change_y = true
			end
			i=i+1
			tiles_index = tiles_index + 1
			tiles[tiles_index] = i
		end
		if skip4 then
			local max4 = -math.max(iter4, start4-1)
			local max6 = d - math.min(start6-1,iter6)
			local y_shift = max4-max6
			i=i+((-y_shift-2*d-4+(change_y and 3 or 2)) // 2)*map_width2+max4+max6
			if y_shift & 1 == 1 then
				change_y = not change_y
			end
		end
		for iter = start6,iter6 do
			if change_y then
				i=i-map_width2
				change_y = false
			else
				change_y = true
			end
			i=i-1
			tiles_index = tiles_index + 1
			tiles[tiles_index] = i
		end
	end
	return tiles
end

local function create_priority_queue() --used to sort quicker than lua sorting can
    local heap = {}
	local size = 0

    -- Internal helper: swap elements
    local function swap(i, j)
        heap[i], heap[j] = heap[j], heap[i]
    end

    -- Insert a tile with cost
    local function insert(tile, cost)
        size = size + 1
		heap[size] = {tile = tile, cost = cost}
		local i = size
        while i > 1 do
            local parent = i >> 1
            if heap[parent].cost <= heap[i].cost then break end
            swap(i, parent)
            i = parent
        end
    end

    -- Pop the lowest-cost tile
    local function pop()
        if size == 0 then return nil end

        local top = heap[1]
        heap[1] = heap[size]
        heap[size] = nil
		size = size - 1

        local i = 1
        while true do
            local left = i << 1
            local right = left + 1
            local smallest = i

            if left <= size and heap[left].cost < heap[smallest].cost then
                smallest = left
            end
            if right <= size and heap[right].cost < heap[smallest].cost then
                smallest = right
            end

            if smallest == i then break end
            swap(i, smallest)
            i = smallest
        end

        return top.tile, top.cost
    end

    return {
        insert = insert,
        pop = pop,
        empty = function() return size == 0 end,
		size = function() return size end
    }
end

-- function hex_line(start, finish, include_outside_map)
-- 	-- Convert Wesnoth coordinates to cube coordinates
-- 	-- Get cube coordinates for start and end points
-- 	local cube1 = to_cubic(start)
-- 	local cube2 = to_cubic(finish)
-- 	local locations = {}
-- 	local tile={}

-- 	-- Calculate the number of steps
-- 	local N = math.max(
-- 		math.abs(cube2.q - cube1.q),
-- 		math.abs(cube2.s - cube1.s),
-- 		math.abs(cube2.r - cube1.r)
-- 	)

-- 	for i = 0, N do
-- 		-- Lerp between start and end
-- 		local t = i / N

-- 		tile=from_cubic(cubic_round({
-- 			q = cube1.q + (cube2.q - cube1.q) * t,
-- 			r = cube1.r + (cube2.r - cube1.r) * t,
-- 			s = cube1.s + (cube2.s - cube1.s) * t
-- 		}))
-- 		if include_outside_map or is_on_map(tile) then
-- 			table.insert(locations, tile)
-- 		end
-- 	end
-- 	return locations
-- end

function hex_line(start, finish, include_outside_map, in_indexes) --!!!floating point, this works fine for lines ~600 long (haven't tested longer)
    local cube1 = to_cubic(start)
    local cube2 = to_cubic(finish)

    local locations = {}

    local N = math.max(
        math.abs(cube2.q - cube1.q),
        math.abs(cube2.s - cube1.s),
        math.abs(cube2.r - cube1.r)
    )

    if N == 0 then
        if include_outside_map or is_on_map(start) then
			if in_indexes then
				table.insert(locations, start.x+1+start.y*map_width2)
			else
            	table.insert(locations, {x = start.x, y = start.y})
			end
        end
        return locations
    end

    for i = 0, N do
        -- Use rational arithmetic: (a*(N-i) + b*i) / N
        -- This keeps exact precision until the final division
        local tile = from_cubic(cubic_round({
            q = (cube1.q * (N - i) + cube2.q * i) / N,
            r = (cube1.r * (N - i) + cube2.r * i) / N,
            s = (cube1.s * (N - i) + cube2.s * i) / N
        }))

        if include_outside_map or is_on_map(tile) then
			if in_indexes then
				table.insert(locations, tile.x+1+tile.y*map_width2)
			else
            	table.insert(locations, tile)
			end
        end
    end

    return locations
end

-- function hex_line(start, finish, include_outside_map)
--     local cube1 = to_cubic(start)
--     local cube2 = to_cubic(finish)

--     local locations = {}

--     local N = math.max(
--         math.abs(cube2.q - cube1.q),
--         math.abs(cube2.s - cube1.s),
--         math.abs(cube2.r - cube1.r)
--     )

--     -- Add small nudge to avoid floating point edge cases
--     local nudge_q = 1e-6
--     local nudge_r = 1e-6
--     local nudge_s = -2e-6  -- must sum to 0

--     for i = 0, N do
--         local t = (N == 0) and 0 or (i / N)

--         -- Lerp with nudge
--         local tile = from_cubic(cubic_round({
--             q = cube1.q * (1 - t) + cube2.q * t + nudge_q,
--             r = cube1.r * (1 - t) + cube2.r * t + nudge_r,
--             s = cube1.s * (1 - t) + cube2.s * t + nudge_s
--         }))

--         if include_outside_map or is_on_map(tile) then
--             table.insert(locations, tile)
--         end
--     end

--     return locations
-- end

local function left_hex_line(start, finish)
	-- Calculate direction vector
	local dx = finish.x - start.x
	local dy = finish.y - start.y

	-- Determine the predominant direction
	local direction
	if math.abs(dx) > math.abs(dy) * 2 then
		-- Mostly horizontal
		if dx > 0 then
			direction = "E"  -- East
		else
			direction = "W"  -- West
		end
	elseif dx > 0 then
		if dy > 0 then
			direction = "SE" -- Southeast
		else
			direction = "NE" -- Northeast
		end
	else -- dx <= 0
		if dy > 0 then
			direction = "SW" -- Southwest
		else
			direction = "NW" -- Northwest
		end
	end

	-- Map each direction to its left adjacent hex
	local function get_left_offset(x, y, dir)
		local even = x % 2 == 0
		if dir == "E" then
			return {x = 0, y = -1}      -- North
		elseif dir == "W" then
			return {x = 0, y = 1}       -- South
		elseif dir == "NE" then
			return {x = -1, y = even and 0 or -1}  -- Northwest
		elseif dir == "SE" then
			return {x = -1, y = even and 1 or 0}   -- Southwest
		elseif dir == "SW" then
			return {x = 1, y = even and 1 or 0}    -- Southeast
		elseif dir == "NW" then
			return {x = 1, y = even and 0 or -1}   -- Northeast
		end
	end

	-- Apply the appropriate offset to both points
	local offset1 = get_left_offset(start.x, start.y, direction)
	local offset2 = get_left_offset(finish.x, finish.y, direction)

	return {
		x = start.x + offset1.x,
		y = start.y + offset1.y
	}, {
		x = finish.x + offset2.x,
		y = finish.y + offset2.y
	}
end

local function right_hex_line(start, finish)
	-- Calculate direction vector
	local dx = finish.x - start.x
	local dy = finish.y - start.y

	-- Determine the predominant direction
	local direction
	if math.abs(dx) > math.abs(dy) * 2 then
		-- Mostly horizontal
		if dx > 0 then
			direction = "E"  -- East
		else
			direction = "W"  -- West
		end
	elseif dx > 0 then
		if dy > 0 then
			direction = "SE" -- Southeast
		else
			direction = "NE" -- Northeast
		end
	else -- dx <= 0
		if dy > 0 then
			direction = "SW" -- Southwest
		else
			direction = "NW" -- Northwest
		end
	end

	-- Map each direction to its left adjacent hex
	local function get_right_offset(x, y, dir)
		local even = x % 2 == 0
		if dir == "E" then
			return {x = 0, y = 1}					-- North
		elseif dir == "W" then
			return {x = 0, y = -1}			        -- South
		elseif dir == "NE" then
			return {x = 1, y = even and 1 or 0}  	-- Northwest
		elseif dir == "SE" then
			return {x = 1, y = even and 0 or -1}  	-- Southwest
		elseif dir == "SW" then
			return {x = -1, y = even and 0 or -1}   -- Southeast
		elseif dir == "NW" then
			return {x = -1, y = even and 1 or 0}   	-- Northeast
		end
	end

	-- Apply the appropriate offset to both points
	local offset1 = get_right_offset(start.x, start.y, direction)
	local offset2 = get_right_offset(finish.x, finish.y, direction)

	return {
		x = start.x + offset1.x,
		y = start.y + offset1.y
	}, {
		x = finish.x + offset2.x,
		y = finish.y + offset2.y
	}
end

local function to_cubic2(loc) -- Convert map coordinates to cubic coordinates
    local q = loc[1]
    local r = loc[2] - (loc[1] + (loc[1] % 2)) // 2
    local s = -q - r
    return {q = q, r = r, s = s}
end

function ihex_line(start, finish, include_outside_map) --TODO hex_line on long lines is not straight, this function is probably also affected
	-- Convert Wesnoth coordinates to cube coordinates
	-- Get cube coordinates for start and end points
	local locations = {start}
	local d = ihex_distance(start, finish)

	local sq = (start - 1) % map_width2
    local sr = (start - 1) // map_width2 - (sq + (sq % 2)) // 2
    local ss = -sq - sr

	local fq = (finish - 1) % map_width2
    local fr = (finish - 1) // map_width2 - (fq + (fq % 2)) // 2
    local fs = -fq - fr

	for i = 1, d do
		-- Lerp between start and end
		local t = i / d

		local q = sq + (fq - sq) * t
		local r = sr + (fr - sr) * t
		local s = ss + (fs - ss) * t

		local rx = math.floor(q + 0.5)
		local ry = math.floor(s + 0.5)
		local rz = math.floor(r + 0.5)

		local x_diff = math.abs(rx - q)
		local y_diff = math.abs(ry - s)
		local z_diff = math.abs(rz - r)

		if x_diff > y_diff and x_diff > z_diff then
			rx = -ry - rz
		elseif y_diff > z_diff or (y_diff + 0.000000000001 > z_diff and sq % 2 == 1) then --0.0 ... 001 is due to 8 * 1e-16 error, number so small, that angles won't get close to it
			ry = -rx - rz
		else
			rz = -rx - ry
		end

		q = rx
		r = rz
		s = ry

		local x = q
    	local y = r + (q + (q % 2)) // 2

		local tile = x + 1 + y * map_width2
		--todo up and down borders, change the neutral tendency accordingly :D
		table.insert(locations, tile)
	end
	return locations
end

local function get_adjacant_in_direction(tile, dir) -- Dir: 1=N, 2=NE, 3=SE, 4=S, 5=SW, 6=NW
	local parity = tile.x % 2
	local directions = {
		[0] = { -- even column
			{0, -1},  -- N
			{1, 0},  -- NE
			{1,  1},  -- SE
			{0,  1},  -- S
			{-1, 1},  -- SW
			{-1, 0}, -- NW
		},
		[1] = { -- odd column
			{0, -1},  -- N
			{1,  -1},  -- NE
			{1,  0},  -- SE
			{0,  1},  -- S
			{-1, 0},  -- SW
			{-1, -1},  -- NW
		}
	}
	local offset = directions[parity][dir]
	return {x=tile.x + offset[1], y=tile.y + offset[2]}
end

--MERGE See how cashing actually works
--USE get_adjacent_tiles too
local function get_ring(center, min, max) -- Get hexagonal ring of tiles between min and max distance
    local center_index=center.y*(map_width+2)+center.x+1
	local tiles = {}
	local tiles_out = 0

	for radius = min + 1, math.min(5, max) + 1 do
		if adjacency_array[center_index][radius] then
			table.move(adjacency_array[center_index][radius], 1, #adjacency_array[center_index][radius], #tiles + 1, tiles)
		end
	end

	if max>5 then -- radius over 5 are not pre-calculated
		local cubic_center = to_cubic(center) -- Convert center location to cubic coordinates
		for dx = -max, max do
			for dy = math.max(-max, -dx-max), math.min(max, -dx+max) do
				local dz = -dx - dy
				-- Calculate Manhattan distance in cubic coordinates
				local distance = (math.abs(dx) + math.abs(dy) + math.abs(dz)) / 2
				-- Skip positions outside our min/max range
				if distance > 5 and distance <= max then
					-- Create new cubic location
					local neighbor = {
						q = cubic_center.q + dx,
						r = cubic_center.r + dy,
						s = cubic_center.s + dz
					}
					-- Convert back to map coordinates and add to tiles
					local tile=from_cubic(neighbor)
					if is_on_map(tile) then
						table.insert(tiles, tile)
					else
						tiles_out = tiles_out + 1
					end
				end
			end
		end
	end

    return tiles,tiles_out
end

local function iget_ring(i, min, max)
	local tiles = {}

	for radius = min,math.min(5, max) do
		local index = (i - 1) * 6 + radius + 1
		if iadjacency_array[index] then
			table.move(iadjacency_array[index], 1, #iadjacency_array[index], #tiles + 1, tiles)
		-- else
		-- 	std_print("iget_ring not possible for i: "..i.."   radius: "..radius)
		end
	end
    return tiles
end

local function get_ring_out(center, min, max) -- Get hexagonal ring of tiles between min and max distance
    local tiles = {}
	local tiles_out = 0
    local cubic_center = to_cubic(center) -- Convert center location to cubic coordinates

    -- Enumerate range in cubic coordinates
    for dx = -max, max do
        for dy = math.max(-max, -dx-max), math.min(max, -dx+max) do
            local dz = -dx - dy
            -- Calculate Manhattan distance in cubic coordinates
            local distance = (math.abs(dx) + math.abs(dy) + math.abs(dz)) / 2
            -- Skip positions outside our min/max range
            if distance >= min and distance <= max then
                -- Create new cubic location
                local neighbor = {
                    q = cubic_center.q + dx,
                    r = cubic_center.r + dy,
                    s = cubic_center.s + dz
                }
                -- Convert back to map coordinates and add to tiles
				local tile=from_cubic(neighbor)
				if is_on_map(tile) then
					table.insert(tiles, tile)
				else
					tiles_out = tiles_out + 1
				end
            end
        end
    end
    return tiles,tiles_out
end

local function get_adjacent_hexes(tile)
	local tile_index=tile.y*map_width2+tile.x+1
	return adjacency_array[tile_index][2]
end

local function hex_distance(hex1, hex2) -- Calculate hexagonal grid distance for flat-topped hexagons
    -- Convert from offset coordinates to cube coordinates
    local q1 = hex1.x
    local r1 = hex1.y - (hex1.x + (hex1.x&1)) / 2
    local s1 = -q1 - r1

    local q2 = hex2.x
    local r2 = hex2.y - (hex2.x + (hex2.x&1)) / 2
    local s2 = -q2 - r2

    -- Calculate Manhattan distance in cube coordinates
    return math.max(math.abs(q1 - q2), math.abs(r1 - r2), math.abs(s1 - s2))
end

--TODO this maybe could be changed to much more effective solution
function ihex_distance(S, F) -- Calculate hexagonal grid distance for flat-topped hexagons
    local s, f = S - 1, F - 1
    local sx, fx = s % map_width2, f % map_width2
    local dx = sx - fx
    local dy = (s - f - dx) / map_width2
	if dx < 0 then dx = -dx end
	if dy < 0 then dy = -dy end

    local y_part = dy - (dx>>1)
	--this is working, found out by observation and patterns, but why does the lower-laid x % 2 == 1 and the upper-placed x % 2 == 0 ... I have no idea
    if s > f then
        y_part = y_part - (sx & 1) * (1 - fx & 1)
    else
        y_part = y_part - (1 - sx & 1) * (fx & 1)
    end

    return (y_part > 0) and (dx + y_part) or dx
end

local function next_on_border_right(i) --extensively tested, works even for 2x2
	if i < map_width2 then
		return i + 1
	elseif i > all_tiles_count - map_width2 + 1 then
		return i - 1
	elseif i % map_width2 == 0 then
		return i + map_width2
	else
		return i - map_width2
	end
end

local function next_on_border_left(i) --extensively tested, works even for 2x2
	if i <= map_width2 and i > 1 then
		return i - 1
	elseif i >= all_tiles_count - map_width2 + 1 and i < all_tiles_count then
		return i + 1
	elseif i % map_width2 == 0 then
		return i - map_width2
	else
		return i + map_width2
	end
end

-- testing command to compare with mainline values
--c=0 for a=1,all_tiles_count do for b=1,all_tiles_count do if ihex_distance(a,b) ~= wesnoth.map.distance_between({index_to_coords(a)},{index_to_coords(b)}) then c=c+1 _,x,y,y2 = ihex_distance(a,b) std_print(a,b,ihex_distance(a,b),"ref "..wesnoth.map.distance_between({index_to_coords(a)},{index_to_coords(b)})) end end end print("errorr count:   "..c)

--return (y_part > 0) and (dx + y_part) or dx, dx, dy, y_part

--local y_part = dy - (dx >> 1) - ((dx%2 == 1 and math.max(S, F) % 2 == 0) and 1 or 0) --this works for even widths of the map

--local y_part = dy - (dx >> 1) - ((dx%2 == 1 and math.max(s+(s // map_width2)*(map_width2 % 2), f+(f // map_width2)*(map_width2 % 2)) % 2 == 1) and 1 or 0)

-- function ihex_distance2(index1, index2) -- Calculate hexagonal grid distance for flat-topped hexagons
-- 	--OLD
--     -- Convert indexes to x,y coordinates
--     local x1 = (index1 - 1) % map_width2
--     local y1 = (index1 - 1) // map_width2

--     local x2 = (index2 - 1) % map_width2
--     local y2 = (index2 - 1) // map_width2

--     -- Convert from offset coordinates to cube coordinates
--     local q1 = x1
--     local r1 = y1 - (x1 + (x1&1)) / 2
--     local s1 = -q1 - r1

--     local q2 = x2
--     local r2 = y2 - (x2 + (x2&1)) / 2
--     local s2 = -q2 - r2

--     -- Calculate Manhattan distance in cube coordinates
--     return math.max(math.abs(q1 - q2), math.abs(r1 - r2), math.abs(s1 - s2))
-- end

local function hex_curved_line(start, finish, curve_number, max_amplitude)
	-- Helper: create random windowed sine waves
	local function generate_windowed_sinuses(n, amplitude_limit)
		local sinuses = {}
		for i = 1, n do
			local amplitude = math.random() * amplitude_limit
			local frequency = math.random() * 3 + 0.5
			local offset = math.random() * 2 * math.pi
			table.insert(sinuses, {amplitude, frequency, offset})
		end
		return sinuses
	end

	-- Helper: convert two hexes into a straight line of hexes
	local function connect_hexes(a, b)
		local line = {}
		local dist = hex_distance(a, b)
		for i = 0, dist do
			local t = dist == 0 and 0 or i / dist
			local aq, ar, as = to_cubic(a).q, to_cubic(a).r, to_cubic(a).s
			local bq, br, bs = to_cubic(b).q, to_cubic(b).r, to_cubic(b).s
			local q = aq + (bq - aq) * t
			local r = ar + (br - ar) * t
			local s = as + (bs - as) * t
			table.insert(line, from_cubic(cubic_round({q = q, r = r, s = s})))
		end
		return line
	end

	local sinuses = generate_windowed_sinuses(curve_number, max_amplitude)

	local cube1 = to_cubic(start)
	local cube2 = to_cubic(finish)

	local dq = cube2.q - cube1.q
	local dr = cube2.r - cube1.r
	local ds = cube2.s - cube1.s

	-- Perpendicular vector
	local perp_q = -dr
	local perp_r = dq
	local perp_s = -(perp_q + perp_r)

	local perp_len = math.sqrt(perp_q^2 + perp_r^2 + perp_s^2)
	if perp_len > 0 then
		perp_q = perp_q / perp_len
		perp_r = perp_r / perp_len
		perp_s = perp_s / perp_len
	else
		perp_q, perp_r, perp_s = 1, -1, 0
	end

	-- Higher step count improves smoothness and avoids gaps
	local steps = math.max(hex_distance(start, finish) * 2, math.ceil(10 + max_amplitude * 4))
	local path = {}
	local last = nil

	for i = 0, steps do
		local t = i / steps

		local wave = 0
		local envelope = math.sin(math.pi * t) -- ensures wave = 0 at t=0 and t=1
		for _, sin_def in ipairs(sinuses) do
			local a, f, o = sin_def[1], sin_def[2], sin_def[3]
			wave = wave + a * envelope * math.sin(math.pi * t * f + o)
		end

		local q = cube1.q + dq * t + wave * perp_q
		local r = cube1.r + dr * t + wave * perp_r
		local s = cube1.s + ds * t + wave * perp_s

		local loc = from_cubic(cubic_round({q = q, r = r, s = s}))

		if last then
			local fill = connect_hexes(last, loc)
			for _, hex in ipairs(fill) do
				if is_on_map(hex) then
					table.insert(path, hex)
				end
			end
		elseif is_on_map(loc) then
			table.insert(path, loc)
		end
		last = loc
	end

	return path
end

--subtraction + division is about 5% faster than integer division
function index_to_coords(i)
	local I = i - 1
	local x = I % map_width2
	return x, (I-x) / map_width2
end



--just helper for debug
function index_to_loc(i)
	local I = i - 1
	local x = I % map_width2
	return {x=x, y=(I-x) / map_width2}
end

--just helper for debug
function loc_to_index(l)
	return l.x+1+l.y*map_width2
end

--just helper for debug
function coords_to_index(x,y)
	return x + 1 + y * map_width2
end


function label(i,l,c)
	local x,y = index_to_coords(i)
	c = c or "100,100,100"
	wesnoth.map.add_label({x=x,y=y,text=l,color=c})
end

function inspect()
	wesnoth.wml_actions.inspect({})
end

local function ihex_curved_line(start, finish, curve_number, max_amplitude)--CONVERT TO full indexes
	-- local start,finish = index_to_coords(istart),index_to_coords(ifinish)
	-- Helper: create random windowed sine waves
	local function generate_windowed_sinuses(n, amplitude_limit)
		local sinuses = {}
		for i = 1, n do
			local amplitude = math.random() * amplitude_limit
			local frequency = math.random() * 3 + 0.5
			local offset = math.random() * 2 * math.pi
			table.insert(sinuses, {amplitude, frequency, offset})
		end
		return sinuses
	end

	-- Helper: convert two hexes into a straight line of hexes
	local function connect_hexes(a, b)
		local line = {}
		local dist = hex_distance(a, b)
		for i = 0, dist do
			local t = dist == 0 and 0 or i / dist
			local aq, ar, as = to_cubic(a).q, to_cubic(a).r, to_cubic(a).s
			local bq, br, bs = to_cubic(b).q, to_cubic(b).r, to_cubic(b).s
			local q = aq + (bq - aq) * t
			local r = ar + (br - ar) * t
			local s = as + (bs - as) * t
			table.insert(line, from_cubic(cubic_round({q = q, r = r, s = s})))
		end
		return line
	end

	local sinuses = generate_windowed_sinuses(curve_number, max_amplitude)

	local cube1 = to_cubic(start)
	local cube2 = to_cubic(finish)

	local dq = cube2.q - cube1.q
	local dr = cube2.r - cube1.r
	local ds = cube2.s - cube1.s

	-- Perpendicular vector
	local perp_q = -dr
	local perp_r = dq
	local perp_s = -(perp_q + perp_r)

	local perp_len = math.sqrt(perp_q^2 + perp_r^2 + perp_s^2)
	if perp_len > 0 then
		perp_q = perp_q / perp_len
		perp_r = perp_r / perp_len
		perp_s = perp_s / perp_len
	else
		perp_q, perp_r, perp_s = 1, -1, 0
	end

	-- Higher step count improves smoothness and avoids gaps
	local steps = math.max(hex_distance(start, finish) * 2, math.ceil(10 + max_amplitude * 4))
	local path = {}
	local last = nil

	for i = 0, steps do
		local t = i / steps

		local wave = 0
		local envelope = math.sin(math.pi * t) -- ensures wave = 0 at t=0 and t=1
		for _, sin_def in ipairs(sinuses) do
			local a, f, o = sin_def[1], sin_def[2], sin_def[3]
			wave = wave + a * envelope * math.sin(math.pi * t * f + o)
		end

		local q = cube1.q + dq * t + wave * perp_q
		local r = cube1.r + dr * t + wave * perp_r
		local s = cube1.s + ds * t + wave * perp_s

		local loc = from_cubic(cubic_round({q = q, r = r, s = s}))

		if last then
			local fill = connect_hexes(last, loc)
			for _, hex in ipairs(fill) do
				if is_on_map(hex) then
					local i = hex.x + 1 + hex.y * map_width2
					table.insert(path, i)
				end
			end
		elseif is_on_map(loc) then
			local i = loc.x + 1 + loc.y * map_width2
			table.insert(path, i)
		end
		last = loc
	end

	return path
end

local function ihex_random_path(start_point,end_point,homing_strength,max_steps) --Why you pass exact enpoints and then pass it beyond map location? the function should be fully converted to indexes, but this half-AI is mess, I'm not sure how to convert it
	if homing_strength>1 then
		homing_strength=1
	elseif homing_strength<0 then
		homing_strength=0
	end
	if not max_steps then
		max_steps=9999
	end
	local path={start_point.x+1+start_point.y*map_width2}
	local current_x,current_y=start_point.x,start_point.y
	local next_pos={}
	local main_angle=0
	local angle_random_offset=0
	local chosen_angle_degree=0
	local old_tile_list={}
	local current_distance=0
	local section_angle=0
	local super_section_angle=0
	local angle_correction=0
	local tile_count=5
	local section_count=5
	local c=0

	for i=1,9999 do

		--Handle new supersection
		if section_count==5 and current_distance>=50 then
			section_count=0
			main_angle=math.atan(end_point.y-current_y, end_point.x-current_x)
			angle_correction=(super_section_angle-main_angle)/2
			angle_random_offset=(random_bell_curve(5*homing_strength)*math.pi-math.pi)*(1-homing_strength) --max +-90 degrees
			super_section_angle=super_section_angle+angle_random_offset+angle_correction
			current_distance=hex_distance({x=current_x, y=current_y}, end_point)
		end

		--Handle new section
		if tile_count==5 and current_distance>=10 then
			section_count=section_count+1
			tile_count=0
			angle_random_offset=(random_bell_curve(5*homing_strength)*(3/2)*math.pi-math.pi)*(1-homing_strength) --max +-135 degrees
			if current_distance<50 then
				current_distance=hex_distance({x=current_x, y=current_y}, end_point)
				main_angle=math.atan(end_point.y-current_y, end_point.x-current_x)
				angle_correction=(section_angle-main_angle)/2
				section_angle=section_angle+angle_random_offset+angle_correction
			else
				section_angle=angle_random_offset+super_section_angle
			end
		end
		tile_count=tile_count+1

		--Handle new tile
		angle_random_offset=(random_bell_curve(5*homing_strength)*2*math.pi-math.pi)*(1-homing_strength) --max +-180 degrees
		if current_distance<10 then
			main_angle=math.atan(end_point.y-current_y, end_point.x-current_x)
			chosen_angle_degree=(angle_random_offset+main_angle)*(180/math.pi)
		else
			chosen_angle_degree=(angle_random_offset+section_angle)*(180/math.pi)
		end

		--set range to 0-360
		chosen_angle_degree=(chosen_angle_degree%360+360)%360

		--get closest hex direction to chosen_angle_degree
		if chosen_angle_degree<180 then
			if chosen_angle_degree<60 then
				next_pos=wesnoth.map.get_direction(current_x, current_y, "se")
			elseif chosen_angle_degree<120 then
				next_pos=wesnoth.map.get_direction(current_x, current_y, "s")
			else
				next_pos=wesnoth.map.get_direction(current_x, current_y, "sw")
			end
		else
			if chosen_angle_degree<240 then
				next_pos=wesnoth.map.get_direction(current_x, current_y, "nw")
			elseif chosen_angle_degree<300 then
				next_pos=wesnoth.map.get_direction(current_x, current_y, "n")
			else
				next_pos=wesnoth.map.get_direction(current_x, current_y, "ne")
			end
		end

		--Add next tile to list
		if is_on_map(next_pos) and not old_tile_list[next_pos.x..","..next_pos.y] then
			table.insert(path,next_pos.x+1+next_pos.y*map_width2)
			old_tile_list[next_pos.x..","..next_pos.y]=0
		end
		current_x,current_y=next_pos.x,next_pos.y

		--Finish point reached
		if i>=max_steps or (current_x==end_point.x and current_y==end_point.y) then
			break
		end
	end

	return path
end

--MERGE look into this further
function index(x,y,tag) --tile_map[index(x,y,"water_height")]
	tile_info_last_base_index=(y*(map_width+2)+x)*index_tag_count
	if tag then
		return tile_info_last_base_index+tile_tags_indices[tag]
	else
		return tile_info_last_base_index
	end
end

function iindex(i,tag) --tile_map[iindex(i,"water_height")]
	tile_info_last_base_index=(i-1)*index_tag_count
	if tag then
		return tile_info_last_base_index+tile_tags_indices[tag]
	else
		return tile_info_last_base_index
	end
end

local function old_smooth_tile_map(tag, iterations, strength, min_dif, max_dif) --TODO
	local TAG = tile_tags_indices[tag]

	iterations = (iterations and iterations >= 0) and iterations or 1
	strength   = (strength and strength >= 0) and strength or 1
	min_dif    = (min_dif and min_dif >= 0) and min_dif or 0
	max_dif    = (max_dif and max_dif >= 0) and max_dif or 0

	local current_array = {}
	local updated_array = {}
	for i = 1, all_tiles_count do
		current_array[i] = tile_map[iindex(i) + TAG]
		updated_array[i] = current_array[i]
	end

	-- Smoothing iterations
	for iter = 1, iterations do
		for i, value in ipairs(current_array) do
			local sum = value
			local neighbors = adjacent_locations[i]

			for _, ni in ipairs(neighbors) do
				sum = sum + current_array[ni]
			end
			local avg = sum / (1 + #neighbors)
			local delta = avg - value
			local charge = delta < 0 and -1 or 1
			local adiff = math.abs(delta)
			local alt = adiff * 0.5 * strength

			-- Clamp to max_dif
			if max_dif ~= 0 and alt > max_dif then
				alt = max_dif + (alt - max_dif) / 10
			end

			-- Threshold with min_dif
			if min_dif ~= 0 and (adiff - alt) < min_dif then
				local leftover = 0
				if adiff > min_dif then
					leftover = adiff - min_dif
					alt = alt - leftover
				end
				alt = alt / 10 + leftover
			end

			updated_array[i] = value + charge * alt
		end

		current_array, updated_array = updated_array, current_array
	end

	-- Copy final values back to tile_map
	for i = 1, all_tiles_count do
		tile_map[iindex(i) + TAG] = current_array[i]
	end
end


--TODO MAY BE REDUNDANT, may be needed
local function smooth_tile_map(tag, iterations, strength) --TODO --MEOW
	local TAG = tile_tags_indices[tag]

	iterations = (iterations and iterations >= 0) and iterations or 1
	strength   = (strength and strength >= 0) and strength or 1

	local current_array = {}
	local updated_array = {}
	for i = 1, all_tiles_count do
		current_array[i] = tile_map[iindex(i) + TAG]
		updated_array[i] = current_array[i]
	end

	-- Smoothing iterations
	for iter = 1, iterations do
		for i, value in ipairs(current_array) do
			local sum = 0
			local neighbors = adjacent_locations[i]

			for _, ni in ipairs(neighbors) do
				sum = sum + current_array[ni]
			end
			updated_array[i] = value + ((sum / #neighbors) - value) * 0.5 * strength
		end

		current_array, updated_array = updated_array, current_array
	end

	-- Copy final values back to tile_map
	for i = 1, all_tiles_count do
		tile_map[iindex(i) + TAG] = current_array[i]
	end
end


local function smooth_tile_map_anchored_border(tag, iterations, strength) --TODO rename
	local TAG = tile_tags_indices[tag]

	iterations = (iterations and iterations >= 0) and iterations or 1
	strength   = (strength and strength >= 0) and strength or 1

	local current_array = {}
	local updated_array = {}
	local border = {}
	for i = 1, all_tiles_count do
		if i > map_width2 and i <= all_tiles_count-map_width2 and i % map_width2 ~= 0 and i % map_width2 ~= 1 then
			current_array[i] = tile_map[iindex(i) + TAG]
			updated_array[i] = current_array[i]
		else
			border[i] = tile_map[iindex(i) + TAG]
		end
	end

	-- Smoothing iterations
	for iter = 1, iterations do
		for i, value in pairs(current_array) do
			local sum = 0

			for _, ni in ipairs(adjacent_locations[i]) do
				sum = sum + (current_array[ni] or border[ni])
			end
			updated_array[i] = value + ((sum / 6) - value) * 0.5 * strength
		end

		current_array, updated_array = updated_array, current_array
	end

	-- Copy final values back to tile_map
	for i, value in pairs(current_array) do
		tile_map[iindex(i) + TAG] = value
	end
end

local function smooth_tile_map_border(tag, iterations)
    local TAG = tile_tags_indices[tag]

    iterations = (iterations and iterations >= 0) and iterations or 1

    local n = 2 * iterations + 1
    local d = 2^(n-1)

    local final = {}
    for i = 1, border_tiles_count do
        local v = 1
        local s = tile_map[iindex(i) + TAG]
        for k = 1, n - 1 do
            v = v * (n - k) // k
            s = s + tile_map[iindex(border_tiles[(i+k-1)%border_tiles_count + 1]) + TAG] * v
        end
        final[(i + iterations - 1)%border_tiles_count + 1] = s / d
    end
    for i = 1, border_tiles_count do
        tile_map[iindex(border_tiles[i]) + TAG] = final[i]
    end

end

local function mode_smooth_tile_map(tag, iterations,radius) --TODO this takes TOO much time
	-- std_print("mode smoothening tile map!  "..os.clock())
	radius = radius or 1
	local TAG = tile_tags_indices[tag]
	iterations = (iterations and iterations >= 0) and iterations or 1

	local current_array = {}
	local updated_array = {}
	for i = 1, all_tiles_count do
		current_array[i] = tile_map[iindex(i) + TAG]
		updated_array[i] = current_array[i]
	end

	-- Smoothing iterations
	for iter = 1, iterations do
		-- std_print("iterating "..iter)
		for i, value in ipairs(current_array) do
			local value_counts = {}
			local neighbors = iget_ring(i,1,radius)

			-- Count current tile value with 0.5 weight
			value_counts[value] = (value_counts[value] or 0) + 0.5

			-- Count neighbor values with full weight
			for _, ni in ipairs(neighbors) do
				local neighbor_value = current_array[ni]
				value_counts[neighbor_value] = (value_counts[neighbor_value] or 0) + 1
			end

			-- Find the most frequent value(s)
			local max_count = 0
			local most_frequent_values = {}

			for val, count in pairs(value_counts) do
				if count > max_count then
					max_count = count
					most_frequent_values = {val}
				elseif count == max_count then
					table.insert(most_frequent_values, val)
				end
			end

			-- Set to random selection from most frequent values
			if #most_frequent_values > 0 then
				local random_index = math.random(1, #most_frequent_values)
				updated_array[i] = most_frequent_values[random_index]
			else
				updated_array[i] = value -- Fallback
			end
		end
		current_array, updated_array = updated_array, current_array
	end

	for i = 1, all_tiles_count do
		tile_map[iindex(i) + TAG] = current_array[i]
	end
end

--THESE TWO FUNCTIONS DO SOMETHING ELSE, AND AREN'T USED RN (smoothening proved better), (both are there for possible future)

local function new_max_flood_map(score_map, iterations, fade, inv_fade) --TODO I believe it can be simplified
--MERGE TODO make a global map, so we don't keep allocating new and new ones
local temp_map={}
	for i = 1, all_tiles_count do
		temp_map[i] = score_map[i]
	end

	if not iterations or iterations<0 then
		iterations=1
	end
	fade = fade or 1
	-- local inv_fade = 1 - fade

    for iter = 1, iterations do
        for i = 1, all_tiles_count do
			local max = math.mininteger
			for u, i2 in ipairs(adjacent_locations[i]) do
				if temp_map[i2] > max then
					max = temp_map[i2]
				end
			end
			if temp_map[i] > max then
				temp_map[i] = max * inv_fade + temp_map[i] * fade
			else
				temp_map[i] = max * fade + temp_map[i] * inv_fade
			end
        end
    end
	for i = 1, all_tiles_count do
		score_map[i] = temp_map[i]
	end
	return score_map
end

local function old_max_flood_map(score_map, iterations, fade) --TODO I believe it can be simplified
--MERGE TODO make a gbobal map, so we don't keep allocating new and new ones
    local temp_map={}

	if not iterations or iterations<0 then
		iterations=1
	end
	fade = fade or 1

    for iter = 1, iterations do
        for i = 1, all_tiles_count do
			if score_map[i] then
				local max = score_map[i]

				for u, i2 in ipairs(adjacent_locations[i]) do
					if score_map[i2] > max then
						max = score_map[i2]
					end
				end

				temp_map[i] = math.max(score_map[i], max * fade)
			end
        end

		for i = 1, all_tiles_count do
			if score_map[i] then
				score_map[i] = temp_map[i]
			end
        end
    end

    return score_map
end

local function ismooth_map(score_map, iterations, strength, min_dif, max_dif) --TODO I believe it can be simplified - yeah, a lot
--MERGE TODO use a global temp_map

    local temp_map={}
	local average_dif=0
	local alteration=0

	if not iterations or iterations<0 then
		iterations=1
	end
	if not strength or strength<0 then
		strength=1 -- A factor for how much change should happen on each pass
	end
	if not min_dif or min_dif<0 then
		min_dif=0 -- A minimum value for how close a value is allowed to get to the nearby average
	end
	if not max_dif or max_dif<0 then
		max_dif=0 -- A maximum value for how rapidly a value will approach the nearby average
	end

    -- Perform smoothing iterations
    for iter = 1, iterations do
        -- In each iteration, read from score_map and write to temp_map
        for i = 1, all_tiles_count do
			if score_map[i] then
				local adjacent_cells = adjacent_locations[i] --MERGE direct access to the adjacency array
				local sum = score_map[i]
				local count = 1

				-- Add up all adjacent cell values
				for _, i2 in ipairs(adjacent_cells) do
					sum = sum + score_map[i2]
					count = count + 1
				end

				average_dif=(sum/count)-score_map[i] -- Calculate the average
				local charge=1 --plus or minus?
				if average_dif<0 then
					charge=-1
				end
				average_dif=math.abs(average_dif)
				alteration=(average_dif*0.5*strength) -- Set the adjustment
				if max_dif~=0 and max_dif<alteration then --Slow the alteration if it is too big
					alteration=max_dif+(alteration-max_dif)/10
				end
				if min_dif~=0 and min_dif>(average_dif-alteration) then --Slow the alteration if under the min threshold
					local leftover=0
					if average_dif>min_dif then --Get to min treshold if above it
						leftover=average_dif-min_dif
						alteration=alteration-leftover
					end
					alteration=alteration/10+leftover
				end
				temp_map[i]=score_map[i]+charge*alteration
			end
        end

		--Update score map with finished temp map
		for i = 1, all_tiles_count do
			if score_map[i] then
				score_map[i] = temp_map[i]
			end
        end
    end

    return score_map
end

local function smooth_map(score_map, iterations, strength, min_dif, max_dif) --TODO I believe it can be simplified
--MERGE TODO make a 1D map
    local temp_map={}
	local average_dif=0
	local alteration=0

	if not iterations or iterations<0 then
		iterations=1
	end
	if not strength or strength<0 then
		strength=1 -- A factor for how much change should happen on each pass
	end
	if not min_dif or min_dif<0 then
		min_dif=0 -- A minimum value for how close a value is allowed to get to the nearby average
	end
	if not max_dif or max_dif<0 then
		max_dif=0 -- A maximum value for how rapidly a value will approach the nearby average
	end
    for x = 0, map_width + 1 do
        temp_map[x] = {}
    end

    -- Perform smoothing iterations
    for iter = 1, iterations do

        -- In each iteration, read from score_map and write to temp_map
        for x = 0, map_width + 1 do
            for y = 0, map_height + 1 do
				if score_map[x][y] then
					local adjacent_cells = get_ring({x = x, y = y},1,1) --MERGE direct access to the adjacency array
					local sum = score_map[x][y]
					local count = 1

					-- Add up all adjacent cell values
					for _, cell in ipairs(adjacent_cells) do
						local adj_x, adj_y = cell.x, cell.y
						sum = sum + score_map[adj_x][adj_y]
						count = count + 1
					end

					average_dif=(sum/count)-score_map[x][y] -- Calculate the average
					local charge=1 --plus or minus?
					if average_dif<0 then
						charge=-1
					end
					average_dif=math.abs(average_dif)
					alteration=(average_dif*0.5*strength) -- Set the adjustment
					if max_dif~=0 and max_dif<alteration then --Slow the alteration if it is too big
						alteration=max_dif+(alteration-max_dif)/10
					end
					if min_dif~=0 and min_dif>(average_dif-alteration) then --Slow the alteration if under the min threshold
						local leftover=0
						if average_dif>min_dif then --Get to min treshold if above it
							leftover=average_dif-min_dif
							alteration=alteration-leftover
						end
						alteration=alteration/10+leftover
					end
					temp_map[x][y]=score_map[x][y]+charge*alteration
				end
            end
        end

		--Update score map with finished temp map
		for x = 0, map_width + 1 do
            for y = 0, map_height + 1 do
                if score_map[x][y] then
					score_map[x][y] = temp_map[x][y]
				end
            end
        end
    end

    return score_map
end

local function mode_smooth_map(score_map, iterations, radius)
    local temp_map = {}

    if not iterations or iterations < 0 then
        iterations = 1
    end
	radius = radius or 1

    -- Initialize temp_map
    for x = 1, #score_map do
        temp_map[x] = {}
    end

    -- Perform smoothing iterations
    for iter = 1, iterations do
        -- In each iteration, read from score_map and write to temp_map
        for x = 1, #score_map do
            for y = 1, #score_map[x] do
                if score_map[x][y] then
                    local adjacent_cells = get_ring({x = x, y = y}, 1, radius)
                    local value_counts = {}

                    -- Count frequencies of adjacent values (current cell gets 0.5 weight)
                    local current_value = score_map[x][y]
                    value_counts[current_value] = (value_counts[current_value] or 0) + 0.5

                    for _, cell in ipairs(adjacent_cells) do
                        local adj_x, adj_y = cell.x, cell.y
                        if score_map[adj_x] and score_map[adj_x][adj_y] then
                            local adj_value = score_map[adj_x][adj_y]
                            value_counts[adj_value] = (value_counts[adj_value] or 0) + 1
                        end
                    end

                    -- Find the most frequent value(s)
                    local max_count = 0
                    local most_frequent_values = {}

                    for value, count in pairs(value_counts) do
                        if count > max_count then
                            max_count = count
                            most_frequent_values = {value}
                        elseif count == max_count then
                            table.insert(most_frequent_values, value)
                        end
                    end

                    -- Set to random selection from most frequent values
                    if #most_frequent_values > 0 then
                        local random_index = math.random(1, #most_frequent_values)
                        temp_map[x][y] = most_frequent_values[random_index]
                    else
                        temp_map[x][y] = current_value -- Fallback
                    end
                end
            end
        end

        -- Update score_map with finished temp_map
        for x = 1, #score_map do
            for y = 1, #score_map[x] do
                if score_map[x][y] then
                    score_map[x][y] = temp_map[x][y]
                end
            end
        end
    end

    return score_map
end

local function shuffle_array(array) --Fisher-Yates algorithm --TODO should we return array? (doesn't that make a copy of the passed array???)
    for i = #array, 2, -1 do
        local j = math.random(i)
        array[i], array[j] = array[j], array[i]
    end
    return array
end

local function tile_table(x,y)
	local base_index=index(x,y)
	local tile_table={}
	for tag_index,tag in ipairs(tile_tags_numbered) do
		tile_table[tag]=tile_map[base_index+tag_index]
	end
	return tile_table
end

local function tile_tags(x,y)
    local mask=tile_map[index(x,y)+1] --terrain_tag_bitmask is the first one
    local tag_table={}
    for tag,bit in pairs(tile_terrain_tag_bits) do
        if (mask & bit)~=0 then
            tag_table[tag]=true
        end
    end
    return tag_table
end

local function tile_tag_has_any(x, y, ...)
	local mask = tile_map[index(x, y)+1] --terrain_tag_bitmask is the first one
	for i = 1, select("#", ...) do
		local tag = select(i, ...)
		local bit = tile_terrain_tag_bits[tag]
		if bit and (mask & bit) ~= 0 then return true end
	end
	return false
end

local function itile_tags(i)
    local mask=tile_map[iindex(i)+1] --terrain_tag_bitmask is the first one
    local tag_table={}
    for tag,bit in pairs(tile_terrain_tag_bits) do
        if (mask & bit)~=0 then
            tag_table[tag]=true
        end
    end
    return tag_table
end

function itile_tag_has_any(i, ...)
	local mask = tile_map[iindex(i)+1] --terrain_tag_bitmask is the first one
	for i = 1, select("#", ...) do
		local tag = select(i, ...)
		local bit = tile_terrain_tag_bits[tag]
		if bit and (mask & bit) ~= 0 then return true end
	end
	return false
end

function itile_tag_has_all(i, ...)
	local mask = tile_map[iindex(i)+1] --terrain_tag_bitmask is the first one
	for i = 1, select("#", ...) do
		local tag = select(i, ...)
		local bit = tile_terrain_tag_bits[tag]
		if bit and (mask & bit) == 0 then return false end
	end
	return true
end

function itile_tag_has_any_raw(i, check_mask) --uses raw mask, use this for compiled version
    return (tile_map[(i-1)*index_tag_count+1] & check_mask) ~= 0
end

local function set_tile_tag(x,y,tag_name,value) --remove_all as tag_name will set all to false
    local index_2=index(x,y)+1 --terrain_tag_bitmask is the first one
	if tag_name=="remove_all" then
		tile_map[index_2]=0
		return
	end
	local bit=tile_terrain_tag_bits[tag_name]
    local mask=tile_map[index_2] or 0
	if value and (mask & bit) == 0 then
		mask = mask | bit
	elseif not value and (mask & bit) ~= 0 then
		mask = mask & (~bit)
	end
    tile_map[index_2]=mask
end

function iset_tile_tag(i,tag_name,value) --remove_all as tag_name will set all to false
    local index_2=iindex(i)+1 --terrain_tag_bitmask is the first one
	if tag_name=="remove_all" then
		tile_map[index_2]=0
		return
	end
	local bit=tile_terrain_tag_bits[tag_name]
    local mask=tile_map[index_2] or 0
	if value and (mask & bit) == 0 then
		mask = mask | bit
	elseif not value and (mask & bit) ~= 0 then
		mask = mask & (~bit)
	end
    tile_map[index_2]=mask
end

local function stone(num)
	--marble,granite,obsidian,limestone,bluestone,sarsen,sandstone,caliche,slate,quartzite,dolerite,basalt
	local stones = {
        [1]	 = "marble",
        [2]	 = "granite",
        [3]	 = "obsidian",
        [4]	 = "limestone",
        [5]	 = "bluestone",
        [6]	 = "sarsen",
        [7]	 = "sandstone",
        [8]	 = "caliche",
        [9]	 = "slate",
        [10] = "quartzite",
        [11] = "dolerite",
        [12] = "basalt"
    }
	return stones[num]
end

local function submerge_tile_string(x,y,do_partial_submerge, x_offset, y_offset) --the offset will adjust the water line
	local x_offset=x_offset or 0
	local y_offset=y_offset or 0
	local water_height=tile_map[index(x, y, "water_height")]
	local terrain = tile_map[index(x, y, "terrain")]
	local tags=tile_tags(x,y)
	local red,green,blue,fade_speed,fade_offset,total_submerge_opacity = 0,0,0,0,0,0

	local function shallow_water()
		water_height="0.2"
		red,green,blue = -100,-100,-90
		fade_speed = 2.0
		fade_offset = 0.4
		total_submerge_opacity = 50
	end
	local function reed()
		water_height="0.2"
		red,green,blue = -30,30,10
		fade_speed = 5.0
		fade_offset = 0.2
		total_submerge_opacity = 25
	end
	if terrain == "Chw" or terrain == "Cm" or terrain == "Km" or terrain == "Cme" or terrain == "Kme" then
		shallow_water()
	elseif terrain == "Chs" then
		reed()
	elseif water_height >= level_water_deep_min then
		water_height="0.8"
		red,green,blue = -100,-100,-90
		fade_speed = 2.0
		fade_offset = 0.4
		total_submerge_opacity = 10
	elseif water_height >= level_water_shallow_min then
		water_height="0.4"
		red,green,blue = -100,-100,-90
		fade_speed = 2.0
		fade_offset = 0.4
		total_submerge_opacity = 25
	elseif water_height >= level_water_ford_min then
		shallow_water()
	elseif water_height >= level_water_reed_min then
		reed()
	elseif water_height >= level_water_mud_min then
		water_height="0.2"
		red,green,blue = 50,25,0
		fade_speed = 5.0
		fade_offset = 0.4
		total_submerge_opacity = 25
	else
		return ""
	end

	red,green,blue = red/255.0,green/255.0,blue/255.0

	if tags.water or tags.swamp or terrain == "Chw" or terrain == "Cm" or terrain == "Km" or terrain == "Cme" or terrain == "Kme" or terrain == "Chs" then
		if not do_partial_submerge then
			return "~O("..total_submerge_opacity.."%)~CS("..red..","..green..","..blue..")"
		else
			-- image_string=image_string.."~CS(-20,-20,-20)" --darken to make it look wet
			local water_line_string= "y<"..y_offset.."+height*("..0.7-water_height.."-0.4*((abs(x+"..x_offset.."-width/2))^1.9)/((width/2)^1.9))"

			local red_positive = red < 0 and "(-1)*" or ""
			local green_positive = green < 0 and "(-1)*" or ""
			local blue_positive = blue < 0 and "(-1)*" or ""
			return
			"~CHAN(" ..
				"red  	*("..water_line_string.." and 1 or "..red.."+max(min((("..1.0-fade_offset.."-"..red_positive	.."(("..y_offset.."+height*("..0.7-water_height.."-0.4*((abs(x+"..x_offset.."-width/2))^1.9)/((width/2)^1.9)))/height)*"..fade_speed..")+(y*"..fade_speed..")/height*"..red		..") ,"..1+math.max(red		,0).."),"..1+math.min(red	,0)..")),"..
				"green  *("..water_line_string.." and 1 or "..green.."+max(min((("..1.0-fade_offset.."-"..green_positive.."(("..y_offset.."+height*("..0.7-water_height.."-0.4*((abs(x+"..x_offset.."-width/2))^1.9)/((width/2)^1.9)))/height)*"..fade_speed..")+(y*"..fade_speed..")/height*"..green	..") ,"..1+math.max(green	,0).."),"..1+math.min(green	,0)..")),"..
				"blue  	*("..water_line_string.." and 1 or "..blue.."+max(min((("..1.0-fade_offset.."-"..blue_positive	.."(("..y_offset.."+height*("..0.7-water_height.."-0.4*((abs(x+"..x_offset.."-width/2))^1.9)/((width/2)^1.9)))/height)*"..fade_speed..")+(y*"..fade_speed..")/height*"..blue	..") ,"..1+math.max(blue	,0).."),"..1+math.min(blue	,0)..")),"..
				"alpha 	*("..water_line_string.." and 1 or max((("..1.0-fade_offset.."+(("..y_offset.."+height*("..string.format("%.3f", 0.7-water_height).."-0.4*((abs(x+"..x_offset.."-width/2))^1.9)/((width/2)^1.9)))/height)*"..fade_speed..")-(y*"..fade_speed..")/height),0))"..
			")"
		end
	end
	return ""
end

function isubmerge_tile_string(i,do_partial_submerge, x_offset, y_offset) --TODO remove
    local x_offset=x_offset or 0
    local y_offset=y_offset or 0
    local terrain = tile_map[iindex(i, "terrain")]
    local red,green,blue,fade_speed,fade_offset,total_submerge_opacity = 0,0,0,0,0,0
    local water_height

    if terrain == "Chw" or terrain == "Cm" or terrain == "Km" or terrain == "Cme" or terrain == "Kme" or terrain == "Wwf" then --Ford water
        water_height=0.2
        red,green,blue = -60,-60,-50
        fade_speed = 2.0
        fade_offset = 0.3
        total_submerge_opacity = 50
    elseif terrain == "Wwr" or terrain == "Wwrt" or terrain == "Wwrg" then --(Coastal) Reef
        water_height=0.3
        red,green,blue = -60,-60,-50
        fade_speed = 2.0
        fade_offset = 0.3
        total_submerge_opacity = 50
    elseif terrain == "Ww" or terrain == "Wwt" or terrain == "Wwg" then --Shallow water
        water_height=0.4
        red,green,blue = -60,-60,-50
        fade_speed = 2.0
        fade_offset = 0.3
        total_submerge_opacity = 50
    elseif terrain == "Wo" or terrain == "Wot" or terrain == "Wog" then --Deep water
        water_height=0.6
        red,green,blue = -60,-60,-50
        fade_speed = 2.0
        fade_offset = 0.3
        total_submerge_opacity = 50
    elseif terrain == "Sm" then --Mud
        water_height=0.2
        red,green,blue = 20,-5,-30
        fade_speed = 4.0
        fade_offset = 0.6
        total_submerge_opacity = 25
    elseif terrain == "Chs" or terrain == "Ss" then --Reed
        water_height=0.3
        red,green,blue = -60,0,-20
        fade_speed = 5.0
        fade_offset = 0.2
        total_submerge_opacity = 25
    elseif terrain == "Ai" then --Ice
        water_height=0.3
        red,green,blue = 40,40, 60
        fade_speed = 4.0
        fade_offset = 0.6
        total_submerge_opacity = 25
    else
        return ""
    end
	water_height = water_height * 2 * random_bell_curve(10)
    red,green,blue = red/255.0,green/255.0,blue/255.0

    if not do_partial_submerge then
        return "~O("..total_submerge_opacity.."%)~CS("..red..","..green..","..blue..")"
    else
        -- image_string=image_string.."~CS(-20,-20,-20)" --darken to make it look wet
        local water_line_string= "y<"..y_offset.."+height*("..0.7-water_height.."-0.4*((abs(x+"..x_offset.."-width/2))^1.9)/((width/2)^1.9))"

        local red_positive = red < 0 and "(-1)*" or ""
        local green_positive = green < 0 and "(-1)*" or ""
        local blue_positive = blue < 0 and "(-1)*" or ""
        return
        "~CHAN(" ..
            "red  	*("..water_line_string.." and 1 or "..red.."+max(min((("..1.0-fade_offset.."-"..red_positive	.."(("..y_offset.."+height*("..0.7-water_height.."-0.4*((abs(x+"..x_offset.."-width/2))^1.9)/((width/2)^1.9)))/height)*"..fade_speed..")+(y*"..fade_speed..")/height*"..red		..") ,"..1+math.max(red		,0).."),"..1+math.min(red	,0)..")),"..
            "green  *("..water_line_string.." and 1 or "..green.."+max(min((("..1.0-fade_offset.."-"..green_positive.."(("..y_offset.."+height*("..0.7-water_height.."-0.4*((abs(x+"..x_offset.."-width/2))^1.9)/((width/2)^1.9)))/height)*"..fade_speed..")+(y*"..fade_speed..")/height*"..green	..") ,"..1+math.max(green	,0).."),"..1+math.min(green	,0)..")),"..
            "blue  	*("..water_line_string.." and 1 or "..blue.."+max(min((("..1.0-fade_offset.."-"..blue_positive	.."(("..y_offset.."+height*("..0.7-water_height.."-0.4*((abs(x+"..x_offset.."-width/2))^1.9)/((width/2)^1.9)))/height)*"..fade_speed..")+(y*"..fade_speed..")/height*"..blue	..") ,"..1+math.max(blue	,0).."),"..1+math.min(blue	,0)..")),"..
            "alpha 	*("..water_line_string.." and 1 or max((("..1.0-fade_offset.."+(("..y_offset.."+height*("..string.format("%.3f", 0.7-water_height).."-0.4*((abs(x+"..x_offset.."-width/2))^1.9)/((width/2)^1.9)))/height)*"..fade_speed..")-(y*"..fade_speed..")/height),0))"..
        ")"
    end
end

local function dwarven_building(biome,type,lamp,moss,sand,snow) --MERGE update map writing
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	local image = ""
	local p = "scenery/mine_and_door/"
	if biome == "regular" or biome == "" then
		image = p.."mountain_regular.png"..flip
	elseif biome == "dry" then
		image = p.."mountain_dry.png"..flip
	elseif biome == "desert" then
		image = p.."mountain_desert.png"..flip
	elseif biome == "snow" then
		image = p.."mountain_snow.png"..flip
	end

	local function add_on_top(name,lamp,moss,sand,snow)	--TAKES image, p and flip from local scale
		image = image .. "~BLIT("..p..name..".png" ..flip..")"
		if lamp then
			image = image .. "~BLIT("..p..name.."_lamp.png" ..flip..")"
		end
		if moss and math.random() < 0.9 then
			image = image .. "~BLIT("..p..name.."_moss.png" ..flip..")"
		end
		if sand and math.random() < 0.9 then
			image = image .. "~BLIT("..p..name.."_sand.png" ..flip..")"
		end
		if snow and math.random() < 0.95 then
			image = image .. "~BLIT("..p..name.."_snow.png" ..flip..")"
		end
	end

	if type == "mine" then
		add_on_top("mine",lamp,moss,sand,snow)
		local r = math.random()
		if r < 0.05 then
			add_on_top("cart_right",false,moss,sand,snow)
			add_on_top("cart_left",false,moss,sand,snow)
		elseif r < 0.9 then
			if math.random() < 0.5 then
				add_on_top("cart_right",false,moss,sand,snow)
			else
				add_on_top("cart_left",false,moss,sand,snow)
			end
		end
	elseif type == "door" then
		add_on_top("door",lamp,moss,sand,snow)
		if math.random() < 0.75 then
			add_on_top("monument_right",false,moss,sand,snow)
		end
		if math.random() < 0.75 then
			add_on_top("monument_left",false,moss,sand,snow)
		end
	end
	return image
end

local function place_dwarven_building(i,type,damaged) --MERGE update map writing
	local biome
	local sand,snow = false,false
	local moisture = tile_map[iindex(i, "soil_moisture")]
	if tile_map[iindex(i, "temperature")] < freeze_point then
		biome = "snow"
		snow = math.random() < 0.5 + damaged / 2

	elseif tile_map[iindex(i, "steepness")] >= level_steepness_mountains_min then--TODO remove once we change generation of desert/regular mountains
		if desert_mountains_chosen then
			biome = "desert"
			sand = math.random() < 0.5 + damaged / 2
		elseif moisture < level_moisture_semi_dry_grass_max then
			biome = "dry"
		else
			biome = "regular"
		end

	elseif moisture < level_moisture_desert_max or itile_tag_has_any(i, "beach") then
		-- std_print(moisture,level_moisture_desert_max)
		biome = "desert"
		sand = math.random() < 0.5 + damaged / 2
	elseif moisture < level_moisture_semi_dry_grass_max then
		biome = "dry"
	else
		biome = "regular"
	end
	local moss = math.random() < damaged * 2
	if (snow or sand) and math.random() < 0.5 then
		moss = false
	end
	local lamp = math.random() > damaged * 2

	tile_map[iindex(i, "item")] = dwarven_building(biome,type,lamp,moss,sand,snow)
	tile_map[iindex(i, "overlay")] = ""
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
end


local function igenerate_stone_color(stone_type,i)
	local biomes = {
		--not like this, don't make the stones so much whiter, add bit of moss/green for half of stones
		grassland = { -- Subtle variations with less green, more natural limestone/sandstone
			shift = {-5, 10, -10, 5, -10, 10},
			colors = {{190,180,160}, {210,200,180}, {170,160,140}, {200,190,170}, {180,170,150}, {220,210,190}},
			opacity = {5, 15}
		},
		--good
		arid = { -- More orange variety, fewer reds
			shift = {5, 25, -10, 5, -30, -10},
			colors = {{200,130,80}, {220,150,90}, {180,110,70}, {160,80,60}, {240,160,100}, {190,120,75}},
			opacity = {10, 25}
		},
		--good
		frozen = { -- Snow-influenced colors, cooler tones
			shift = {-5, 5, -5, 5, 10, 25},
			colors = {{210,220,240}, {190,200,220}, {230,235,245}, {180,190,210}, {200,210,230}, {220,225,235}},
			opacity = {5, 20}
		},
		--make this between grassland and dry
		semidry = { -- Between grassland and arid
			shift = {0, 15, -5, 10, -15, 5},
			colors = {{180,160,130}, {200,180,150}, {160,140,110}, {190,170,140}, {170,150,120}},
			opacity = {8, 18}
		},

		--make this bit less arid
		dry = { -- Drier than semidry, more weathered
			shift = {5, 20, -5, 10, -20, -5},
			colors = {{160,140,110}, {180,160,130}, {140,120,90}, {170,150,120}, {150,130,100}},
			opacity = {10, 20}
		},
		--a tiny bit too light
		desert = { -- More variety in desert tones
			shift = {10, 30, 5, 20, -20, 0},
			colors = {{240,220,200}, {220,180,140}, {200,160,120}, {240,200,160}, {180,140,100}, {250,230,180}, {210,170,130}, {190,150,110}},
			opacity = {5, 20}
		},

		--not good, rework it's in brown mud
		mud = { -- Near muddy areas, darker and earthier
			shift = {-15, 0, -10, 5, -20, -10},
			colors = {{100,90,70}, {120,110,85}, {80,70,50}, {110,100,75}, {90,80,60}},
			opacity = {5, 15}
		},

		swamp = { -- More bog iron and shale variations
			shift = {-20, -5, -10, 10, -25, -5},
			colors = {{60,40,30}, {80,60,40}, {40,50,30}, {70,80,50}, {50,30,20}, {90,70,50}, {45,55,35}, {65,45,25},{60,100,70}, {80,120,90}, {50,90,60}, {70,110,80}, {40,80,50}, {90,130,100}},
			opacity = {5, 15}
		},
		--good
		shallow_water = { -- Above water part only
			shift = {-10, 10, -5, 15, -5, 20},
			colors = {{140,140,140}, {160,160,160}, {120,140,120}, {180,180,180}, {140,160,140}},
			opacity = {20, 30}
		},
		--good
		sea_water = { -- Above water part only
			shift = {-25, -10, -20, -5, -20, 0},
			colors = {{50,50,50}, {70,70,70}, {180,180,180}, {200,200,200}, {90,90,90}},
			opacity = {25, 35}
		}
	}
	local stone_types = {
		--Fine
		marble = { -- White marble and light stones
			shift = {35, 45, 35, 45, 35, 45},
			colors = {{240,240,240}, {220,220,220}, {250,250,250}, {230,230,230}, {210,210,210}, {245,245,245}},
			opacity = {3, 7}
		},
		--Fine
		granite = { -- Gray granite variations
			shift = {-5, 5, -5, 5, -5, 5},
			colors = {{110,110,110}, {130,130,130}, {90,90,90}, {120,120,120}, {100,100,100}, {140,140,140}},
			opacity = {15, 25}
		},
		--Fine --TODO I disike the name (I can't remember the black stone's name)
		obsidian = { -- Black
			shift = {-35, -25, -35, -25, -35, -25},
			colors = {{40,40,40}, {30,30,30}, {50,50,50}, {35,35,35}, {25,25,25}, {45,45,45}, {20,20,20}, {55,55,55}},
			opacity = {30, 45}
		},
		--Fine
		limestone = { -- Classic limestone variations
			shift = {-5, 5, -5, 5, -7, 3},
			colors = {{200,195,180}, {220,215,200}, {180,175,160}, {210,205,190}, {190,185,170}, {230,225,210}},
			opacity = {8, 18}
		},
		--Fine
		bluestone = { -- Traditional bluestone
			shift = {-20, -10, -15, -5, 15, 20},
			colors = {{80,90,120}, {70,80,110}, {90,100,130}, {60,70,100}, {100,110,140}, {75,85,115}},
			opacity = {5, 10}
		},
		--Fine
		sarsen = { -- Sarsen stone
			shift = {0, 10, -5, 5, -10, 0},
			colors = {{160,150,130}, {180,170,150}, {140,130,110}, {170,160,140}, {150,140,120}, {190,180,160}},
			opacity = {18, 28}
		},
		--Fine
		sandstone = { -- Sandstone
			shift = {5, 15, 0, 12, -15, -5},
			colors = {{180,160,120}, {200,180,140}, {160,140,100}, {190,170,130}, {170,150,110}, {210,190,150}},
			opacity = {8, 18}
		},
		--Fine
		caliche = { -- Calcium carbonate desert crust
			shift = {15, 25, 10, 20, -5, 5},
			colors = {{240,230,210}, {220,210,190}, {250,240,220}, {230,220,200}, {210,200,180}},
			opacity = {8, 18}
		},
		--Fine
		slate = { -- Slate
			shift = {-8, -3, -4, 4, 0, 8},
			colors = {{70,80,90}, {90,100,110}, {60,70,80}, {80,90,100}, {50,60,70}, {100,110,120}},
			opacity = {25, 35}
		},
		--Fine... but use less
		quartzite = { -- Hard quartzite, mostly white/gray
			shift = {5, 15, 5, 15, 5, 15},
			colors = {{220,220,220}, {210,210,210}, {230,230,230}, {215,215,215}, {225,225,225}, {205,205,205}},
			opacity = {8, 18}
		},
		--Fine
		dolerite = { -- Dolerite/diabase
			shift = {-25, -15, -20, -10, -15, -5},
			colors = {{60,70,65}, {80,90,85}, {50,60,55}, {70,80,75}, {40,50,45}, {90,100,95}},
			opacity = {30, 40}
		},
		--Fine
		basalt = { -- Dense basalt
			shift = {-25, -15, -20, -10, -20, -10},
			colors = {{50,55,60}, {70,75,80}, {40,45,50}, {60,65,70}, {80,85,90}},
			opacity = {25, 35}
		}
	}

	local biome
	if i then
		local tags=itile_tags(i)
		local snow = tile_map[iindex(i, "temperature")] < freeze_point
		local water_height = tile_map[iindex(i, "water_height")]
		local moisture = tile_map[iindex(i, "soil_moisture")]
		local terrain = tile_map[iindex(i, "terrain")]
		if snow then
			biome = "snow"
		elseif terrain == "Chw" or terrain == "Cm" or terrain == "Km" or terrain == "Cme" or terrain == "Kme" then
			biome = "shallow_water"
		elseif terrain == "Chs" then
			biome = "reed"
		elseif water_height >= level_water_deep_min and tags.water then
			biome = "deep_water"
		elseif water_height >= level_water_shallow_min and tags.water then
			biome = "shallow_water"
		elseif water_height >= level_water_ford_min and tags.water then
			biome = "ford"
		elseif water_height >= level_water_reed_min  and tags.swamp then
			biome = "reed"
		elseif water_height >= level_water_mud_min and tags.swamp then
			biome = "mud"
		elseif moisture < level_moisture_desert_max then
			biome = "desert"
		elseif moisture < level_moisture_dry_dirt_max then
			biome = "dry"
		elseif moisture < level_moisture_dry_grass_max then
			biome = "dry"
		elseif moisture < level_moisture_semi_dry_grass_max then
			biome = "semidry"
		else
			biome = "grassland"
		end
		--TODO add arid rocks for savannas
	end
	-- wesnoth.map.add_label({x=loc.x,y=loc.y,text=biome})

	local stone = stone_types[stone_type]
	if not stone then return "" end

	local s = stone.shift
	local r_shift = math.random(s[1], s[2])
	local g_shift = math.random(s[3], s[4])
	local b_shift = math.random(s[5], s[6])

	local color = stone.colors[math.random(#stone.colors)]
	local opacity = math.random(stone.opacity[1], stone.opacity[2]) / 100
	local opacity_inv = 1 - opacity

	-- local r_biome_shift,g_biome_shift,b_biome_shift,biome_color,biome_opacity,biome_opacity_inv
	local b = biomes[biome]
	if b then
		local s = b.shift
		local r_biome_shift = math.random(s[1], s[2])
		local g_biome_shift = math.random(s[3], s[4])
		local b_biome_shift = math.random(s[5], s[6])
		local biome_color = b.colors[math.random(#b.colors)]
		local biome_opacity = math.random(b.opacity[1], b.opacity[2]) / 100
		local biome_opacity_inv = 1 - biome_opacity

		return "~CHAN("..
		"max(0,"..biome_opacity_inv.."*("..opacity_inv.."* red   + ".. opacity * color[1].."+"..r_shift..")+"..biome_opacity * biome_color[1].."+"..r_biome_shift.."),"..
		"max(0,"..biome_opacity_inv.."*("..opacity_inv.."* green   + ".. opacity * color[2].."+"..g_shift..")+"..biome_opacity * biome_color[2].."+"..g_biome_shift.."),"..
		"max(0,"..biome_opacity_inv.."*("..opacity_inv.."* blue   + ".. opacity * color[3].."+"..b_shift..")+"..biome_opacity * biome_color[3].."+"..b_biome_shift..") )"

	end

	--TODO add grey wave, it's too computationaly heavy for engine, like this, now
	-- local wave_multiplier = 0.2
	-- local frequency = 15

	-- local sum = math.random()
	-- local wave = sum.." * sin("..math.random(0,355).."+ x * "..math.random(-frequency,frequency).."+ y * "..math.random(-frequency,frequency)..")"
	-- local max_i = math.random(6,9)
	-- for i = 2, max_i do
	-- 	local multiplier = math.random()
	-- 	sum = sum + multiplier
	-- 	wave = wave.."+"..multiplier.." * sin("..math.random(0,355).."+ x * "..math.random(-frequency,frequency).."+ y * "..math.random(-frequency,frequency)..")"
	-- end
	-- wave = wave_multiplier/sum.."*("..wave..")"

	-- return "~CHAN("..
	-- "max(0,"..opacity_inv.."* red   + ".. opacity * color[1].."+"..r_shift.."+ red   *"..wave.."),"..
	-- "max(0,"..opacity_inv.."* green + ".. opacity * color[2].."+"..g_shift.."+ green *"..wave.."),"..
	-- "max(0,"..opacity_inv.."* blue  + ".. opacity * color[3].."+"..b_shift.."+ blue  *"..wave..") )"

	return "~CHAN("..
	"max(0,"..opacity_inv.."* red   + ".. opacity * color[1].."+"..r_shift.."),"..
	"max(0,"..opacity_inv.."* green + ".. opacity * color[2].."+"..g_shift.."),"..
	"max(0,"..opacity_inv.."* blue  + ".. opacity * color[3].."+"..b_shift..") )"

end

local function generate_stone_color(stone_type,loc)
	local biomes = {
		--not like this, don't make the stones so much whiter, add bit of moss/green for half of stones
		grassland = { -- Subtle variations with less green, more natural limestone/sandstone
			shift = {-5, 10, -10, 5, -10, 10},
			colors = {{190,180,160}, {210,200,180}, {170,160,140}, {200,190,170}, {180,170,150}, {220,210,190}},
			opacity = {5, 15}
		},
		--good
		arid = { -- More orange variety, fewer reds
			shift = {5, 25, -10, 5, -30, -10},
			colors = {{200,130,80}, {220,150,90}, {180,110,70}, {160,80,60}, {240,160,100}, {190,120,75}},
			opacity = {10, 25}
		},
		--good
		frozen = { -- Snow-influenced colors, cooler tones
			shift = {-5, 5, -5, 5, 10, 25},
			colors = {{210,220,240}, {190,200,220}, {230,235,245}, {180,190,210}, {200,210,230}, {220,225,235}},
			opacity = {5, 20}
		},
		--make this between grassland and dry
		semidry = { -- Between grassland and arid
			shift = {0, 15, -5, 10, -15, 5},
			colors = {{180,160,130}, {200,180,150}, {160,140,110}, {190,170,140}, {170,150,120}},
			opacity = {8, 18}
		},

		--make this bit less arid
		dry = { -- Drier than semidry, more weathered
			shift = {5, 20, -5, 10, -20, -5},
			colors = {{160,140,110}, {180,160,130}, {140,120,90}, {170,150,120}, {150,130,100}},
			opacity = {10, 20}
		},
		--a tiny bit too light
		desert = { -- More variety in desert tones
			shift = {10, 30, 5, 20, -20, 0},
			colors = {{240,220,200}, {220,180,140}, {200,160,120}, {240,200,160}, {180,140,100}, {250,230,180}, {210,170,130}, {190,150,110}},
			opacity = {5, 20}
		},

		--not good, rework it's in brown mud
		mud = { -- Near muddy areas, darker and earthier
			shift = {-15, 0, -10, 5, -20, -10},
			colors = {{100,90,70}, {120,110,85}, {80,70,50}, {110,100,75}, {90,80,60}},
			opacity = {5, 15}
		},

		swamp = { -- More bog iron and shale variations
			shift = {-20, -5, -10, 10, -25, -5},
			colors = {{60,40,30}, {80,60,40}, {40,50,30}, {70,80,50}, {50,30,20}, {90,70,50}, {45,55,35}, {65,45,25},{60,100,70}, {80,120,90}, {50,90,60}, {70,110,80}, {40,80,50}, {90,130,100}},
			opacity = {5, 15}
		},
		--good
		shallow_water = { -- Above water part only
			shift = {-10, 10, -5, 15, -5, 20},
			colors = {{140,140,140}, {160,160,160}, {120,140,120}, {180,180,180}, {140,160,140}},
			opacity = {20, 30}
		},
		--good
		sea_water = { -- Above water part only
			shift = {-25, -10, -20, -5, -20, 0},
			colors = {{50,50,50}, {70,70,70}, {180,180,180}, {200,200,200}, {90,90,90}},
			opacity = {25, 35}
		}
	}
	local stone_types = {
		--Fine
		marble = { -- White marble and light stones
			shift = {35, 45, 35, 45, 35, 45},
			colors = {{240,240,240}, {220,220,220}, {250,250,250}, {230,230,230}, {210,210,210}, {245,245,245}},
			opacity = {3, 7}
		},
		--Fine
		granite = { -- Gray granite variations
			shift = {-5, 5, -5, 5, -5, 5},
			colors = {{110,110,110}, {130,130,130}, {90,90,90}, {120,120,120}, {100,100,100}, {140,140,140}},
			opacity = {15, 25}
		},
		--Fine --TODO I disike the name (I can't remember the black stone's name)
		obsidian = { -- Black
			shift = {-35, -25, -35, -25, -35, -25},
			colors = {{40,40,40}, {30,30,30}, {50,50,50}, {35,35,35}, {25,25,25}, {45,45,45}, {20,20,20}, {55,55,55}},
			opacity = {30, 45}
		},
		--Fine
		limestone = { -- Classic limestone variations
			shift = {-5, 5, -5, 5, -7, 3},
			colors = {{200,195,180}, {220,215,200}, {180,175,160}, {210,205,190}, {190,185,170}, {230,225,210}},
			opacity = {8, 18}
		},
		--Fine
		bluestone = { -- Traditional bluestone
			shift = {-20, -10, -15, -5, 15, 20},
			colors = {{80,90,120}, {70,80,110}, {90,100,130}, {60,70,100}, {100,110,140}, {75,85,115}},
			opacity = {5, 10}
		},
		--Fine
		sarsen = { -- Sarsen stone
			shift = {0, 10, -5, 5, -10, 0},
			colors = {{160,150,130}, {180,170,150}, {140,130,110}, {170,160,140}, {150,140,120}, {190,180,160}},
			opacity = {18, 28}
		},
		--Fine
		sandstone = { -- Sandstone
			shift = {5, 15, 0, 12, -15, -5},
			colors = {{180,160,120}, {200,180,140}, {160,140,100}, {190,170,130}, {170,150,110}, {210,190,150}},
			opacity = {8, 18}
		},
		--Fine
		caliche = { -- Calcium carbonate desert crust
			shift = {15, 25, 10, 20, -5, 5},
			colors = {{240,230,210}, {220,210,190}, {250,240,220}, {230,220,200}, {210,200,180}},
			opacity = {8, 18}
		},
		--Fine
		slate = { -- Slate
			shift = {-8, -3, -4, 4, 0, 8},
			colors = {{70,80,90}, {90,100,110}, {60,70,80}, {80,90,100}, {50,60,70}, {100,110,120}},
			opacity = {25, 35}
		},
		--Fine... but use less
		quartzite = { -- Hard quartzite, mostly white/gray
			shift = {5, 15, 5, 15, 5, 15},
			colors = {{220,220,220}, {210,210,210}, {230,230,230}, {215,215,215}, {225,225,225}, {205,205,205}},
			opacity = {8, 18}
		},
		--Fine
		dolerite = { -- Dolerite/diabase
			shift = {-25, -15, -20, -10, -15, -5},
			colors = {{60,70,65}, {80,90,85}, {50,60,55}, {70,80,75}, {40,50,45}, {90,100,95}},
			opacity = {30, 40}
		},
		--Fine
		basalt = { -- Dense basalt
			shift = {-25, -15, -20, -10, -20, -10},
			colors = {{50,55,60}, {70,75,80}, {40,45,50}, {60,65,70}, {80,85,90}},
			opacity = {25, 35}
		}
	}

	local biome
	if loc then
		local x,y = loc.x,loc.y
		local tags=tile_tags(x,y)
		local snow = tile_map[index(x, y, "temperature")] < freeze_point
		local water_height = tile_map[index(x, y, "water_height")]
		local moisture = tile_map[index(x, y, "soil_moisture")]
		local terrain = tile_map[index(x, y, "terrain")]
		if snow then
			biome = "snow"
		elseif terrain == "Chw" or terrain == "Cm" or terrain == "Km" or terrain == "Cme" or terrain == "Kme" then
			biome = "shallow_water"
		elseif terrain == "Chs" then
			biome = "reed"
		elseif water_height >= level_water_deep_min and tags.water then
			biome = "deep_water"
		elseif water_height >= level_water_shallow_min and tags.water then
			biome = "shallow_water"
		elseif water_height >= level_water_ford_min and tags.water then
			biome = "ford"
		elseif water_height >= level_water_reed_min  and tags.swamp then
			biome = "reed"
		elseif water_height >= level_water_mud_min and tags.swamp then
			biome = "mud"
		elseif moisture < level_moisture_desert_max then
			biome = "desert"
		elseif moisture < level_moisture_dry_dirt_max then
			biome = "dry"
		elseif moisture < level_moisture_dry_grass_max then
			biome = "dry"
		elseif moisture < level_moisture_semi_dry_grass_max then
			biome = "semidry"
		else
			biome = "grassland"
		end
		--TODO add arid rocks for savannas
	end
	-- wesnoth.map.add_label({x=loc.x,y=loc.y,text=biome})

	local stone = stone_types[stone_type]
	if not stone then return "" end

	local s = stone.shift
	local r_shift = math.random(s[1], s[2])
	local g_shift = math.random(s[3], s[4])
	local b_shift = math.random(s[5], s[6])

	local color = stone.colors[math.random(#stone.colors)]
	local opacity = math.random(stone.opacity[1], stone.opacity[2]) / 100
	local opacity_inv = 1 - opacity

	-- local r_biome_shift,g_biome_shift,b_biome_shift,biome_color,biome_opacity,biome_opacity_inv
	local b = biomes[biome]
	if b then
		local s = b.shift
		local r_biome_shift = math.random(s[1], s[2])
		local g_biome_shift = math.random(s[3], s[4])
		local b_biome_shift = math.random(s[5], s[6])
		local biome_color = b.colors[math.random(#b.colors)]
		local biome_opacity = math.random(b.opacity[1], b.opacity[2]) / 100
		local biome_opacity_inv = 1 - biome_opacity

		return "~CHAN("..
		"max(0,"..biome_opacity_inv.."*("..opacity_inv.."* red   + ".. opacity * color[1].."+"..r_shift..")+"..biome_opacity * biome_color[1].."+"..r_biome_shift.."),"..
		"max(0,"..biome_opacity_inv.."*("..opacity_inv.."* green   + ".. opacity * color[2].."+"..g_shift..")+"..biome_opacity * biome_color[2].."+"..g_biome_shift.."),"..
		"max(0,"..biome_opacity_inv.."*("..opacity_inv.."* blue   + ".. opacity * color[3].."+"..b_shift..")+"..biome_opacity * biome_color[3].."+"..b_biome_shift..") )"

	end

	--TODO add grey wave, it's too computationaly heavy for engine, like this, now
	-- local wave_multiplier = 0.2
	-- local frequency = 15

	-- local sum = math.random()
	-- local wave = sum.." * sin("..math.random(0,355).."+ x * "..math.random(-frequency,frequency).."+ y * "..math.random(-frequency,frequency)..")"
	-- local max_i = math.random(6,9)
	-- for i = 2, max_i do
	-- 	local multiplier = math.random()
	-- 	sum = sum + multiplier
	-- 	wave = wave.."+"..multiplier.." * sin("..math.random(0,355).."+ x * "..math.random(-frequency,frequency).."+ y * "..math.random(-frequency,frequency)..")"
	-- end
	-- wave = wave_multiplier/sum.."*("..wave..")"

	-- return "~CHAN("..
	-- "max(0,"..opacity_inv.."* red   + ".. opacity * color[1].."+"..r_shift.."+ red   *"..wave.."),"..
	-- "max(0,"..opacity_inv.."* green + ".. opacity * color[2].."+"..g_shift.."+ green *"..wave.."),"..
	-- "max(0,"..opacity_inv.."* blue  + ".. opacity * color[3].."+"..b_shift.."+ blue  *"..wave..") )"

	return "~CHAN("..
	"max(0,"..opacity_inv.."* red   + ".. opacity * color[1].."+"..r_shift.."),"..
	"max(0,"..opacity_inv.."* green + ".. opacity * color[2].."+"..g_shift.."),"..
	"max(0,"..opacity_inv.."* blue  + ".. opacity * color[3].."+"..b_shift..") )"

end

local function imonolith(i,stone_type)
	stone_type = stone_type or stone(tile_map[iindex(i, "stone")])
	local monolith = "scenery/monolith"..math.random(1,4)..".png"
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	return monolith..igenerate_stone_color(stone_type,i)..flip..isubmerge_tile_string(i,true, -2.5, math.random(-5,5))
	--local condition = "red > 60 and green > 60 and blue > 60"
	--"~CHAN(if("..condition..", red*1.5, red+30), if("..condition..", green*1.5, green+30), if("..condition..", blue*1.5, blue+30))"
end

local function place_monolith(i,stone_type)
	tile_map[iindex(i, "item")] = imonolith(i,stone_type)
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
	-- wesnoth.map.add_label({x=x,y=y,text=stone_type}) --for debuging --TODO Durzi, you can find the rock types, that you dislike with this... I'm not 100% sure with all of them either... but I was on this for 2 weeks ( x.x ) so I cannot really tell now
end

local function irock(i,stone_type)
	stone_type = stone_type or stone(tile_map[iindex(i, "stone")])
	local rock = "scenery/rock"..math.random(1,4)..".png"
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	return rock..igenerate_stone_color(stone_type,i)..flip..isubmerge_tile_string(i,true, -2.5, math.random(-5,5))
end

local function place_rock(i,stone_type)
	tile_map[iindex(i, "item")] = irock(i,stone_type)
	iupdate_tile_tags(i)
end

local function place_village_ruins(t,i,clear)
	--adobe,tent,orcish,elven,cottage,human,windmill,stone,tropical,drake,cave,dwarven,hut,cabin,igloo,swamp,merfolk
	if clear then
		tile_map[iindex(i, "overlay")] = ""
		tile_map[iindex(i, "item")] = ""
	end

	local v = ""
	local snow = tile_map[iindex(i, "temperature")] < freeze_point
	if t == "orcish" then
		v = "scenery/village_orcish_ruined"
		if snow then
			v = v .. "_snow"
		end
		v = v .. "_"..math.random(1,5)..".png"
	elseif t == "merfolk" then
		v = "scenery/village_merfolk_ruined"
		v = v .. "_"..math.random(1,5)..".png"
	elseif t == "stone" then
		v = "scenery/village_stone_ruined"
		v = v .. "_"..math.random(1,1)..".png"
	elseif t == "tropical" then
		v = "scenery/village_tropical_ruined"
		v = v .. "_"..math.random(1,3)..".png"
	else
		v = "scenery/village-human-burned"..math.random(1,4)..".png"
	end
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	local submerge = t == "merfolk" and "" or isubmerge_tile_string(i,true,0,15)
	tile_map[iindex(i, "item")] = v .. submerge .. flip
	iset_tile_tag(i,"manmade",true)
	iupdate_tile_tags(i)
end

local function village(t,snow,desert,damaged)
	--adobe,tent,orcish,elven,cottage,human,windmill,stone,tropical,drake,cave,dwarven,hut,cabin,igloo,swamp,merfolk
	local v = ""
	if t == "windmill" then
		v = "Vwm"
	elseif t == "tropical" then
		v = "Vht"
	elseif t == "cave" then
		v = "Vu"
	elseif t == "dwarven" then
		v = "Vud"
	elseif t == "igloo" then
		v = "Vaa"
	elseif t == "swamp" then
		v = "Vhs"
	elseif t == "merfolk" then
		v = "Vm"
	elseif t == "adobe" then
		if damaged then
			v = "Vdr"
		else
			v = "Vda"
		end
	elseif t == "tent" then
		if desert then
			v = "Vdt"
		else
			v = "Vct"
		end
	elseif t == "orcish" then
		if snow then
			v = "Voa"
		else
			v = "Vo"
		end
	elseif t == "elven" then
		if snow then
			v = "Vea"
		else
			v = "Ve"
		end
	elseif t == "cottage" then
		if damaged then
			v = "Vhr"
		elseif snow then
			v = "Vha"
		else
			v = "Vh"
		end
	elseif t == "human" then
		if damaged then
			v = "Vhcr"
		elseif snow then
			v = "Vhca"
		else
			v = "Vhc"
		end
	elseif t == "stone" then
		if damaged then
			v = "Vhhr"
		elseif snow then
			v = "Vhha"
		else
			v = "Vhh"
		end
	elseif t == "drake" then
		if snow then
			v = "Vka"
		else
			v = "Vd"
		end
	elseif t == "hut" then
		if snow then
			v = "Vca"
		else
			v = "Vc"
		end
	elseif t == "cabin" then
		if snow then
			v = "Vla"
		else
			v = "Vl"
		end
	end
	return v
end

function iupdate_tile_tags(i,clear_all)
	local index_2=iindex(i)+1 --terrain_tag_bitmask is the first one
	if clear_all then
		tile_map[index_2]=0
	end
    local mask=tile_map[index_2]
	local is_type=false
	local is_flatland=true
	local is_camp=false
	local str_terrain=tile_map[index_2+1] --terrain is the second one
	local str_overlay=tile_map[index_2+2] --overlay is the third one
	local str_item=tile_map[index_2+3] --item is the forth one
	local height = tile_map[index_2+4] --height is the fifth one
	local bit=0

	local function set_bit()
		if is_type and (mask & bit) == 0 then
			mask = mask | bit
		elseif not is_type and (mask & bit) ~= 0 then
			mask = mask & (~bit)
		end
	end

	local function any_adjacant_road_bridge()
		for unused,i2 in ipairs(iget_ring(i,0,1)) do
			if itile_tag_has_any(i2, "road","bridge") then
				return true
			end
		end
		return false
	end

	do --operational tags
		bit=tile_terrain_tag_bits["block_change"]
		is_type=terrain_type_sets[1][str_terrain] or terrain_type_sets[2][str_overlay] or (mask & bit) ~= 0
		set_bit()

		bit=tile_terrain_tag_bits["overlay"]
		if str_overlay~="" then
			is_type=true
		else
			is_type=false
		end
		set_bit()

		bit=tile_terrain_tag_bits["item"]
		if str_item~="" then
			is_type=true
		else
			is_type=false
		end
		set_bit()

		bit=tile_terrain_tag_bits["manmade"]
		if manmade_stage then
			is_type=true
		else
			is_type=false
		end
		set_bit()
	end

	do
		bit=tile_terrain_tag_bits["sea"]
		is_type = height <= level_sea_surface
		set_bit()
	end

	do --terrain tags
		bit=tile_terrain_tag_bits["desert"]
		is_type=terrain_type_sets[3][str_terrain]
		set_bit()

		bit=tile_terrain_tag_bits["grass_dirt"]
		is_type=terrain_type_sets[4][str_terrain]
		set_bit()

		bit=tile_terrain_tag_bits["swamp"]
		is_type=terrain_type_sets[5][str_terrain]
		is_flatland = is_flatland and not is_type
		set_bit()

		bit=tile_terrain_tag_bits["water"]
		is_type=terrain_type_sets[6][str_terrain]
		is_flatland = is_flatland and not is_type
		set_bit()

		bit=tile_terrain_tag_bits["deep_water"]
		is_type=terrain_type_sets[19][str_terrain]
		set_bit()

		bit=tile_terrain_tag_bits["ice"]
		is_type=terrain_type_sets[7][str_terrain]
		is_flatland=is_flatland and not is_type
		set_bit()

		bit=tile_terrain_tag_bits["snow"]
		is_type=terrain_type_sets[8][str_terrain]
		set_bit()

		bit=tile_terrain_tag_bits["mountain"]
		is_type=terrain_type_sets[9][str_terrain]
		is_flatland = is_flatland and not is_type
		set_bit()

		bit=tile_terrain_tag_bits["hill"]
		is_type=terrain_type_sets[10][str_terrain]
		is_flatland = is_flatland and not is_type
		set_bit()

		bit=tile_terrain_tag_bits["flatland"]
		is_type=is_flatland
		set_bit()

		bit=tile_terrain_tag_bits["forest"]
		is_type=terrain_type_sets[11][str_overlay]
		set_bit()

		bit=tile_terrain_tag_bits["beach"]
		is_type=terrain_type_sets[12][str_terrain]
		set_bit()
	end

	if manmade_stage then --manmade tags
		bit=tile_terrain_tag_bits["keep"]
		is_type=terrain_type_sets[13][str_terrain]
		is_camp=is_type
		set_bit()

		bit=tile_terrain_tag_bits["castle"]
		is_type=terrain_type_sets[14][str_terrain]
		is_camp = is_camp or is_type
		set_bit()
		if is_camp then
			is_type = true
			bit=tile_terrain_tag_bits["camp"]
			set_bit()
			bit=tile_terrain_tag_bits["camp_adjacent"]
			set_bit()
			is_type = false
			bit=tile_terrain_tag_bits["paving"]
			set_bit()
		end

		--natural roads are tricky, since we cant tell them apart from dirt/fords
		bit=tile_terrain_tag_bits["road"]
		if terrain_type_sets[15][str_terrain] then
			is_type=true
		elseif terrain_type_sets[16][str_terrain] and any_adjacant_road_bridge() then
			is_type=true
		else
			is_type=false
		end
		set_bit()

		bit=tile_terrain_tag_bits["bridge"]
		is_type=string.find(str_overlay, "B") and not string.find(str_overlay, "Br") and (string.find(str_overlay, "/") or string.find(str_overlay, "\\") or string.find(str_overlay, "|")) and (str_overlay~="Bw|h" and str_overlay~="Bw/h" and str_overlay~="Bw\\h") --has "B", has not "Br"/rail, has direction, is not a bridge connect. -> is bridge
		set_bit()
		bit=tile_terrain_tag_bits["village"]
		is_type=terrain_type_sets[17][str_overlay]
		set_bit()
		if is_type then
			bit=tile_terrain_tag_bits["village_adjacent"]
			set_bit()
		end

		bit=tile_terrain_tag_bits["oasis"]
		is_type=terrain_type_sets[18][str_overlay]
		set_bit()
	end

	tile_map[index_2]=mask --update the terrain_tag_bitmask
end

local function update_tile_tags(x,y,clear_all)
	local index_2=index(x,y)+1 --terrain_tag_bitmask is the first one
	if clear_all then
		tile_map[index_2]=0
	end
    local mask=tile_map[index_2]
	local is_type=false
	local is_flatland=true
	local is_camp=false
	local str_terrain=tile_map[index_2+1] --terrain is the second one
	local str_overlay=tile_map[index_2+2] --overlay is the third one
	local str_item=tile_map[index_2+3] --item is the forth one
	local bit=0

	local function set_bit()
		if is_type and (mask & bit) == 0 then
			mask = mask | bit
		elseif not is_type and (mask & bit) ~= 0 then
			mask = mask & (~bit)
		end
	end

	local function any_adjacant_road_bridge()
		for i,tile in ipairs(get_ring({x=x, y=y},0,1)) do
			if tile_tag_has_any(tile.x, tile.y, "road","bridge") then
				return true
			end
		end
		return false
	end

	do --operational tags
		bit=tile_terrain_tag_bits["block_change"]
		is_type=terrain_type_sets[1][str_terrain] or terrain_type_sets[2][str_overlay] or (mask & bit) ~= 0
		set_bit()

		bit=tile_terrain_tag_bits["overlay"]
		if str_overlay~="" then
			is_type=true
		else
			is_type=false
		end
		set_bit()

		bit=tile_terrain_tag_bits["item"]
		if str_item~="" then
			is_type=true
		else
			is_type=false
		end
		set_bit()

		bit=tile_terrain_tag_bits["manmade"]
		if manmade_stage then
			is_type=true
		else
			is_type=false
		end
		set_bit()
	end

	do --terrain tags
		bit=tile_terrain_tag_bits["desert"]
		is_type=terrain_type_sets[3][str_terrain]
		set_bit()

		bit=tile_terrain_tag_bits["grass_dirt"]
		is_type=terrain_type_sets[4][str_terrain]
		set_bit()

		bit=tile_terrain_tag_bits["swamp"]
		is_type=terrain_type_sets[5][str_terrain]
		is_flatland = is_flatland and not is_type
		set_bit()

		bit=tile_terrain_tag_bits["water"]
		is_type=terrain_type_sets[6][str_terrain]
		is_flatland = is_flatland and not is_type
		set_bit()

		bit=tile_terrain_tag_bits["ice"]
		is_type=terrain_type_sets[7][str_terrain]
		is_flatland=is_flatland and not is_type
		set_bit()

		bit=tile_terrain_tag_bits["snow"]
		is_type=terrain_type_sets[8][str_terrain]
		set_bit()

		bit=tile_terrain_tag_bits["mountain"]
		is_type=terrain_type_sets[9][str_terrain]
		is_flatland = is_flatland and not is_type
		set_bit()

		bit=tile_terrain_tag_bits["hill"]
		is_type=terrain_type_sets[10][str_terrain]
		is_flatland = is_flatland and not is_type
		set_bit()

		bit=tile_terrain_tag_bits["flatland"]
		is_type=is_flatland
		set_bit()

		bit=tile_terrain_tag_bits["forest"]
		is_type=terrain_type_sets[11][str_overlay]
		set_bit()

		bit=tile_terrain_tag_bits["beach"]
		is_type=terrain_type_sets[12][str_terrain]
		set_bit()
	end

	if manmade_stage then --manmade tags
		bit=tile_terrain_tag_bits["keep"]
		is_type=terrain_type_sets[13][str_terrain]
		is_camp=is_type
		set_bit()

		bit=tile_terrain_tag_bits["castle"]
		is_type=terrain_type_sets[14][str_terrain]
		is_camp = is_camp or is_type
		set_bit()
		if is_camp then
			is_type = true
			bit=tile_terrain_tag_bits["camp"]
			set_bit()
			bit=tile_terrain_tag_bits["camp_adjacent"]
			set_bit()
		end

		--natural roads are tricky, since we cant tell them apart from dirt/fords
		bit=tile_terrain_tag_bits["road"]
		if terrain_type_sets[15][str_terrain] then
			is_type=true
		elseif terrain_type_sets[16][str_terrain] and any_adjacant_road_bridge() then
			is_type=true
		else
			is_type=false
		end
		set_bit()

		bit=tile_terrain_tag_bits["bridge"]
		is_type=string.find(str_overlay, "B") and not string.find(str_overlay, "Br") and (string.find(str_overlay, "/") or string.find(str_overlay, "\\") or string.find(str_overlay, "|")) and (str_overlay~="Bw|h" and str_overlay~="Bw/h" and str_overlay~="Bw\\h") --has "B", has not "Br"/rail, has direction, is not a bridge connect. -> is bridge
		set_bit()
		bit=tile_terrain_tag_bits["village"]
		is_type=terrain_type_sets[17][str_overlay]
		set_bit()
		if is_type then
			bit=tile_terrain_tag_bits["village_adjacent"]
			set_bit()
		end

		bit=tile_terrain_tag_bits["oasis"]
		is_type=terrain_type_sets[18][str_overlay]
		set_bit()
	end

	tile_map[index_2]=mask --update the terrain_tag_bitmask
end

--IMMIGRATION UP finished

local function get_road_path(start, goal, road_cost_map, road_distort_cost_map, inner_border_only)

	--Vars
	local cheapest_road_map={}
	local final_road_path={}
	local changed_tiles={}
	local new_changed_tiles={}
	local outer_border=1
	local lowest_goal_value_found=math.huge
	if inner_border_only then
		outer_border=0
	end
	for x=1-outer_border,map_width+outer_border,1 do
		cheapest_road_map[x]={}
	end

	local function update_adjacant(x,y) --MERGE unused, defined twice
		local own_cost=cheapest_road_map[x][y]
		local other_old_cost=0
		local other_added_cost=0
		for i,adj_tile in ipairs(get_ring({x=x,y=y},1,1)) do
			if is_on_map(adj_tile, inner_border_only) then
				local tags=tile_tags(adj_tile.x,adj_tile.y)
				other_old_cost=cheapest_road_map[adj_tile.x][adj_tile.y] or math.huge
				if own_cost<other_old_cost then
					other_added_cost=road_cost_map[adj_tile.x][adj_tile.y]
					if (tags.road or tags.bridge) and road_distort_cost_map[adj_tile.x][adj_tile.y]~=1 then
						other_added_cost=2.5 --push up the cost of roads that are inside distortion range
					end
					other_added_cost=other_added_cost*road_distort_cost_map[adj_tile.x][adj_tile.y]
					if (other_added_cost+own_cost)<other_old_cost then
						cheapest_road_map[adj_tile.x][adj_tile.y]=(other_added_cost+own_cost)
						table.insert(new_changed_tiles,{x=adj_tile.x,y=adj_tile.y})
						if adj_tile.x==goal.x and adj_tile.y==goal.y and cheapest_road_map[adj_tile.x][adj_tile.y]<lowest_goal_value_found then
							lowest_goal_value_found=cheapest_road_map[adj_tile.x][adj_tile.y]
						end
					end
				end
			end
		end
	end

	do --iterate to fill out and update cheapest_road_map until goal is reached
		cheapest_road_map[start.x][start.y]=road_cost_map[start.x][start.y]*road_distort_cost_map[start.x][start.y]
		local queue=create_priority_queue()
		queue.insert(start, cheapest_road_map[start.x][start.y])
		while not queue.empty() do
			local tile,cost=queue.pop()
			if tile.x==goal.x and tile.y==goal.y then
				break -- goal reached
			end
			for _, adj_tile in ipairs(get_ring(tile, 1, 1)) do
				if is_on_map(adj_tile, inner_border_only) then
					local ax,ay=adj_tile.x,adj_tile.y
					local new_cost=cost+road_cost_map[ax][ay]*road_distort_cost_map[ax][ay]
					if new_cost < (cheapest_road_map[ax][ay] or math.huge) then
						cheapest_road_map[ax][ay] = new_cost
						queue.insert({x = ax, y = ay}, new_cost)
					end
				end
			end
		end

	end

	do--Build final road path
		local tile={x=goal.x,y=goal.y}
		table.insert(final_road_path,tile)
		road_cost_map[tile.x][tile.y]=1 --New cost for placing new roads/bridges here.
		local lowest_val=0
		while true do
			lowest_val=math.huge
			for i,adj_tile in ipairs(get_ring({x=tile.x,y=tile.y},1,1)) do
				if is_on_map(adj_tile, inner_border_only) then
					if cheapest_road_map[adj_tile.x][adj_tile.y] and cheapest_road_map[adj_tile.x][adj_tile.y]<=lowest_val then
						if cheapest_road_map[adj_tile.x][adj_tile.y]<lowest_val or math.random()>0.5 then --Randomly pick between options if they have the same cost
							lowest_val=cheapest_road_map[adj_tile.x][adj_tile.y]
							tile={x=adj_tile.x,y=adj_tile.y}
						end
					end
				end
			end
			table.insert(final_road_path,tile)
			road_cost_map[tile.x][tile.y]=1 --New cost for placing new roads/bridges here.
			if tile.x==start.x and tile.y==start.y then
				return final_road_path
			end
		end
	end
end

local function place_road_and_update(path,road_count,push_good_road,skip_road_data)

	--vars
	local low_quality_road=false
	if (road_natural_factor-push_good_road)>0 then
		low_quality_road=true
	end
	local middle_point_count=math.floor(#path*0.5+0.5)
	local near_start_point_count=math.floor(#path*0.25+0.5)
	local near_end_point_count=math.floor(#path*0.75+0.5)
	local on_bridge=false
	local do_ford_passage=false
	local bridge_end_tile={}
	local straight_bridge=false
	local force_snow_bridge=false
	if not skip_road_data then
		road_data[road_count]["length"]=#path
	end

	--Place the right road/bridge type
	for i,tile in ipairs(path) do
		local tags=tile_tags(tile.x, tile.y)
		local direction=""
		local recent_bridge_connect=false

		do --end of bridge
			if on_bridge and tile.x==bridge_end_tile.x and tile.y==bridge_end_tile.y and not bridge_end_tile.prevent_connect then
				on_bridge=false
				direction=wesnoth.map.get_relative_dir(tile.x, tile.y, path[i-1].x, path[i-1].y)
				if direction=="n" or direction=="s" then
					tile_map[index(tile.x, tile.y, "overlay")]="Bw|h" --Bridge_connect_s_n
				elseif direction=="sw" or direction=="ne" then
					tile_map[index(tile.x, tile.y, "overlay")]="Bw/h" --Bridge_connect_sw_ne
				elseif direction=="se" or direction=="nw" then
					tile_map[index(tile.x, tile.y, "overlay")]="Bw\\h" --Bridge_connect_se_nw
				end
				recent_bridge_connect=true
				update_tile_tags(tile.x,tile.y)
			end
		end

		--vars
		if not skip_road_data then
			if i==near_start_point_count then
				road_data[road_count]["near_start_location"]={x=tile.x,y=tile.y}
			end
			if i==middle_point_count then
				road_data[road_count]["middle_location"]={x=tile.x,y=tile.y}
			end
			if i==near_end_point_count then
				road_data[road_count]["near_end_location"]={x=tile.x,y=tile.y}
			end
		end

		--skip rest?
		if (tags.road or tags.bridge or tags.village or tags.camp or tags.block_change) then
			goto continue
		end
		if not recent_bridge_connect then
			tile_map[index(tile.x, tile.y, "overlay")]=""
		end
		tile_map[index(tile.x, tile.y, "item")]=""

		local function consider_bridge()
			if not (tags.swamp or tags.water or tags.ice) or tags.bridge or tags.road then
				return false
			end
			force_snow_bridge=false
			if low_quality_road and not tags.ice then
				do_ford_passage=true
			else
				on_bridge=true
			end
			local next_direction=""
			if path[i-1] then
				direction=wesnoth.map.get_relative_dir(path[i-1].x, path[i-1].y, path[i].x, path[i].y)
				if path[i+1] then
					next_direction=wesnoth.map.get_relative_dir(path[i].x, path[i].y, path[i+1].x, path[i+1].y)
				else
					next_direction=direction
				end
			else
				if path[i+1] then
					direction=wesnoth.map.get_relative_dir(path[i].x, path[i].y, path[i+1].x, path[i+1].y)
				end
				next_direction=direction
			end
			straight_bridge=true
			if direction==next_direction then
				if path[i-1] then
					if tile_tag_has_any(path[i-1].x, path[i-1].y,"bridge") then
						straight_bridge=false
						do_ford_passage=false
						on_bridge=true
					end
				end
			end

			for j=i,#path do --iterate forward to get the extent of the bridge
				local new_tags=tile_tags(path[j].x, path[j].y)
				local new_water_height=tile_map[index(path[j].x, path[j].y, "water_height")]

				if not on_bridge and do_ford_passage and (new_water_height >= level_water_deep_min or new_tags.ice or new_tags.bridge) then
					do_ford_passage=false --Will not force a ford over deep water
					on_bridge=true
					if new_tags.ice then
						force_snow_bridge=true
					end
				end
				if not (new_tags.swamp or new_tags.water or new_tags.ice) or new_tags.camp or new_tags.bridge or new_tags.road then
					if straight_bridge and new_tags.road or new_tags.bridge then
						straight_bridge=false
					end
					if on_bridge then
						if new_tags.bridge then
							bridge_end_tile={x=path[j].x, y=path[j].y, prevent_connect=true}
						else
							bridge_end_tile={x=path[j].x, y=path[j].y}
						end
						return true
					else
						return false
					end
				end
				if  path[j+1] then
					next_direction=wesnoth.map.get_relative_dir(path[j].x, path[j].y, path[j+1].x, path[j+1].y)
				end
				if straight_bridge and (direction~=next_direction or new_tags.bridge)then
					straight_bridge=false --if the bridge path isnt straight then we cant do hang bridge or stone bridge
				end
				direction=next_direction
			end
		end

		if not on_bridge then
			consider_bridge()
		end

		--place bridge or road tile
		if on_bridge then

			--Due to the way bridges are placed in wenosth we need to keep track of directions
			if i==1 then
				direction=wesnoth.map.get_relative_dir(tile.x, tile.y, path[i+1].x, path[i+1].y)
			else
				direction=wesnoth.map.get_relative_dir(tile.x, tile.y, path[i-1].x, path[i-1].y)
			end
			tile_map[index(tile.x, tile.y, "overlay")]="Bsa/" --Snowy Stone Bridge

			--place bridge tiles
			if direction=="n" or direction=="s" then
				if straight_bridge then
					if tags.ice or tags.snow or force_snow_bridge then
						tile_map[index(tile.x, tile.y, "overlay")]="Bsa|" --Snowy Stone Bridge
					elseif low_quality_road then
						tile_map[index(tile.x, tile.y, "overlay")]="Bh|" --Hanging Bridge
					else
						tile_map[index(tile.x, tile.y, "overlay")]="Bsb|" --Basic Stone Bridge
					end
				elseif low_quality_road then
					tile_map[index(tile.x, tile.y, "overlay")]="Bw|r" --Rotting Bridge
				else
					tile_map[index(tile.x, tile.y, "overlay")]="Bw|" --Wooden Bridge
				end
			elseif direction=="sw" or direction=="ne" then
				if straight_bridge then
					if tags.ice or tags.snow or force_snow_bridge then
						tile_map[index(tile.x, tile.y, "overlay")]="Bsa/" --Snowy Stone Bridge
					elseif low_quality_road then
						tile_map[index(tile.x, tile.y, "overlay")]="Bh/" --Hanging Bridge
					else
						tile_map[index(tile.x, tile.y, "overlay")]="Bsb/" --Basic Stone Bridge
					end
				elseif low_quality_road then
					tile_map[index(tile.x, tile.y, "overlay")]="Bw/r" --Rotting Bridge
				else
					tile_map[index(tile.x, tile.y, "overlay")]="Bw/" --Wooden Bridge
				end
			elseif direction=="se" or direction=="nw" then
				if straight_bridge then
					if tags.ice or tags.snow or force_snow_bridge then
						tile_map[index(tile.x, tile.y, "overlay")]="Bsa\\" --Snowy Stone Bridge
					elseif low_quality_road then
						tile_map[index(tile.x, tile.y, "overlay")]="Bh\\" --Hanging Bridge
					else
						tile_map[index(tile.x, tile.y, "overlay")]="Bsb\\" --Basic Stone Bridge
					end
				elseif low_quality_road then
					tile_map[index(tile.x, tile.y, "overlay")]="Bw\\r" --Rotting Bridge
				else
					tile_map[index(tile.x, tile.y, "overlay")]="Bw\\" --Wooden Bridge
				end
			end

		else --place roads
			set_tile_tag(tile.x,tile.y,"road",true) --due to natural roads being hard to tell we need to set it manually
			if tags.snow then
				tile_map[index(tile.x, tile.y, "terrain")] ="Rra" --Icy Cobbles
			elseif tags.water then
				tile_map[index(tile.x, tile.y, "terrain")]="Wwf" --Ford (should only happen for low_quality_road)
			elseif tile_map[index(tile.x, tile.y, "water_height")] >= level_water_regular_dirt_min or tags.forest then
				if low_quality_road then
					tile_map[index(tile.x, tile.y, "terrain")] ="Rb" --Dark Dirt
				else
					tile_map[index(tile.x, tile.y, "terrain")] ="Rp" --Overgrown Cobbles
				end
			elseif tags.desert or tags.beach then
				if low_quality_road then
					tile_map[index(tile.x, tile.y, "terrain")] ="Rd" --Dry Dirt
				else
					tile_map[index(tile.x, tile.y, "terrain")] ="Rrd" --Rocky Sands
				end
			else
				if low_quality_road then
					tile_map[index(tile.x, tile.y, "terrain")] ="Re" --Regular Dirt
				else
					tile_map[index(tile.x, tile.y, "terrain")] ="Rr" --Regular Cobbles
				end
			end
		end

		update_tile_tags(tile.x,tile.y)

		::continue::
	end
	return
end

--Main sequence functions

local function randomize_input()
	map_max_tilt_height=map_max_tilt_height-math.floor(map_max_tilt_height*math.random()*randomize_factor)
	map_max_noise_height=map_max_noise_height-math.floor(map_max_noise_height*math.random()*randomize_factor)
	average_rain=average_rain+(average_rain*math.random()*randomize_factor)
	forest_avoid_sea_factor=forest_avoid_sea_factor+(forest_avoid_sea_factor*math.random()*randomize_factor)
	-- map_smoothing_factor=math.min(1,map_smoothing_factor+(map_smoothing_factor*math.random()*randomize_factor))--TODO reenable
	mountain_terrain_portion=mountain_terrain_portion+math.floor(mountain_terrain_portion*math.random()*randomize_factor)
	desert_terrain_portion=desert_terrain_portion+math.floor(desert_terrain_portion*math.random()*randomize_factor)
	forest_terrain_portion=forest_terrain_portion+math.floor(forest_terrain_portion*math.random()*randomize_factor)
	seawater_terrain_portion=seawater_terrain_portion+math.floor(seawater_terrain_portion*math.random()*randomize_factor)
	freshwater_terrain_portion=freshwater_terrain_portion+math.floor(freshwater_terrain_portion*math.random()*randomize_factor)
	snow_terrain_portion=snow_terrain_portion+math.floor(snow_terrain_portion*math.random()*randomize_factor)
	swamp_terrain_portion=swamp_terrain_portion+math.floor(swamp_terrain_portion*math.random()*randomize_factor)
	flatland_terrain_portion=flatland_terrain_portion+math.floor(flatland_terrain_portion*math.random()*randomize_factor)
end

local function initialize_variables_2()

	do--Fill maps/tables
		local i=0
		for y=0,map_height+1 do
			for x=0,map_width+1 do
				wesnoth.map.add_label({x=x,y=y,text=""}) --for debuging
				i=i+1
				tile_map[i]=0 --terrain_tag_bitmask
				i=i+1
				tile_map[i]="" --terrain
				i=i+1
				tile_map[i]="" --overlay
				i=i+1
				tile_map[i]="" --item
				i=i+1
				tile_map[i]=0 --height
				i=i+1
				tile_map[i]=0 --water_height
				i=i+1
				tile_map[i]=0 --height_change
				i=i+1
				tile_map[i]=0 --water_height_change
				i=i+1
				tile_map[i]=0 --water_flow
				i=i+1
				tile_map[i]=0 --water_sediment
				i=i+1
				tile_map[i]=0 --water_sediment_change
				i=i+1
				tile_map[i]=0 --temperature
				i=i+1
				tile_map[i]=0 --temperature_air
				i=i+1
				tile_map[i]=0 --rain
				i=i+1
				tile_map[i]=0 --soil_moisture
				i=i+1
				tile_map[i]=0 --steepness
				i=i+1
				tile_map[i]=0 --slope_direction
				i=i+1
				tile_map[i]=0 --is_beach
				i=i+1
				tile_map[i]=math.random() --rubble
				i=i+1
				tile_map[i]=math.random(1,12) --stone
				i=i+1
				tile_map[i]=""--forest_type
			end
		end

		for key,index in pairs(tile_tags_indices) do
			tile_tags_numbered[index]=key
		end
		index_tag_count=#tile_tags_numbered

		smooth_tile_map("rubble", 1) --TODO check, maybe use old smoothening :D
		mode_smooth_tile_map("stone",30,5)--bigger numbers, bigger areas with same rock --TODO this takes TOO much time
		-- for x=0,map_width+1 do
		-- 	for y = 0, map_height+1 do
		-- 		wesnoth.map.add_label({x=x,y=y,text = tile_map[index(x,y,"stone")]})
		-- 	end
		-- end

		-- local TEST_VAR = 24
		-- for i,i2 in ipairs(iget_ring(TEST_VAR,5,5)) do
		-- 	wesnoth.wml_actions.label({x=(i2-1)%map_width2,y=math.floor((i2-1)/map_width2),text=i2})
		-- 	wesnoth.wml_actions.terrain({x=(i2-1)%map_width2,y=math.floor((i2-1)/map_width2),terrain="Mv"})
		-- end
		-- for i,i2 in ipairs(iget_ring(TEST_VAR,5,5)) do
		-- 	wesnoth.wml_actions.label({x=(i2-1)%map_width2,y=math.floor((i2-1)/map_width2),text=i2})
		-- 	wesnoth.wml_actions.terrain({x=(i2-1)%map_width2,y=math.floor((i2-1)/map_width2),terrain="Mv"})
		-- end
		-- for i,i2 in ipairs(iget_ring(TEST_VAR,4,4)) do
		-- 	wesnoth.wml_actions.label({x=(i2-1)%map_width2,y=math.floor((i2-1)/map_width2),text=i2})
		-- 	wesnoth.wml_actions.terrain({x=(i2-1)%map_width2,y=math.floor((i2-1)/map_width2),terrain="Ms"})
		-- end

	end

	if fully_randomize == true then
		mountain_terrain_portion=0
		desert_terrain_portion=0
		snow_terrain_portion=0
		forest_terrain_portion=0
		seawater_terrain_portion=0
		freshwater_terrain_portion=0
		swamp_terrain_portion=0
		-- map_smoothing_factor=random_bell_curve(8) --TODO reenable
		roads_multiplier=math.floor(random_bell_curve(5)*5.5)
		-- desert_terrain_portion=random_bell_curve(8)*60
		flatland_terrain_portion=random_bell_curve(8)*100
		local max_forest_count=flatland_terrain_portion
		local snow_percentage=0
		if math.random()>0.1 then
			mountain_terrain_portion=random_bell_curve(5)*50
			max_forest_count=max_forest_count+mountain_terrain_portion//2
		end
		if math.random()>10.5 then --TODO 0.5
			if math.random()>0.4 then
				desert_terrain_portion=random_bell_curve(5)*150
				max_forest_count=max_forest_count+desert_terrain_portion//2
				if random_bell_curve(5)>desert_terrain_portion/25 then
					snow_terrain_portion=random_bell_curve(5)*100
				end
			else
				snow_terrain_portion=random_bell_curve(5)*100
				if random_bell_curve(5)>snow_terrain_portion/25 then
					desert_terrain_portion=random_bell_curve(5)*100
					max_forest_count=max_forest_count+desert_terrain_portion//2
				end
			end
		end
		do
			forest_terrain_portion=random_bell_curve(5)*random_bell_curve(5)*max_forest_count
		end
		if math.random()>0.3 then
			seawater_terrain_portion=random_bell_curve(5)*40 --TODO redo these --TODO disable for now
		end
		if math.random()>0.1 then
			freshwater_terrain_portion=random_bell_curve(5)*30
		end
		if math.random()>0.1 then
			swamp_terrain_portion=random_bell_curve(5)*30
		end
	end
	if fully_randomize == "old" then --keep it for mine testing for now (I know it's ugly)
		map_smoothing_factor=random_bell_curve(2)
		flatland_terrain_portion=random_bell_curve(2)*100
		if math.random()>0.1 then
			mountain_terrain_portion=random_bell_curve(2)*50
		end
		if math.random()>0.5 then
			desert_terrain_portion=random_bell_curve(2)*100
		end
		if math.random()>0.1 then
			forest_terrain_portion=random_bell_curve(2)*50
		end
		if math.random()>0.3 then
			seawater_terrain_portion=random_bell_curve(2)*40
		end
		if math.random()>0.1 then
			freshwater_terrain_portion=random_bell_curve(2)*30
		end
		if math.random()>0.5 then
			snow_terrain_portion=random_bell_curve(2)*100
		end
		if math.random()>0.1 then
			swamp_terrain_portion=random_bell_curve(2)*30
		end
	end

	--Set tile terrain count goals, forest_terrain_portion and snow_terrain_portion are not included in sum total since we treat them as more of an overwrite
	local sum=mountain_terrain_portion+desert_terrain_portion+seawater_terrain_portion+freshwater_terrain_portion+swamp_terrain_portion+flatland_terrain_portion
	mountain_terrain_factor=mountain_terrain_portion/sum
	desert_terrain_factor=desert_terrain_portion/sum
	forest_terrain_factor=forest_terrain_portion/sum
	seawater_terrain_factor=seawater_terrain_portion/sum
	freshwater_terrain_factor=freshwater_terrain_portion/sum
	snow_terrain_factor=snow_terrain_portion/sum
	swamp_terrain_factor=swamp_terrain_portion/sum
	flatland_terrain_factor=flatland_terrain_portion/sum
	mountain_terrain_goal=math.floor(mountain_terrain_factor*all_tiles_count+0.5)
	desert_terrain_goal=math.floor(desert_terrain_factor*all_tiles_count+0.5)
	forest_terrain_goal=math.floor(forest_terrain_factor*all_tiles_count+0.5)
	seawater_terrain_goal=math.floor(seawater_terrain_factor*all_tiles_count+0.5)
	freshwater_terrain_goal=math.floor(freshwater_terrain_factor*all_tiles_count+0.5)
	snow_terrain_goal=math.floor(math.min(1,snow_terrain_factor)*all_tiles_count+0.5)
	swamp_terrain_goal=math.floor(swamp_terrain_factor*all_tiles_count+0.5)
	flatland_terrain_goal=math.floor(flatland_terrain_factor*all_tiles_count+0.5)

	do --Get player/ai data
		local unnamed_team_count=1
		local team_1_count=1
		local team_2_count=1
		local team_1_name=""
		local team_2_name=""
		side = {}
		for i, s in ipairs(wesnoth.sides) do
			side[i] = {}
			do --check team
				local team_name=s.team_name
				if not team_name then
					team_name="unnamed_team_"..unnamed_team_count
					unnamed_team_count=unnamed_team_count+1
				end
				if team_1_name=="" or team_1_name==team_name then
					if team_1_name=="" then
						team_1_name=team_name
					end
					team_1_data[team_1_count]={side_number=i}
					team_1_count=team_1_count+1
				elseif team_2_name=="" or team_2_name==team_name then
					if team_2_name=="" then
						team_2_name=team_name
					end
					team_2_data[team_2_count]={side_number=i}
					team_2_count=team_2_count+1
				else
					--Issue warning
					wesnoth.interface.add_chat_message("Map generation issue: More than 2 teams are detected. This map generation can handle many sides/players but only when divided into 2 teams.")
				end
			end

			do --check race/faction
				-- unit.race
				-- local units = wesnoth.units.find_on_map({ side = side_num })
				-- for i, unit in ipairs(units) do
					-- unit.race

				-- end
			end
		end
	end

	--Set other variables
	if snow_terrain_factor==0 and desert_terrain_factor>0 then
		if (desert_terrain_factor/flatland_terrain_factor)>(random_bell_curve(1)) then
			desert_mountains_chosen=true
		end
	end
	if snow_terrain_factor==0 and desert_terrain_factor>0 then
		if ((desert_terrain_factor*2)/flatland_terrain_factor)>(random_bell_curve(1)) then
			is_hot_climate=true
		end
	end
	if not is_hot_climate then
		if (((snow_terrain_factor*2)/flatland_terrain_factor)+0.2)>(random_bell_curve(1)) then
			is_autumn=true
		end
	end
	incoming_air_temp_offset=(40*(randomize_factor/2+0.5))*(math.random()-0.5) -- 20 to -20 inc air temp dif
	if random_bell_curve(2)<(snow_terrain_factor-desert_terrain_factor)*4 then
        water_type="grey"
    elseif random_bell_curve(2)<(desert_terrain_factor-snow_terrain_factor)*4 then
        water_type="turquoise"
    else
        water_type="blue"
    end
end

function update_slope_map()--TODO can be upgraded a lot, but probably so fast, it doesn't matter
	local step=0
	local curent_height=0
	local height=0
	local lowest_tile={0,0,0}
	local highest_tile={0,0,0}
	local length_reached=0
	local lowest_point_data={0,0,0,0}
	local highest_point_data={0,0,0,0}
	local angle=0

	for i = 1, all_tiles_count do
		step = i
		curent_height=tile_map[iindex(i, "height")]
		length_reached=0

		--Go down hill
		for iter=1,10 do
			lowest_tile={curent_height, step}
			for unused,i2 in ipairs(adjacent_locations[step]) do
				if iis_on_map(i2) then
					height=tile_map[iindex(i2, "height")]
					if height<lowest_tile[1] then
						lowest_tile={height, i2}
					end
				elseif iter>=3 then --At the edge of the map and count over 3
					lowest_tile={0, step}
					break
				end
			end
			if lowest_tile[2] ~= step then
				length_reached=length_reached+1
				step=lowest_tile[2]
				curent_height=lowest_tile[1]
			else
				break
			end
		end
		lowest_point_data={curent_height, step, length_reached}

		--Go up hill
		if length_reached<3 then --If too close to edge or local low point we will try going up hill instead
			step = i
			curent_height=tile_map[iindex(i, "height")]
			length_reached=0

			for iter=1,10 do
				highest_tile={curent_height, step}
				for unused,i2 in ipairs(adjacent_locations[step]) do
					if iis_on_map(i2) then
						height=tile_map[iindex(i2, "height")]
						if height>highest_tile[1] then
							highest_tile={height, i2}
						end
					elseif iter>=3 then --At the edge of the map and count over 3
						highest_tile={0, step}
						break
					end
				end
				if highest_tile[2] ~= step then
					length_reached=length_reached+1
					step=highest_tile[2]
					curent_height=highest_tile[1]
				else
					break
				end
			end
		end
		highest_point_data={curent_height, step, length_reached}

		--TODO the way could be changed, so indexes can be used to count angle directly
		local temp_i = i - 1--to x,y conversion
		local x,y = temp_i % map_width2 + 1, temp_i // map_width2 + 1
		if lowest_point_data[3]>=highest_point_data[3] then --get the longest path we got
			local i2 = lowest_point_data[2]
			local temp_i2 = i2 - 1--to x,y conversion
			local x2,y2 = temp_i2 % map_width2 + 1, temp_i2 // map_width2 + 1
			angle=math.atan(y-y2, x-x2)
		else
			local i2 = highest_point_data[2]
			local temp_i2 = i2 - 1--to x,y conversion
			local x2,y2 = temp_i2 % map_width2 + 1, temp_i2 // map_width2 + 1
			angle=math.atan(y-y2, x-x2)+math.pi
		end
		angle=angle%(2*math.pi)
		tile_map[iindex(i, "slope_direction")]=angle
	end
end

local function tilt_height_map()
	maps={} -- TODO
	local tilt_height_map={}
	for i = 1, all_tiles_count do
		tilt_height_map[i]={}
	end

	local function normalize_map(map, max_height, set_tilt_angle)--TODO perfect and try without this function, Why normalizing so many times? Why the tilt and angle matters here?
		local offset=0
		local normalization_factor=0
		local lowest_point_i=1
		local highest_point_i=1
		local lowest_point=map[1]
		local highest_point=map[1]

		--Get min and max values
		for i = 2, all_tiles_count do
			if map[i]<lowest_point then
				lowest_point=map[i]
				if set_tilt_angle then
					lowest_point_i = i
				end
			end
			if map[i]>highest_point then
				highest_point=map[i]
				if set_tilt_angle then
					highest_point_i = i
				end
			end
		end

		--Set map_tilt_angle (A global var)
		if set_tilt_angle then
			local temp_index = lowest_point_i - 1 --to x,y conversion
			local lowest_point_x, lowest_point_y = temp_index % map_width2 + 1, temp_index // map_width2 + 1
			temp_index = highest_point_i - 1 --to x,y conversion
			local highest_point_x, highest_point_y = temp_index % map_width2 + 1, temp_index // map_width2 + 1
			map_tilt_angle=math.atan((lowest_point_y-highest_point_y), (lowest_point_x-highest_point_x))-math.pi--TODO could be simplified
		end

		--Offset all values so that min value is 0
		if lowest_point~=0 then
			offset=lowest_point
			highest_point=highest_point-offset
			for i = 1, all_tiles_count do
				map[i]=map[i]-offset
			end
		end

		--Multiply all values so that max value is 1
		if highest_point ~= max_height then
			normalization_factor = max_height / highest_point
			for i = 1, all_tiles_count do
				map[i] = map[i] * normalization_factor
			end
		end
		return map
	end

	local function merge_maps(maps)
		local map_count=#maps
		local sum=0
		local return_map={}
		for i = 1, all_tiles_count do
			sum=0
			for iter=1,map_count do
				sum=sum+maps[iter][i]
			end
			return_map[i]=sum
		end
		return return_map
	end

	function tilt_hill_or_basin_at_edge(tilt)
		local i
		if math.random() < 0.5 then
			i = math.random(1,map_width2)+(math.random()<0.5 and (map_height + 1) * map_width2 or 0 )
		else
			i = (math.random()<0.5 and 1 or map_width2 ) + map_width2 * math.random(0,map_height+1)
		end

		return multiplied_distance_map(i,tilt)
	end

	function tilt_by_gradiant()
		local map={}
		local angle = math.random() * 2 * math.pi  -- Random angle in radians
		local dx = math.cos(angle)*math.sqrt(3) / 2--to make the traingle of actually same lengths :D
		local dy = math.sin(angle)
		local dx1 = dx - dy/2
		local dx2 = dx + dy/2

		local i,n,sn = 1,0,0
		for y = 1, map_height2 do
			local change_y = false
			for x = 1, map_width2 do
				if change_y then
					n=n+dx1
					change_y = false
				else
					n=n+dx2
					change_y = true
				end
				map[i] = n
				i = i + 1
			end
			sn = sn + dy
			n = sn
		end

		return map
	end

	function tilt_hill_or_basin_in_middle(tilt)
		local x=math.floor(random_bell_curve(5)*(map_width+1)+0.5)
		local y=math.floor(random_bell_curve(5)*(map_height+1)+0.5)
		local i = y*map_width2+x+1

		return multiplied_distance_map(i,tilt)
	end

	function tilt_ridge_or_valley(doRidge)--clamped the sides to map borders... adding the old wave function and less precise random path algorithm may be better sollution... idk if it's issue now tho
		local map={}
		local line={}
		local tilt=-1 --Ridge
		if not doRidge then
			tilt=1 --Valley
		end

		--Decide on the start point
		local side=math.random(1,4)
		local start_x,start_y=0,0
		do
			if side==1 then
				start_x=0
				start_y=math.floor(random_bell_curve(0.5)*(map_height+1)+0.5)
			elseif side==2 then
				start_x=math.floor(random_bell_curve(0.5)*(map_width+1)+0.5)
				start_y=0
			elseif side==3 then
				start_x=map_width+1
				start_y=math.floor(random_bell_curve(0.5)*(map_height+1)+0.5)
			else
				start_x=math.floor(random_bell_curve(0.5)*(map_width+1)+0.5)
				start_y=map_height+1
			end
		end

		--Decide on the end point
		local end_x,end_y=0,0
		do
			side=side+2
			if side>4 then
				side=(side-4)
			end
			if side==1 then
				end_x=0
				end_y=math.floor(random_bell_curve(0.5)*(map_height+1)+0.5)
			elseif side==2 then
				end_x=math.floor(random_bell_curve(0.5)*(map_width+1)+0.5)
				end_y=0
			elseif side==3 then
				end_x=map_width+1
				end_y=math.floor(random_bell_curve(0.5)*(map_height+1)+0.5)
			else
				end_x=math.floor(random_bell_curve(0.5)*(map_width+1)+0.5)
				end_y=map_height+1
			end
		end

		--Create ridge/valley line and add the low/high points to map
		while #line == 0 do
			if math.random()>0.5 then
				line=ihex_random_path({x=start_x,y=start_y},{x=end_x,y=end_y},math.random(3,15)/100)
			else
				line=ihex_curved_line({x=start_x,y=start_y},{x=end_x,y=end_y} , math.random(1, 3), map_side_scale*12+8)
			end
		end

		--Set the main heights/lows
		for unused, i in ipairs(line) do
			map[i]=0
		end

		--Iterate over map to apply distance from a tile to the nearest low point
		local change_done=false
		while true do --keep doing it until ther is no change_done
			change_done=false

			for i=1,all_tiles_count do
				if map[i] then
					for unused,i2 in ipairs(iget_ring(i,1,1)) do
						if not map[i2] then
							map[i2]=map[i]+1 -- Add 1 to distance from low point
							change_done=true
						elseif map[i2]>(map[i]+1) then
							map[i2]=map[i]+1 -- Lower point found, replace old one with new low
							change_done=true
						end
					end
				end
			end

			--Redo same iteration but backwards (since slopes are often directional we can faster follow them by iterating from diffrent directions)
			for i=all_tiles_count,1,-1 do
				if map[i] then
					for unused,i2 in ipairs(iget_ring(i,1,1)) do
						if not map[i2] then
							map[i2]=map[i]+1 -- Add 1 to distance from low point
							change_done=true
						elseif map[i2]>(map[i]+1) then
							map[i2]=map[i]+1 -- Lower point found, replace old one with new low
							change_done=true
						end
					end
				end
			end

			if not change_done then
				break
			end
		end

		--Convert values to negative if we are doing a Ridge
		if tilt == -1 then
			for i=1,all_tiles_count do
				map[i] = -map[i] --ERROR, suggesting that we don't have all tiles set
			end
		end

		return map
	end

	--Vars
	local tilt_option_count=4
	local max_count = math.random(1,tilt_option_count)
	local map_count = 0
	local tilt_strength=0
	local sum_check=map_shape_factor_normal_slope+map_shape_factor_side_hill_isle+map_shape_factor_side_crater_lake+map_shape_factor_middle_hill_isle+map_shape_factor_middle_crater_lake+map_shape_factor_ridge+map_shape_factor_valley_river
	if sum_check==0 then
		map_shape_factor_normal_slope=1
	end

	--pick what tilt types to do
	while map_count==0 do

		--Chance to do a hill/ilse at map edge
		if math.random()<map_shape_factor_side_hill_isle*2 then
			std_print("A")
			map_count=map_count+1
			maps[map_count]=tilt_hill_or_basin_at_edge(-1)
			tilt_strength=map_shape_factor_side_hill_isle+math.random()*(1-map_shape_factor_side_hill_isle)
			maps[map_count]=normalize_map(maps[map_count],tilt_strength)
		end
		tilt_option_count=tilt_option_count-1

		--Chance to do a crater/lake at map edge
		if math.random()<map_shape_factor_side_crater_lake*2 then
			std_print("B")
			map_count=map_count+1
			maps[map_count]=tilt_hill_or_basin_at_edge(1)
			tilt_strength=map_shape_factor_side_crater_lake+math.random()*(1-map_shape_factor_side_crater_lake)
			maps[map_count]=normalize_map(maps[map_count],tilt_strength)
		end
		tilt_option_count=tilt_option_count-1

		--Chance to do tilt_by_gradiant tilt
		if math.random()<map_shape_factor_normal_slope*2 then
			std_print("C") --TODO
			map_count=map_count+1
			maps[map_count]=tilt_by_gradiant()
			tilt_strength=map_shape_factor_normal_slope+math.random()*(1-map_shape_factor_normal_slope)
			maps[map_count]=normalize_map(maps[map_count],tilt_strength)
		end
		tilt_option_count=tilt_option_count-1

		--Chance to do a hill/ilse in the middle of map
		if math.random()<map_shape_factor_middle_hill_isle*2 then
			std_print("D")
			map_count=map_count+1
			maps[map_count]=tilt_hill_or_basin_in_middle(-1)
			tilt_strength=map_shape_factor_middle_hill_isle+math.random()*(1-map_shape_factor_middle_hill_isle)
			maps[map_count]=normalize_map(maps[map_count],tilt_strength)
		end
		tilt_option_count=tilt_option_count-1

		--Chance to do a crater/lake in the middle of map
		if math.random()<map_shape_factor_middle_crater_lake*2 then
			std_print("E")
			map_count=map_count+1
			maps[map_count]=tilt_hill_or_basin_in_middle(1)
			tilt_strength=map_shape_factor_middle_crater_lake+math.random()*(1-map_shape_factor_middle_crater_lake)
			maps[map_count]=normalize_map(maps[map_count],tilt_strength)
		end
		tilt_option_count=tilt_option_count-1

		--Chance to do ridge
		if math.random()<map_shape_factor_ridge*2 then
			std_print("F") --TODO
			map_count=map_count+1
			maps[map_count]=tilt_ridge_or_valley(true)
			tilt_strength=map_shape_factor_ridge+math.random()*(1-map_shape_factor_ridge)
			maps[map_count]=normalize_map(maps[map_count],tilt_strength)
		end
		tilt_option_count=tilt_option_count-1

		--Chance to do valley/river
		if math.random()<map_shape_factor_valley_river*2 then
			std_print("G") --TODO
			map_count=map_count+1
			maps[map_count]=tilt_ridge_or_valley(false)
			tilt_strength=map_shape_factor_valley_river+math.random()*(1-map_shape_factor_valley_river)
			maps[map_count]=normalize_map(maps[map_count],tilt_strength)
		end
		tilt_option_count=tilt_option_count-1
	end

	--Merge maps to 1 tilt_height_map and apply it to base_height_map
	tilt_height_map=merge_maps(maps)
	tilt_height_map=normalize_map(tilt_height_map,map_max_tilt_height,true)--TODO not needed, just count tilt_strengths correctly at first
	for i = 1, all_tiles_count do
		tile_map[iindex(i, "height")]=tile_map[iindex(i, "height")]+tilt_height_map[i]
	end
end

local function create_heights()
	mountain_system = 0 --TODO
	local mountain_path_type = 0
	local main_angle = 0
	local range_height = 0
	local range_width = 0
	local range_length_left = 0
	local range_angle = 0
	local section_angle = 0
	local section_length = 0
	local section_height = 0
	local section_width = 0
	local local_tilt_angle = 0
	local start = 1
	local finish = 1
	local direction = 0
	unaltered_tiles = TileSet:new(all_tiles_count)
	local height = 0
	local distance = 0
	local slope_factor = 0
	local old_tilt_angle = 0
	local new_tilt_angle = 0
	local is_branch = false
	local do_branches = false
	local mountain_height_map = {}

	-- Determine mountain generation method
	if math.random() > 0.5 then
		mountain_path_type = 1
	else
		mountain_path_type = 2
	end

	if math.random() > 0.9 or (desert_mountains_chosen and math.random() > 0.6) then
		mountain_system = 1
	elseif math.random() > 0.7 then
		mountain_system = 2
		main_angle = math.random() * 2 * math.pi
	else
		mountain_system = 3
	end

	mountain_system = 2 --TODO

	-- Initialize temp height map and update slope directions
	update_slope_map()
	for i = 1, all_tiles_count do
		if mountain_system==1 then
			mountain_height_map[i] = math.random() * map_max_noise_height * 0.5
		else
			mountain_height_map[i] = 0
		end
	end

	if math.random() > 0.5 then do_branches = true end

	if mountain_system ~= 1 then

		for iter = 1, 9999 do
			local tile = unaltered_tiles:get_random()
			unaltered_tiles:remove(tile)
			if tile == nil then break end
			start = tile

			new_tilt_angle = tile_map[iindex(start, "slope_direction")]
			old_tilt_angle = new_tilt_angle

			range_length_left = math.random(1, 5 + math.floor(15 * map_side_scale))
			range_height = math.random() * map_max_noise_height * 0.3 + map_max_noise_height * 0.5
			range_width = math.random(1, math.floor(2 + map_side_scale))
			section_height = range_height
			section_width = range_width

			if mountain_system == 3 then
				section_angle = new_tilt_angle
			elseif mountain_system == 2 then
				range_angle = main_angle + ((math.random() / 6 - 1 / 12) * math.pi)
				section_angle = range_angle
			end

			direction = math.random() > 0.5 and 0 or -1

			while true do
				new_tilt_angle = tile_map[iindex(start, "slope_direction")]
				if range_length_left <= 0 or math.abs(new_tilt_angle - old_tilt_angle) > math.pi / 4 then break end

				section_length = math.random(1, math.floor(2 + 2 * map_side_scale))
				old_tilt_angle = new_tilt_angle
				if do_branches and math.random() > 0.5 then
					new_tilt_angle = math.random() * 2 * math.pi
					section_length = math.max(1, math.floor(section_length / 2))
					is_branch = true
				else
					is_branch = false
				end

				local r = math.random()
				if r < 0.3 then section_height = math.max(0, section_height - (section_height * math.random() / 8))
				elseif r > 0.7 then section_height = section_height + (section_height * math.random() / 4) end

				r = math.random()
				if r < 0.2 and section_width > 1 then section_width = section_width - 1
				elseif r > 0.8 then section_width = section_width + 1 end

				if mountain_system == 3 then
					section_angle = section_angle + (section_angle - new_tilt_angle) / 2
				elseif mountain_system == 2 then
					section_angle = section_angle + (section_angle - range_angle) / 2 + ((math.random() / 6 - 1 / 12) * math.pi)
				end

				local angle = section_angle + direction * math.pi
				local temp_index = start - 1--to x,y conversion
				finish = 1 + math.floor(temp_index % map_width2 + 1 + math.cos(angle) * section_length) + math.floor(temp_index // map_width2 + 1 + math.sin(angle) * section_length) * map_width2

				local start_loc = {x=(start-1)%map_width2,y=math.floor((start-1)/map_width2)} 		--TODO make coordinate-free
				local finish_loc = {x=(finish-1)%map_width2,y=math.floor((finish-1)/map_width2)} 	--TODO make coordinate-free
				local path = (mountain_path_type == 1) and
					ihex_curved_line(start_loc, finish_loc, math.random(1, 3), 3) or
					ihex_random_path(start_loc, finish_loc, math.random(30, 50) / 100)

				for _, location in ipairs(path) do
					if not is_branch then
						start = location
						if math.abs(tile_map[iindex(start, "slope_direction")] - old_tilt_angle) > math.pi / 4 then
							break
						end
					end

					slope_factor = 1 / (section_width + 1)
					range_length_left = range_length_left - 1
					if range_length_left < 0 then
						break
					end
					for _, tile in ipairs(iget_ring(location, 0, section_width)) do
						distance = ihex_distance(location, tile)	--TODO,the calculation of distance is redundant
						height = section_height * (math.random() / 5 + 0.8)
						if distance > 0 then
							height = height - (height * distance * slope_factor)
						end
						if height > mountain_height_map[tile] and math.abs(tile_map[iindex(tile, "slope_direction")] - old_tilt_angle) < math.pi / 4 then --the slope_direction condition should prevent mountatins on other side of a ridge
							unaltered_tiles:remove(tile)
							mountain_height_map[tile] = height
						end
					end
				end
			end
		end

	end

	-- Apply mountain heights to tile_map
	for i = 1, all_tiles_count do
		tile_map[iindex(i, "height")] = tile_map[iindex(i, "height")] + mountain_height_map[i]
	end
	-- smooth_tile_map_anchored_border("height", math.sqrt(map_area_scale) * map_smoothing_factor * 12, map_smoothing_factor)--tweaking, maybe adjust depending on map size TODO
	-- anchoring the border does make mountains on the very edge more realistic)

	smooth_tile_map("height", math.sqrt(map_area_scale) * map_smoothing_factor * 12, map_smoothing_factor)

	do -- Fill out steepness map
		local adjacent_height_sum
		for i = 1, all_tiles_count do
			adjacent_height_sum = 0
			for _, i2 in ipairs(iget_ring(i, 1, 1)) do
				adjacent_height_sum = adjacent_height_sum + tile_map[iindex(i2, "height")]
			end
			--MEOW
			tile_map[iindex(i, "steepness")] = math.max(0,tile_map[iindex(i, "height")] - (adjacent_height_sum / 6)) --+ math.random()*2
		end
	end

	do -- Copy steepness to border from adjacent tiles
		--top tiles
		for i = 2, map_width1 do
			-- if i % 2 == 0 or i == 2 or i == map_width1 then
				tile_map[iindex(i, "steepness")] = tile_map[iindex(i+map_width2, "steepness")] --* 0.9 + tile_map[iindex(i+2*map_width2, "steepness")] --* 0.1
			-- else
				-- tile_map[iindex(i, "steepness")] = (tile_map[iindex(i+map_width2-1, "steepness")] + tile_map[iindex(i+map_width2, "steepness")] + tile_map[iindex(i+map_width2+1, "steepness")]) / 3
			-- end
		end

		--bottom tiles
		for i = all_tiles_count - map_width, all_tiles_count - 1 do
			tile_map[iindex(i, "steepness")] = tile_map[iindex(i-map_width2, "steepness")] --* 0.9 + tile_map[iindex(i- 2 * map_width2, "steepness")] * 0.1
		end

		--left tiles
		for i = map_width2 + 1, all_tiles_count - map_width2 * 2 + 1, map_width2 do
			tile_map[iindex(i, "steepness")] = tile_map[iindex(i+1, "steepness")] --* 0.9 + tile_map[iindex(i+2, "steepness")] * 0.1
		end

		--right tiles
		for i = map_width2 * 2, all_tiles_count - map_width2, map_width2 do
			tile_map[iindex(i, "steepness")] = tile_map[iindex(i-1, "steepness")] --* 0.9 + tile_map[iindex(i-2, "steepness")] * 0.1
		end

		--4 corner tiles
		for u,i in ipairs({1,map_width2,all_tiles_count-map_width2+1,all_tiles_count}) do
			tile_map[iindex(i, "steepness")] = (tile_map[iindex(next_on_border_left(i), "steepness")] + tile_map[iindex(next_on_border_right(i), "steepness")]) / 2
		end
	end

	-- smooth_tile_map("steepness", 1) --old/2


	-- --TODO smooting steepness, might not be needed every time
	-- if desert_mountains_chosen then
	-- 	smooth_tile_map("steepness", math.random(2, 6)) --TODO expose this option, TODO we could go all the way to 0
	-- else
	-- 	smooth_tile_map("steepness",5) --TODO expose this option --math.random(5, 15)
	-- end

	--TODO generaly not bad, it has visible effect, this may be too strong, and it's not mandatory
	-- smooth_tile_map_border("height", math.floor(math.sqrt(map_area_scale) * map_smoothing_factor * 12)) -- TODO
end

local function fill_lakes_and_ocean()
	local lowest_flow_map = {}
	local change_found = false

	--Shift level_sea_surface so that we reach the targeted sea tiles
	if seawater_terrain_goal > 0 then
		local candidate_list = {}
		for i = 1, all_tiles_count do
			candidate_list[i] = {tile_map[iindex(i, "height")], i}
		end

		--Sort
		table.sort(candidate_list, function(a, b) return a[1] < b[1] end)

		--Set level_sea_surface
		for i,t in ipairs(candidate_list) do
			if i >= seawater_terrain_goal or i == all_tiles_count then
				level_sea_surface = t[1]
				break
			end
		end
	end

	--fill out lowest_flow_map at start to highest possible height
	for i = 1, all_tiles_count do
		lowest_flow_map[i] = map_max_tilt_height + map_max_noise_height
	end

	local function get_lowest_flow_adjacent(i) --Gets the lowest nearby height that a water can flow off the map at (builds a path of least resistance)
		--TODO sort the tiles by height and iterate from the lowest tiles
		-- index each lake and then fill them, it's linear once it's sorted (tho indexing may be a bit tricky, it can be done)

		local adjacents = adjacent_locations[i]
		local lowest_point = -1
		local point = 0

		if #adjacents ~= 6 then
			lowest_point = 0 --At the edge --TODO we could do some heuristics instead maybe and it may be worth it, we could get better water
		else
			for _, i2 in ipairs(adjacents) do
				point = math.max(tile_map[iindex(i2, "height")], lowest_flow_map[i2])
				if lowest_point == -1 or (point < lowest_point) then
					lowest_point = point
				end
			end
		end

		--Update change_found if a new low is found for hex
		if lowest_flow_map[i]~=lowest_point then
			change_found=true
		end
		return lowest_point
	end

	--iterate the flow height maping
	while true do
		change_found=false

		--iterate from diffrent directions to speed it up since flows often goes in a specific direction
		--TODO takes really unconsistent time
		for i = 1, all_tiles_count do
			lowest_flow_map[i]=get_lowest_flow_adjacent(i)
		end
		for i = all_tiles_count, 1 do --TODO I don't think the code is right for backward iteration
			lowest_flow_map[i]=get_lowest_flow_adjacent(i)
		end

		if not change_found then
			break
		end
	end

	--fill out water map
	for i = 1, all_tiles_count do
		tile_map[iindex(i, "water_height")] = math.max(0, math.max(lowest_flow_map[i], level_sea_surface) - tile_map[iindex(i, "height")])
	end
end

-- test={}
-- test[1]={}
-- test[2]={}
-- test[3]={}

local function create_temperature_map()
	local max_temperature = temperature_adjustment + math.random(0, 30) + 60 * desert_terrain_factor -- 0 for pine, 5 for deciduous/pine, 20 for deciduous, 25 dry savannas, 30 - savannas, deserts, jungles (based on the wetness)
	--TODO the math.random(0, 30) should be moved somewhere else, may not want to increase with the desert on map... not this way --UI

	-- print("sea level",level_sea_surface)
	for i = 1, all_tiles_count do
		tile_map[iindex(i, "temperature")] = max_temperature - (tile_map[iindex(i, "height")] + tile_map[iindex(i, "water_height")] - level_sea_surface)/200
		-- test[1][i] = tile_map[iindex(i, "temperature")]
	end
end

-- TEST_X = 0

local function create_rain_map() 	-- the first part could get a rework - once angle gets a form and a standard is made...
									--but also the x,y hex_line calculation is 3D coordinates may be possible to be optimized - through it's probably not worth the effort

	--Vars
	local random_angle_offset=(math.pi*2*(random_bell_curve(1)-0.5))
	local wind_angle=(map_tilt_angle+random_angle_offset) % (2 * math.pi) --360 degree arc (0-2*pi) normalized towards map_tilt_angle
	-- wind_angle = 328/360 * 2 * math.pi
	-- _G.X = _G.X + 10
	local real_angle
	local stripe={}
	local first_stripe, last_stripe
	local air_moisture_map={}
	local air_temperature_map={}
	local rain_sum=0
	local average_steepness
	local steepness_scaler
	local direction_1,direction_2
	local weight_1,weight_2=0,0
	local SWITCH = false

	do --get steepness data
		local steepness_sum=0
		local height_sum = 0
		local steepness=0
		local max_steepness=0
		local steepness_offset=iindex(1, "steepness")
		local height_offset=iindex(1, "height")
		local water_offset=iindex(1, "water_height")
		local index_multiplier=#tile_tags_numbered
		for i=1, all_tiles_count do
			if tile_map[(i-1)*index_multiplier+water_offset]<1 then
				steepness=tile_map[(i-1)*index_multiplier+steepness_offset]
				steepness_sum=steepness_sum+steepness
				height_sum = height_sum + tile_map[(i-1)*index_multiplier+height_offset]
				if steepness>max_steepness then
					max_steepness=steepness
				end
			end
		end
		average_steepness=steepness_sum/all_tiles_count
		steepness_scaler=5/(max_steepness-average_steepness) -- TODO WTH, DURZI WHY - potential nil division
	end

	local function hex_to_cartesian(q, r, size)
		local x = size * 3/2 * q
		local y = size * math.sqrt(3) * (r + 0.5 * (q % 2))
		return x, y
	end

	local function get_azimuth(q1, r1, q2, r2, size)
		size = size or 1  -- default hex size

		-- Convert both tiles to Cartesian coordinates
		local x1, y1 = hex_to_cartesian(q1, r1, size)
		local x2, y2 = hex_to_cartesian(q2, r2, size)

		-- Calculate differences
		local dx = x2 - x1
		local dy = y2 - y1

		-- Calculate azimuth (0° = north, clockwise)
		local azimuth = math.atan(dx, dy)

		-- Convert to degrees
		local azimuth_deg = math.deg(azimuth)

		-- Normalize to 0-360°
		if azimuth_deg < 0 then
			azimuth_deg = azimuth_deg + 360
		end

		return azimuth_deg
	end

	do --get weather front stripes (line s perpendicular to the wind on order of wind direction)
		--TODO convert to indexes, if possible...
		local perp_dx = math.cos(wind_angle + math.pi / 2)--*1.8 --adjust due to hex grid distortion
		local perp_dy = math.sin(wind_angle + math.pi / 2)
		local center_x = (map_width + 1) // 2
		local center_y = (map_height + 1) // 2
		local side_length = math.max(map_width,map_height)+1

		local function round_point(x, y)
			return {x = math.floor(x + 0.5), y = math.floor(y + 0.5)}
		end

		local base_start = round_point(center_x - side_length * perp_dx, center_y - side_length * perp_dy)
		local base_end   = round_point(center_x + side_length * perp_dx, center_y + side_length * perp_dy)

		-- std_print("HEX LINE   Start x "..base_start.x.."   y "..base_start.y.."    End x "..base_end.x.."   y "..base_end.y)

		real_angle = (360-get_azimuth(base_start.x,base_start.y,base_end.x,base_end.y))*math.pi/180

		local angle2 = 360-get_azimuth(base_start.x,base_start.y,base_end.x,base_end.y)

		-- std_print("HEX LINE   perp_dx "..perp_dx.."   perp_dy "..perp_dy.."   angle: "..wind_angle/math.pi*180 .."   azimuth: "..angle2)

		local function switch_iteration_order(a) --100101 -- 1 for those which NEED switch
			return ((0x25 >> (math.floor(a / 30) % 6)) & 1 == 1 or a%180 == 90 or a%180 == 30) and not (a%180 == 150) --the or angle == 90/270 sadly is needed... makes me thing that something is fucked up in the rest of the code
		end

		if switch_iteration_order(angle2) then
			SWITCH = true
		end
		-- wesnoth.interface.add_chat_message(angle2,SWITCH)

		stripe[0] = hex_line(base_start, base_end,false,true)

		local i = 0
		local a,b = base_start, base_end
		while true do
			i = i + 1
			a,b = left_hex_line(a,b)
			stripe[i] = hex_line(a,b,false,true)
			if #stripe[i] == 0 then
				stripe[i] = nil
				last_stripe = i - 1
				break
			end
		end
		i = 0
		a,b = base_start, base_end
		while true do
			i = i - 1
			a,b = right_hex_line(a,b)
			stripe[i] = hex_line(a,b,false,true)
			if #stripe[i] == 0 then
				stripe[i] = nil
				first_stripe = i + 1
				break
			end
		end
		-- std_print("STRIPES:",first_stripe,last_stripe)

	end

	do --Get two direction indices (0–5) and weights based on wind angle

		-- TODO this could be simplified
		-- part of the weird math comes from the indexing of neighbours, which is different to how radian angle works
		-- future me - rework should be only if I do get an idea of how to store the angle and how to index directions

		local reduction_count = math.ceil(3 * real_angle / math.pi + 2.5)
		local reduced_angle = real_angle + math.pi - reduction_count * (math.pi / 3)
		local dot_x = math.cos(reduced_angle)
		local dot_y = math.sin(reduced_angle)
		local distance_1 = math.sqrt((dot_x - 0.866)^2 + (dot_y + 0.5)^2)
		local distance_2 = math.sqrt((dot_x - 0.866)^2 + (dot_y - 0.5)^2)
		weight_1 = distance_2 / (distance_1 + distance_2)
		weight_2 = distance_1 / (distance_1 + distance_2)
		direction_1 = (1 + reduction_count)%6
		direction_2 = (2 + reduction_count)%6

		if (real_angle*6/math.pi)%6 >= 4 or real_angle == math.pi then -- weird condition also... why the 180?
			direction_1 = (direction_1+3)%6
			direction_2 = (direction_2+3)%6
		end

	end

	--Handle wind by iterating over wind stripes
	do
		local function smooth_stripe(s)
			local updated_array = {}

			-- Smoothing iterations
			for _,l in ipairs(s) do
				local current_temp = air_temperature_map[l]
				local current_moisture = air_moisture_map[l]
				local temp_sum = current_temp
				local moisture_sum = current_moisture
				local adj_count = 1
				for i,adj in ipairs(iget_ring(l,1,1)) do
					if air_moisture_map[adj] then
						temp_sum = temp_sum + air_temperature_map[adj]
						moisture_sum = moisture_sum + air_moisture_map[adj]
						adj_count = adj_count + 1
					end
				end
				local avg_temp = temp_sum / adj_count
				local avg_moisture = moisture_sum / adj_count
				local altered_temp = current_temp + (avg_temp - current_temp) / 4
				local altered_moisture = current_moisture + (avg_moisture - current_moisture) / 4
				updated_array[l]={altered_temp, altered_moisture}
			end

			-- Copy final values to maps
			for _,l in ipairs(s) do
				air_temperature_map[l] = updated_array[l][1]
				air_moisture_map[l] = 	 updated_array[l][2]
			end
		end

		local function terrain_based_adjustments(s)
			for _,l in ipairs(s) do
				local temp = air_temperature_map[l]
				local moisture = air_moisture_map[l]
				local steepness = tile_map[iindex(l, "steepness")]
				local water_height = tile_map[iindex(l, "water_height")]
				local evaporation_factor = (temp + 50) / 50
				local moisture_max = 0
				local moisture_perc = 0
				local rain_amount = 0
				local evaporation = 0
				local elevated_tile = 1
				if steepness > average_steepness then
					elevated_tile = 1 + (steepness - average_steepness) * steepness_scaler
				end
				temp = temp - 2 + (tile_map[iindex(l, "temperature")] - temp) / 10 --adjust based on ground temp
				moisture_max = (temp + 50) * (0.4 + 0.6 / elevated_tile)
				moisture_perc = moisture / moisture_max
				rain_amount = 0.5 * math.min(1, moisture_perc^6)
				if moisture_perc > 1 then --add rain if air_moisture_max exceeded
					rain_amount = math.max(rain_amount, (moisture_perc - 1) * moisture_max)
				end
				if moisture_perc < 1 then
					if water_height > 1 then --lakes and sea
						evaporation = (evaporation_factor * 0.3 * (1 - moisture_perc)^6)
					else
						evaporation = (evaporation_factor * 0.1 * (1 - moisture_perc)^6)
					end
				end
				rain_amount = rain_amount - evaporation
				rain_sum = rain_sum + rain_amount
				air_moisture_map[l] = math.max(0, moisture - rain_amount)
				tile_map[iindex(l, "rain")] = rain_amount
				tile_map[iindex(l, "temperature_air")] = temp
			end
		end

		local function normalize_rain()
			local rain_adjust = (average_rain - rain_sum / all_tiles_count)
			for i = 1, all_tiles_count do
				local rain = tile_map[iindex(i, "rain")]
				tile_map[iindex(i, "rain")] = (rain + rain_adjust) * 30/200 --TODO this should be moved to right place later -- water_simulation_iterations
			end
		end

		std_print("Dir: 0=N, 1=NE, 2=SE, 3=S, 4=SW, 5=NW")
		std_print("UPDATED WIND DIRECtIONS  ",direction_1,"   ",direction_2)

		for iter = first_stripe, last_stripe do
			local s = stripe[iter]

			local start,finish,step = 1,#s,1
			if SWITCH then --switching every iteration is sub-opimal, can be improved to do this when making hex_lines/on the outer stripe iteration
				start,finish,step = #s,1,-1
				-- std_print("SWITCH")
			end

			for i = start, finish, step do
				local l = s[i]
				local a1, a2 = next_in_dir(l, direction_1), next_in_dir(l, direction_2)

				local x,y = index_to_coords(l)
				wesnoth.wml_actions.terrain({terrain="Mv",x=x,y=y})

				if a1 and a2 then
					air_temperature_map[l] = air_temperature_map[a1] * weight_1 + air_temperature_map[a2] * weight_2
					air_moisture_map[l]    = air_moisture_map[a1]	 * weight_1 + air_moisture_map[a2] 	  * weight_2
				else
					local temp = tile_map[iindex(l, "temperature")]
					local steepness = tile_map[iindex(l, "steepness")]
					local elevated_tile = 1
					if steepness > average_steepness then
						elevated_tile=1+(steepness-average_steepness)*steepness_scaler
					end
					temp = temp - 10 + incoming_air_temp_offset
					local moisture = ((temp + 50) * (0.4 + 0.6 / elevated_tile)) * (math.random() / 10 + 0.45)
					air_temperature_map[l] = temp
					air_moisture_map[l] = moisture
				end
			end
			smooth_stripe(s)
			terrain_based_adjustments(s) -- alters values based on terrain and set rain and air temp to tile_map
		end
		normalize_rain() --normalizes rain amount so it matches the average rain input
	end

	-- debug_c = debug_c + 1
	-- std_print("debug: "..debug_c)

	-- WATER INFLOW
	-- CODED MYSELF

	-- TIMES 6, so inflow 1 behaves like inflow 6 while working with the height map, the actuall inflow is then just sixth

	local i = 1
	local index = 1
	local h = tile_map[iindex(i,"height")]
	local last = h
	local last_lowpoint
	local ascending
	local minimums = {}
	local last_minimum
	local starts_ascending
	if h <= tile_map[iindex(map_width2 + 1,"height")] then
		last_lowpoint = 1
		ascending = false
		starts_ascending = false
	else
		last_lowpoint = map_width2 + 1
		ascending = true
		starts_ascending = true
	end
	local water = 1
	while index ~= (map_width2 + map_height) * 2 + 1 do
		index = index + 1
		if index <= map_width + 1 + 1 then
			i = i + 1
		elseif index <= map_width + 1 + map_height + 1 + 1 then
			i = i + map_width2
		elseif index <= map_width * 2 + 2 + map_height + 1 + 1 then
			i = i - 1
		else
			i = i - map_width2
		end

		h = tile_map[iindex(i,"height")]
		-- label(i,h)
		if ascending then
			if h < last then
				if not last_minimum and starts_ascending then
					last_minimum = water
				else
					minimums[last_lowpoint] = (minimums[last_lowpoint] or 0) + water
					if not last_minimum and not starts_ascending then
						last_minimum = last_lowpoint
					end
				end
				ascending = false
				water = 0
				last_lowpoint = i
			end
		else
			if h > last then
				ascending = true
			else
				last_lowpoint = i
			end
		end
		-- debug print
		-- if ascending then
		-- 	label(i,"up")
		-- else
		-- 	label(i,"down")
		-- end
		if i == 1 then
			if starts_ascending then
				minimums[last_lowpoint] = (minimums[last_lowpoint] or 0) + water + last_minimum
			else
				minimums[last_minimum] = (minimums[last_minimum] or 0) + water
			end
		end
		last = h
		water = water + 1
	end
	--above loop is correct

	local function distance_to_border(i)
		local I = i - 1
		local x = I % map_width2
		local y = (I-x) / map_width2
		return math.min(x, map_width - x, y, map_height + 1 - y)
	end

	local water_inflow_factor = 0.05 * 6
	local scale = (map_width + map_height) * 0.5
	local search_radius = scale * 0.2
	local min_depth     = math.floor(scale * 0.1)

	local visited = {}

	for i,w in pairs(minimums) do
		w = (w*10/math.sqrt(map_width * map_height))^2 * water_inflow_factor


		local pq      = create_priority_queue()
		local start_h = tile_map[iindex(i, "height")]

		pq.insert(i, start_h)   -- cost = max_height seen on path (minimax key)
		local ridge_height = math.huge

		while not pq.empty() do
			local loc, max_h = pq.pop()

			if visited[loc] == i then goto continue end
			visited[loc] = i

			if distance_to_border(loc) >= min_depth then
				ridge_height = max_h  -- first pop in minimax = globally optimal
				break
			end

			for _, nb in ipairs(adjacent_locations[loc]) do
				if visited[nb] ~= i and ihex_distance(nb, i) <= search_radius then
					local new_max = math.max(max_h, tile_map[iindex(nb, "height")])
					pq.insert(nb, new_max)
				end
			end

			::continue::
		end

		-- if true then
		-- label(i,"X")
		if ridge_height - start_h <= 2 * w then
			std_print("water height", w,i)
			--TODO this is experimental inflow formula and it might be really broken on different map sizes
			minimums[i] = w
		else
			minimums[i] = nil
		end
	end

	local water_inflow = {}
	while next(minimums) do -- we have a graph, with some water columns on it, we flatten the basin in which the column stands and we send rest of the water to the closest, most downhil basin - that happens just like twice per map
		local i,w = next(minimums)

		minimums[i] = nil
		if tile_map[iindex(i,"height")] <= level_sea_surface then goto skip end
		local tiles = {i}
		local tiles_n = 1
		local left = i
		local right = i
		local height = tile_map[iindex(i,"height")] + (water_inflow[i] or 0)
		local n,nh,wch
		while w ~= 0 do
			local l = next_on_border_left(left)
			local r = next_on_border_right(right)
			local lh = tile_map[iindex(l,"height")] + (water_inflow[l] or 0)
			local rh = tile_map[iindex(r,"height")] + (water_inflow[r] or 0)
			if lh < rh then
				left = l
				nh = lh
				n = l
			else
				right = r
				nh = rh
				n = r
			end
			if nh < height then
				local m = n
				do -- not mandatory, but speedruns creating few minimums
					if lh < rh then -- very weird, does nothing
						local m2 = next_on_border_left(n)
						while tile_map[iindex(m,"height")] + (water_inflow[m] or 0) > tile_map[iindex(m2,"height")] + (water_inflow[m2] or 0) do
							m = m2
							m2 = next_on_border_left(m2)
						end
					else
						local m2 = next_on_border_right(n)
						while tile_map[iindex(m,"height")] + (water_inflow[m] or 0) > tile_map[iindex(m2,"height")] + (water_inflow[m2] or 0) do
							m = m2
							m2 = next_on_border_right(m2)
						end
					end
				end
				minimums[m] = (minimums[m] or 0) + w
				w = 0
			else
				wch = math.min((nh - height) * tiles_n, w)
				height = height + wch / tiles_n
				w = w - wch
				if w ~= 0 then
					-- std_print("SHOULD BE EQUAL: ",nh,height)
					tiles_n = tiles_n + 1
					tiles[tiles_n] = n
				else

				end
			end
		end

		for u,i in ipairs(tiles) do
			-- print("water added tile: "..i.." water pushed: "..height - tile_map[iindex(i,"height")] - (water_inflow[i] or 0).." water inflow before was: "..(water_inflow[i] or 0))
			-- TOTALW = TOTALW + height - tile_map[iindex(i,"height")] - (water_inflow[i] or 0)
			water_inflow[i] = height - tile_map[iindex(i,"height")]
		end
		::skip:: -- skipping if we would otherwise have water inflow in the ocean
	end

	for i,w in pairs(water_inflow) do
		tile_map[iindex(i,"rain")] = tile_map[iindex(i,"rain")] + w/6 -- to make it more spread out, is tied to the max flow being one sixth
		border_drain_map[i] = 0
		-- label(i,tile_map[iindex(i,"height")]//1,"250,0,250")
		--TODO check how rain(not inflow) on sea works
	end
end

function pair_adjacent(a,b)
	if b > a then
		local c = b
		b = a
		a = c
	end
	local d = a - b
	if d == map_width2 then
		local e = a % map_width2
		if e & 1 == 0 then
			if e == 0 then
				return {b-1}
			else
				return {b-1, b+1}
			end
		else
			if e == 1 then
				return {a+1}
			else
				return {a-1, a+1}
			end
		end
	elseif d == 1 then
		if a % map_width2 & 1 == 0 then
			if a <= map_width2 then
				return {a+map_width2}
			elseif a > all_tiles_count - map_width2 then
				return {b-map_width2}
			else
				return {b-map_width2,a+map_width2}
			end
		else
			if a <= map_width2 then
				return {b+map_width2}
			elseif a > all_tiles_count - map_width2 then
				return {a-map_width2}
			else
				return {b+map_width2,a-map_width2}
			end
		end
	else
		return {a-map_width2,b+map_width2}
	end
end

local function simulate_moving_water()
	local TAG_HEIGHT = tile_tags_indices["height"]
	local TAG_WH = tile_tags_indices["water_height"]
	local TAG_WHCHANGE = tile_tags_indices["water_height_change"]
	local TAG_SEDIMENT = tile_tags_indices["water_sediment"]
	local TAG_SDCHANGE = tile_tags_indices["water_sediment_change"]
	local TAG_HCHANGE = tile_tags_indices["height_change"]
	local TAG_FLOW = tile_tags_indices["water_flow"]
	local TAG_RAIN = tile_tags_indices["rain"]

	local tile, fall, water_height, height, sediment, height_difference_sum, height_change
	local falls

	local ab, height_difference

	local outflowing_water

	local water_amount, stream_power, flow_depth, flow_velocity, sediment_capacity, total_sediment_flow

	local sediment_flow, erosion, sediment_eroded_factor = {}, {}, {}

	local wh, whc, rain

	for water_cycle = 1, water_simulation_iterations do

		for idx = 1, all_tiles_count do --this loop takes 94% of the water simulation
			tile = iindex(idx)
			water_height = tile_map[tile + TAG_WH]
			if water_height == 0 then goto next end
			height = tile_map[tile + TAG_HEIGHT]
			height_change = tile_map[tile + TAG_HCHANGE]
			sediment = tile_map[tile + TAG_SEDIMENT]
			height_difference_sum = 0

			falls = {}
			local edge_fall_height = 0
			local num_edges = 6 - #adjacent_locations[idx]
			if num_edges > 0 then --TODO edges
				--TODO rework, not sure how tho

				edge_fall_height = math.max(0,
					num_edges * (height + water_height - math.max(height, level_sea_surface)) * (border_drain_map[idx] or 1)
				)
				height_difference_sum = height_difference_sum + edge_fall_height
			end

			for unused, i in ipairs(adjacent_locations[idx]) do
				ab = iindex(i)
				height_difference = height + water_height - tile_map[ab + TAG_HEIGHT] - tile_map[ab + TAG_WH]

				if height_difference > 0 then
					height_difference_sum = height_difference_sum + height_difference
					falls[#falls + 1] = {i = i, h = height_difference}
				end
			end

			if height_difference_sum > 0 then
				outflowing_water = math.min(water_height, height_difference_sum / 6) --2 (obvisouly, never give more than you end up with) * 3 --arbitary value, to prevent there&back waves on lakes
				tile_map[tile + TAG_WHCHANGE] = tile_map[tile + TAG_WHCHANGE] - outflowing_water
				tile_map[tile + TAG_FLOW] = outflowing_water

				total_sediment_flow = 0

				-- local total_sed = 0
				--TODO add rain erosion (inflow)
				for iter, f in ipairs(falls) do
					fall = iindex(f.i)

					water_amount = outflowing_water * f.h / height_difference_sum

					local river_width_fraction = math.min(1.0, (water_amount / 0.02)^0.5) --arbitary value, doesn't break nothing, evenly spread, just doesn't seem to affect much - so far

					stream_power = water_amount^0.5 * f.h^0.6 / 20 --TWEAKABLE 3.8 - 20
					flow_depth = water_height / river_width_fraction
					flow_velocity = (water_amount / flow_depth)^0.5 * f.h^0.3 -- rough approximation
					sediment_capacity = flow_velocity^2 * 200 / flow_depth --TWEAKABLE 50 - 1000 --do I divide by water_height?
					sediment_flow[iter] = water_amount > 0 and math.min(water_amount * sediment / water_height, sediment_capacity) or 0
					erosion[iter] = math.min(stream_power, sediment_capacity - sediment_flow[iter]) --+ 1 * math.min(0.1,water_amount) -- ... no visible effect rn??? TODO rewise, may need tweaking, may be wrong
					sediment_eroded_factor[iter] = river_width_fraction
					--maybe remove the math.min()

					tile_map[fall + TAG_WHCHANGE] = tile_map[fall + TAG_WHCHANGE] + water_amount
					height_change = height_change - erosion[iter]

					total_sediment_flow = total_sediment_flow + sediment_flow[iter]
				end

				local sediment_flow_factor = 1

				local mult = 1/6
				local sediment_settled = 0

				--WITH THIS PART COMMENTED OUT, that is the standart behaviour, without any sediment, making it only relevant, that river does not erode, if it eroded a lot already before
				if sediment > total_sediment_flow then

					sediment_settled = (sediment - total_sediment_flow) / 6
					sediment_flow_factor = sediment / (total_sediment_flow + sediment_settled)
					sediment_settled = sediment_settled * sediment_flow_factor / 10
					-- std_print("SEDIMENTING",sediment - total_sediment_flow * sediment_flow_factor - sediment_settled)
				end
				--END OF THE PART

				tile_map[tile + TAG_HCHANGE] = height_change + sediment_settled
				tile_map[tile + TAG_SEDIMENT] = 0--tile_map[tile + TAG_SEDIMENT] - sediment_settled - total_sediment_flow * sediment_flow_factor

				for iter, f in ipairs(falls) do
					fall = iindex(f.i)
					tile_map[fall + TAG_SDCHANGE] = tile_map[fall + TAG_SDCHANGE] + erosion[iter] * sediment_eroded_factor[iter] + sediment_flow[iter] * sediment_flow_factor
				end
			end

			::next::
		end

		for i = 1, all_tiles_count do --this loop takes just 6% of the water simulation
			tile = iindex(i)
			wh = tile_map[tile + TAG_WH]
			whc = tile_map[tile + TAG_WHCHANGE]
			rain = tile_map[tile + TAG_RAIN]

			tile_map[tile + TAG_WH] = math.max(wh + whc + rain,0)--evaporation is in rain, don't want negative water level
			tile_map[tile + TAG_HEIGHT] = tile_map[tile + TAG_HEIGHT] + tile_map[tile + TAG_HCHANGE] --+ tile_map[tile + TAG_SEDIMENT] * 0.01 --this may not be idea way to deposit?
			tile_map[tile + TAG_SEDIMENT] = tile_map[tile + TAG_SEDIMENT] + tile_map[tile + TAG_SDCHANGE]+ (rain > 0.01 and rain * 20 or 0) -- TODO arbitrary treshold to identify water inflow, also the the amount of sediment should vary depending on map specificics

			if water_cycle ~= water_simulation_iterations then
				tile_map[tile + TAG_WHCHANGE] = 0
				tile_map[tile + TAG_SDCHANGE] = 0
				tile_map[tile + TAG_HCHANGE] = 0
				tile_map[tile + TAG_FLOW] = 0	--redundant, only keep in last loop
			end

			::continue::
		end
	end
end

local function update_temperature_map() --TODO look into this, it's old
	--Air temp effect
	for i = 1, all_tiles_count do
		--tile_map[iindex(i, "temperature")]=tile_map[iindex(i, "temperature")]+(tile_map[iindex(i, "temperature_air")]-tile_map[iindex(i, "temperature")])/2 --TODO temperature of air has to use different system compatible with new temperature calculations
		-- test[2][i]=tile_map[iindex(i, "temperature")]
	end--Shadow from nearby heights temp effect
	local steepness=0
	local steepness_level=0
	local steepness_adjacent=0
	local steepness_adjacent_level=0
	for i = 1, all_tiles_count do
		if tile_map[iindex(i, "height")] then
			--TODO Is this really the best way? I believe it can be done better
			steepness = tile_map[iindex(i, "steepness")]
			if steepness >= level_steepness_impassable_mountains_min then
				steepness_level = 2.5
			elseif steepness >= level_steepness_mountains_min then
				steepness_level = 2
			elseif steepness >= level_steepness_hills_min then
				steepness_level = 1.5
			else
				steepness_level = 1
			end
			for iter,i2 in ipairs(adjacent_locations[i]) do
				if tile_map[iindex(i2, "height")] and (iter==2 or iter==4 or iter==6) then --se, s ,sw --That isn't true any more --TODO, rething?
					steepness_adjacent = tile_map[iindex(i2, "steepness")] + tile_map[iindex(i2, "water_height")]

					--TODO Is this really the best way? I believe it can be done better
					if steepness_adjacent >= level_steepness_impassable_mountains_min then
						steepness_adjacent_level = 2.5
					elseif steepness_adjacent >= level_steepness_mountains_min then
						steepness_adjacent_level = 2
					elseif steepness_adjacent >= level_steepness_hills_min then
						steepness_adjacent_level = 1.5
					else
						steepness_adjacent_level = 1
					end
					if steepness_adjacent_level > steepness_level then --TODO if reworked double check whether > or >= goes there
						tile_map[iindex(i, "temperature")] = tile_map[iindex(i, "temperature")] - (steepness_adjacent_level-steepness_level)
						-- test[3][i] = tile_map[iindex(i, "temperature")]
					end
				end
			end
		end
	end

	--Shift the entire map down in temp so that we reach the targeted snow tiles --TODO, check if it's a water tile
	--TODO ugh... this is a mess...
	if snow_terrain_goal>0 then
		local candidate_list={}
		local count=0
		local temp=0
		for i = 1, all_tiles_count do
			if iis_on_map(i) then--it was only on playable map, effective change is so small, I don't really care...
				temp=tile_map[iindex(i, "temperature")]
				count=count+1
				candidate_list[count]={temp,i}
			end
		end

		--Issue warning
		if count<snow_terrain_goal then
			wesnoth.interface.add_chat_message("Map generation issue: Could not find enough suitable tiles to put snow on.")
		end

		--Sort
		table.sort(candidate_list, function(a, b) return a[1] < b[1] end)

		--Get adjustment amount
		for i,t in ipairs(candidate_list) do
			if i>=snow_terrain_goal or i==count then
				freeze_point=t[1]
				break
			end
		end
	else
		freeze_point = -9999
	end
	deep_water_freeze_point=freeze_point-5
	shallow_water_freeze_point=freeze_point-1.5
	ford_freeze_point=freeze_point-0.5
end

level_water_reef_max = -1 --if not set properly  ( it shouldn't be even ever required by the code, if we don't run the setup (no water), but a -1 as a fallback cannot hurt)

TEST1 = {}
TEST2 = {}

local function recalculate_water_thresholds()

	--Shift thresholds so that we reach the targeted freshwater tiles
	local candidate_list = {}
	local count = 0
	local water_tile_goal = freshwater_terrain_goal + seawater_terrain_goal
	if water_tile_goal == 0 then
		level_water_deep_min = 9999
		level_water_shallow_min = 9999
		level_water_ford_min = 9999
		level_steepness_reef_min = 9999
		return
	end

	local water
	for i = 1, all_tiles_count do
		water = tile_map[iindex(i, "water_height")]
		if water > 0 then
			count = count + 1
			candidate_list[count] = {water,i}
		end
	end

	--TODO make sure we never have less candidates than is the goal --TODO --TODO --TODO
	if water_tile_goal > count then
		water_tile_goal = count
	end

	--Sort
	table.sort(candidate_list, function(a, b) return a[1] > b[1] end)

	--Set water thresholds
	local first_freshwater = math.max(freshwater_terrain_goal, all_tiles_count * 0.1)
	-- 10% of the map tiles counts as a freshwater, this basically adds 1% of map tiles to be shallow water (if terrain goal allows it)
	-- that... not sure we need that, feels kinda arbitary, but why not?

	local deep_goal = 		math.floor(0.15 * freshwater_terrain_goal - 0.1 * first_freshwater + 0.5  * seawater_terrain_goal + 0.5)
	local shallow_goal = 	math.floor(0.55 * freshwater_terrain_goal + 0.1 * first_freshwater + 0.45 * seawater_terrain_goal + 0.5)
	-- Freshwater 5% deep, 65% shallow, 30% ford
	-- Deep Water 50% deep, 45% shallow, 5%  ford

	if deep_goal < 0 then
		shallow_goal = shallow_goal + deep_goal -- since deep_goal is negative, we add it
		deep_goal = 0
	end

	--fallbacks if things get to value 0
	level_water_deep_min = 		deep_goal > 0 					and candidate_list[deep_goal][1] 				or 9999
	level_water_shallow_min = 	shallow_goal + deep_goal > 0 	and candidate_list[shallow_goal + deep_goal][1] or 9999
	level_water_ford_min = 		water_tile_goal > 0				and candidate_list[water_tile_goal][1]			or 9999

	reef_candidate_list = {}
	local r_c = 0
	-- notice !!!IMPORTANT!!! r_c == #reef_candidate_list, I use r_c with this assumption

	local start = deep_goal + shallow_goal // 2 + 1 -- //2 is arbitrary, can be changd to throw away more deepest tiles
	level_water_reef_max = start > 1 and candidate_list[start - 1][1] or level_water_shallow_min
	for iter = start, deep_goal + shallow_goal do
		local i = candidate_list[iter][2]
		local steepness = tile_map[iindex(i, "steepness")]
		if steepness > 0 then
			r_c = r_c + 1
			reef_candidate_list[r_c] = {steepness, i} --here i is redundant

			x,y = index_to_coords(i)
			TEST1[#TEST1 + 1] = {x,y}
			-- std_print(x,y)
		else
			-- std_print("FLAT") --TODO real problem rn is that the heightmap is too flat... which is weird... maybe because it's sea?
		end
		-- if candidate_list[iter][1] >= level_water_reef_max then
		-- 	std_print("BROKEN")
		-- end
	end

	--Sort reef canidates
	table.sort(reef_candidate_list, function(a, b) return a[1] > b[1] end)

	--Set reef threshold
	reef_goal = math.floor(shallow_goal * reef_factor * (mountain_terrain_factor * 0.5 + 0.05)) --TODO local
	if reef_goal > r_c then
		reef_goal = r_c
	end
	--STILL get too few reefs (around 1-2 less, than needed) and never seen it being more than the goal - to be investigated

	buffer_count = reef_goal * 2 --this 2 is arbitrary, if we want more noise, up the number - if we want less noise lower it (bringing it to 1 makes the algorithm to select only X of steepest tiles, with no randomness)
	if buffer_count > r_c then
		buffer_count = r_c
	end --1. double of the goal... every other picked tile is reef then 2. if not enought tiles for that, we take all the tiles we have
	if buffer_count ~= 0 then
		reef_placement_chance = reef_goal / buffer_count
		level_steepness_reef_min = reef_candidate_list[buffer_count][1]
	else
		reef_placement_chance = 0
		level_steepness_reef_min = math.huge
	end
	std_print("shallow_goal  "..shallow_goal.."  deep_goal + shallow_goal - start  "..deep_goal + shallow_goal - start)
	std_print("reef candidates  "..r_c.."  goal  "..reef_goal.."   buffer_count  "..buffer_count.."  reef_placement_chance  "..reef_placement_chance)
end

-- this is a solution to a swamps blocking rivers
-- USE FOR and only terrain assignment and terrain assigned checks
function tile_steepness(i)
	-- 72.64 * all_tiles_count^(-0.2723) is a sampled guess that does correlate with the total steepness
	return tile_map[iindex(i, "steepness")] - tile_map[iindex(i, "water_flow")] * 200 * all_tiles_count^(-0.2723)
end

local function recalculate_mountain_thresholds()
	--Quick fallback
	if mountain_terrain_goal == 0 then
		level_steepness_hills_min = 9999
		level_steepness_mountains_min = 9999
		level_steepness_impassable_mountains_min = 9999
		return
	end

	--Make canidate list
	candidate_list = {}
	local count = 0
	for i = 1, all_tiles_count do
		if tile_map[iindex(i, "water_height")] < level_water_ford_min then
			count = count + 1
			candidate_list[count] = {tile_steepness(i), i} -- the tile index is redundant, but may be usefull in the future
		end
	end

	--If not enought candidates then update the goal to be possible
	if count < mountain_terrain_goal then
		mountain_terrain_goal = count
	end

	--Set mountain type goals
	local mountain_goal = math.floor(mountain_terrain_goal * (0.5 * random_bell_curve(2)))	--share of mountains and impassable mountains --25%
	local impassable_mountain_goal = math.floor(mountain_goal * (0.4 * random_bell_curve(2)))	--20% of mountains
	-- !!! only every other high enough mountain will become impassable at the end!!!

	--Sort by steepness
	table.sort(candidate_list, function(a, b) return a[1] > b[1] end)

	--Assign the borderlines
	level_steepness_impassable_mountains_min = impassable_mountain_goal > 0 and candidate_list[impassable_mountain_goal][1] or candidate_list[1][1] * 1.2 --just over the limit
	level_steepness_mountains_min = candidate_list[mountain_goal][1]
	-- print("hills   "..candidate_list[mountain_terrain_goal][1],"mountain_terrain_goal   "..mountain_terrain_goal)
	level_steepness_hills_min = candidate_list[mountain_terrain_goal][1]
	-- inspect()
end

local function recalculate_wetland_thresholds()
	local candidate_list = {}
	local water_height
	local count = 0
	for i = 1, all_tiles_count do
		water_height = tile_map[iindex(i, "water_height")]
		if tile_steepness(i) < level_steepness_hills_min and water_height < level_water_ford_min and water_height > 0 and tile_map[iindex(i, "height")] > (level_sea_surface + swamp_sea_height_dif)then
			--TODO update the swamps near sea handling
			count = count + 1
			candidate_list[count] = {water_height, i}
		end
	end

	--Cut away some of swamp_terrain_goal to compensate for later adding kelp tiles, which counts as a swamp tile
	swamp_terrain_goal = math.floor(swamp_terrain_goal - (swamp_terrain_goal * 0.3 * (seawater_terrain_factor + freshwater_terrain_factor)))

	if count < swamp_terrain_goal then
		swamp_terrain_goal = count
	end

	--Sort
	table.sort(candidate_list, function(a, b) return a[1] > b[1] end)


	--TODO directly get it
	--Set new thresholds
	local step=1
	if swamp_terrain_goal == 0 then
		level_water_reed_min = level_water_ford_min
		level_water_mud_min = level_water_ford_min
		step = 3
	end
	local reed_goal = math.floor(swamp_terrain_goal * (0.75 + math.random() * 0.2))
	local dark_dirt_goal = math.min( ((count - swamp_terrain_goal) / 5), (flatland_terrain_goal / 10) ) * (0.75 + math.random() / 4)
	local regular_dirt_goal = math.min(((count - swamp_terrain_goal) / 5), (flatland_terrain_goal / 10)) * (0.75 + math.random() / 4)
	for i,t in ipairs(candidate_list) do
		if step==1 and i>=reed_goal then
			level_water_reed_min=t[1]
			step=2
		end
		if step==2 and i>=swamp_terrain_goal then
			level_water_mud_min=t[1]
			step=3
		end
		if step==3 and i>=(dark_dirt_goal+swamp_terrain_goal) then
			level_water_dark_dirt_min=t[1]
			step=4
		end
		if step==4 and i>=(regular_dirt_goal+dark_dirt_goal+swamp_terrain_goal) then
			level_water_regular_dirt_min=t[1]
			break
		end
	end
end

--TODO NOW
-- math.random() comparisons + gaus
-- too many FLAT tiles... weird
-- (too many steepness == 0)

local function generate_soil_moisture()
	local max_water = level_water_regular_dirt_min
	local moisture
	local water
	local rainfall = 0
	local evaporation = 0

	for i = 1, all_tiles_count do
		water = tile_map[iindex(i, "water_height")]
		if water >= max_water then
			moisture = 1 --Over saturation
		else
			moisture = water / max_water --Moisture from water above
		end
		tile_map[iindex(i, "soil_moisture")] = moisture
	end-- Smooth to simulate the groundwater being shared to adjacant tiles

	for i = 1, all_tiles_count do
		water=tile_map[iindex(i, "water_height")]
		moisture=tile_map[iindex(i, "soil_moisture")] --Get groundwater moisture
		rainfall=tile_map[iindex(i, "rain")]
		if rainfall<0 and moisture>0 then --Remove moisture from evaporation
			evaporation=-rainfall
			moisture=moisture/(1+evaporation)
		end
		if water >= max_water then
			moisture = water / max_water --Reset for max moisture over saturation
		else
			moisture = moisture + ((1 - moisture) * (water / max_water)) --Moisture from water on this tile
		end
		if moisture < 1 and rainfall > 0 then --Add moisture from rainfall
			moisture = moisture + (1 - moisture) * math.min((1 + rainfall) / 10, 1)
		end
		if moisture > 2 then
			moisture = 2
		end
		tile_map[iindex(i, "soil_moisture")] = moisture
	end

	smooth_tile_map("soil_moisture", math.random(5, 15)) --TODO the smoothening should be based on map scale

	--add moisture to water tiles
	for i = 1, all_tiles_count do
		local water = tile_map[iindex(i, "water_height")]
		local moisture = tile_map[iindex(i, "soil_moisture")]
		if water >= level_water_shallow_min then
			tile_map[iindex(i, "soil_moisture")] = moisture + 10
		elseif water >= level_water_ford_min then
			tile_map[iindex(i, "soil_moisture")] = moisture + 4
		elseif water >= level_water_mud_min then
			tile_map[iindex(i, "soil_moisture")] = moisture + 2
		end
	end
end

local function recalculate_dryland_thresholds() --also does beaches
	local candidate_list={}
	local remaining_count=0

	do--First we handle beaches, since they counts as deserts in this game

		beaches_mult = {}
		for i = 1, all_tiles_count do
			beaches_mult[i] = math.random()
		end
		ismooth_map(beaches_mult,map_smoothing_factor*3,map_smoothing_factor)


		tmp_map = {}
		for i = 1, all_tiles_count do
			tmp_map[i] = tile_map[iindex(i,"water_flow")]
		end
		ismooth_map(tmp_map,5,1)
		tmp_map2 = {}
		for i = 1, all_tiles_count do
			tmp_map2[i] = tile_map[iindex(i,"water_height")]
		end
		-- max_flood_map(tmp_map2,10,0.3, 0.2) -- TODO rename the function
		ismooth_map(tmp_map2,15,1)
		for i = 1, all_tiles_count do
			tmp_map[i] = tmp_map[i] * 10 * (beaches_mult[i] + 0.2) + tmp_map2[i] * (beaches_mult[i] + 0.2)
			--TODO tweak the multipliers
			--with randomness we get less polished beaches, looking more natural
		end
		--TODO test for islands
		--TODO make swamp water to push the beaches back
		local c = 1
		for i = 1, all_tiles_count do
			if tile_map[iindex(i,"water_height")] < level_water_mud_min and tile_steepness(i) < level_steepness_hills_min then
				candidate_list[c] = {tmp_map[i],i}
				c = c + 1
				-- label(i,math.floor(tmp_map2[i]*1000))
			end
		end

		local beach_goal=seawater_terrain_goal*0.2+freshwater_terrain_goal*0.1 --set beach tile count goal
		beach_goal=math.floor(math.min(beach_goal, (flatland_terrain_goal+desert_terrain_goal)/2))
		remaining_count = beach_goal

		table.sort(candidate_list, function(a, b) return a[1]>b[1] end) -- sort candidate_list
		desert_terrain_goal = math.max(0, desert_terrain_goal - beach_goal) --subtract count from desert_terrain_goal
		for u,tile in ipairs(candidate_list) do --set beach_map
			if remaining_count > 0 and tile[1] > 0 then
				tile_map[iindex(tile[2], "is_beach")]=1
				remaining_count=remaining_count-1
			else
				break
			end
		end
	end

	--Shift thresholds so that we reach the targeted desert tiles
	candidate_list={}
	local count=0
	local moisture=0
	for i = 1, all_tiles_count do
		moisture=tile_map[iindex(i, "soil_moisture")]
		if tile_map[iindex(i, "water_height")] < level_water_regular_dirt_min and tile_steepness(i) < level_steepness_hills_min then
			count=count+1
			candidate_list[count]={moisture,i}--TODO the nestet table, not i isn't needed, check other candidate lists too!
		end
	end

	--Issue warning
	if count<desert_terrain_goal then
		wesnoth.interface.add_chat_message("Map generation issue: Could not find enough suitable tiles to put deserts on.")
		desert_terrain_goal=count
	end

	--Sort
	table.sort(candidate_list, function(a, b) return a[1] < b[1] end)

	--Vars
	local step = 1
	if desert_terrain_goal == 0 then
		level_moisture_desert_max = -1
		step = 2
	end
	dry_terrain_factor = math.max(0, 0.4 + (desert_terrain_factor * 3) - (snow_terrain_factor * 4))
	if is_autumn then
		dry_terrain_factor = math.min(dry_terrain_factor+0.6,0.9)
	end
	local allocated_dry_tiles=math.min(count-desert_terrain_goal, flatland_terrain_goal*dry_terrain_factor*(0.9+math.random()/5))
	dry_terrain_factor=allocated_dry_tiles/all_tiles_count
	local dry_dirt_goal=math.floor(allocated_dry_tiles*0.3*(0.75+math.random()/2)+0.5)	--30% dry dirt (of allocated flattland)
	local dry_grass_goal=math.floor(allocated_dry_tiles*0.35*(0.75+math.random()/2)+0.5) --35% dry gras
	local semi_dry_grass_goal=allocated_dry_tiles-dry_dirt_goal-dry_grass_goal			--35% semi-dry grass
	if is_autumn then --shift it around is in the "fall" season so that we dont get so many dirt tiles
		dry_grass_goal=dry_grass_goal+dry_dirt_goal*0.8
		dry_dirt_goal=dry_dirt_goal*0.2
	end

	--Set new thresholds
	for i,t in ipairs(candidate_list) do
		if step==1 and i>=desert_terrain_goal then
			level_moisture_desert_max = t[1]
			step = 2
		end
		if step==2 and i>=(dry_dirt_goal+desert_terrain_goal) then
			level_moisture_dry_dirt_max = t[1]
			step=3
		end
		if step==3 and i>=(dry_grass_goal+dry_dirt_goal+desert_terrain_goal) then
			level_moisture_dry_grass_max = t[1]
			step=4
		end
		if step==4 and i>=(semi_dry_grass_goal+dry_grass_goal+dry_dirt_goal+desert_terrain_goal) then
			level_moisture_semi_dry_grass_max = t[1]
			break
		end
	end
end

local function get_forest_type(i)

	local sea_dist_max = forest_avoid_sea_factor * 30
    local wanted_moisture_pine = level_moisture_dry_grass_max
	local wanted_moisture_deciduous = 0.5 + level_moisture_semi_dry_grass_max / 2
	local wanted_moisture_mixed = (wanted_moisture_pine + wanted_moisture_deciduous) / 2
	local wanted_moisture_savanna = level_moisture_dry_dirt_max
	local wanted_moisture_jungle = level_moisture_semi_dry_grass_max * 1.2
	local wanted_moisture_desert = math.max(0.4, level_moisture_desert_max - 0.1)

	local function distance_from_range(x, min, max)
		if x < min then
			return ((min - x)/10 + 1)^2
		elseif x > max then
			return ((x - max)/10 + 1)^2
		else
			return  math.abs(2*x - max - min)/(max-min)
		end
	end

	local pine_tmin = -30
	local pine_tmax = 5
	local mixed_tmin = 0
	local mixed_tmax = 15
	local deciduous_tmin = 10
	local deciduous_tmax = 20
	local jungle_tmin = 25
	local jungle_tmax = 45
	local savanna_tmin = 20
	local savanna_tmax = 40
	local desert_tmin = 25
	local desert_tmax = 50


	local m = tile_map[iindex(i, "soil_moisture")]
	local sea = tile_map[iindex(i, "height")] - level_sea_surface
	local sea_penalty = (sea_dist_max - math.min(sea_dist_max, sea)) / sea_dist_max
	local temp = tile_map[iindex(i, "temperature")]
	local b = tile_map[iindex(i, "is_beach")] * 2 --TODO set the value

	local wa = false
	for unused,i2 in ipairs(iget_ring(i,0,1)) do
		if tile_map[iindex(i2, "water_height")] >= level_water_regular_dirt_min then
			wa=true
			break
		end
	end

	--max_temperature
	local moisture_mult = 2
	local values = {
		-moisture_mult * (math.abs(m-wanted_moisture_pine)+1)^2		- distance_from_range(temp, pine_tmin, pine_tmax) - 0.5 * b,--pine
		-moisture_mult * (math.abs(m-wanted_moisture_mixed)+1)^2	- distance_from_range(temp, mixed_tmin, mixed_tmax) - 1 * b, --mixed
		-moisture_mult * (math.abs(m-wanted_moisture_deciduous)+1)^2- distance_from_range(temp, deciduous_tmin, deciduous_tmax) - 1.5 * b,--deciduous
		-moisture_mult * (math.abs(m-wanted_moisture_savanna)+1)^2 	- distance_from_range(temp, savanna_tmin, savanna_tmax) - 0.5 * b,--savanna
		-moisture_mult * (math.abs(m-wanted_moisture_jungle)+1)^2	- distance_from_range(temp, jungle_tmin, jungle_tmax) + (wa and 0.1 or -0.1) - 0.3 * b,--jungle
		-moisture_mult * (math.abs(m-wanted_moisture_desert)+1)^2	- distance_from_range(temp, desert_tmin, desert_tmax),--desert
	}
	local max_val = values[1]
	local best_type = 1
	--std_print(temp,m,values[1],values[2],values[3],values[4],values[5])

	for type = 2, #values do
		if values[type] > max_val then
			max_val = values[type]
			best_type = type
		end
	end

	max_val = (max_val - sea_penalty) * random_bell_curve(forest_grouping_factor)

	return best_type, max_val
end

local function place_forest(i,type,dense_chance)
	type = type or tile_map[iindex(i, "forest_type")]
	dense_chance = dense_chance or 0.7 -- 0.7 means 30% to be dense, naming is unclear
	local dead = math.random() < (0.02 - math.min(0, (tile_map[iindex(i, "soil_moisture")] - level_moisture_dry_grass_max) / 2)) --dead is valid only for some trees, if we get dead palms and shrubs, we need to edit the dead calculations
	local temp = tile_map[iindex(i, "temperature")]
	if (type == 1 or type == 2) and math.random() < 0.02 then --Great tree
		if dead then
			tile_map[iindex(i, "overlay")]="Fetd" --Dead Great Tree
		elseif temp < freeze_point -0.5 then
			tile_map[iindex(i, "overlay")]="Feta" --Snowy Great Tree
		else
			tile_map[iindex(i, "overlay")]="Fet" --Great Tree
		end
	elseif (type == 3 or type == 4) and math.random() < 0.02 and dead then
		tile_map[iindex(i, "overlay")]="Feth" --Dead Great Oak
	elseif type == 1 then
		if temp< freeze_point -0.5 then
			tile_map[iindex(i, "overlay")]="Fpa" --Snowy Pine Forest
		else
			tile_map[iindex(i, "overlay")]="Fp" --Pine Forest
		end
	elseif type == 2 then
		if temp < freeze_point + 1 or dead then
			if temp< freeze_point -0.5 then
				tile_map[iindex(i, "overlay")]="Fma" --Snowy Mixed Forest
			else
				tile_map[iindex(i, "overlay")]="Fmw" --Winter Mixed Forest
			end
		else
			if is_autumn then
				tile_map[iindex(i, "overlay")]="Fmf" --Fall Mixed Forest
			else
				tile_map[iindex(i, "overlay")]="Fms" --Summer Mixed Forest
			end
		end
	elseif type == 3 then
		if  temp < freeze_point + 1 or dead then
			if temp< freeze_point -0.5 then
				tile_map[iindex(i, "overlay")]="Fda" --Snowy Deciduous Forest
			else
				tile_map[iindex(i, "overlay")]="Fdw" --Winter Deciduous Forest
			end
		else
			if is_autumn then
				tile_map[iindex(i, "overlay")]="Fdf" --Fall Deciduous Forest
			else
				tile_map[iindex(i, "overlay")]="Fds" --Summer Deciduous Forest
			end
		end
	elseif type == 4 then
		tile_map[iindex(i, "overlay")]="Fts" --Savanna
	elseif type == 5 then
		if tile_map[iindex(i, "soil_moisture")] >= level_moisture_semi_dry_grass_max * 1.5 then --TODO test and see if not too many rainforests
			tile_map[iindex(i, "overlay")]="Ftr" --Rainforest
		elseif math.random() > dense_chance then
			tile_map[iindex(i, "overlay")]="Ftp" --Dense Palm Forest
		else
			tile_map[iindex(i, "overlay")]="Ft" --Tropical Forest
		end
	elseif type == 6 then
		if math.random() > dense_chance then --forests in better conditions are more likely to be dense
			tile_map[iindex(i, "overlay")]="Ftp" --Dense Palm Forest
		else
			tile_map[iindex(i, "overlay")]="Ftd" --Palm Forest
		end
	end
	iupdate_tile_tags(i)
end

local function create_forests()
    local candidates = {}
    for i = 1, all_tiles_count do
		if tile_map[iindex(i, "water_height")] < level_water_shallow_min and (tile_map[iindex(i, "water_height")] >= level_water_ford_min or tile_steepness(i) < level_steepness_mountains_min) then
			local type, value = get_forest_type(i)
			table.insert(candidates,{value,i,type})
			tile_map[iindex(i, "forest_type")] = type
		end
    end
    table.sort(candidates,function(a, b) return a[1] > b[1] end)
	forest_terrain_goal = math.min(forest_terrain_goal, #candidates)
    for iter = 1, forest_terrain_goal do
		place_forest(candidates[iter][2],candidates[iter][3],iter/forest_terrain_goal)
    end
end
reef_total_count = 0
local function assign_standard_terrain(i)

    local tags = itile_tags(i)
    local moisture = tile_map[iindex(i, "soil_moisture")]
    local water_height = tile_map[iindex(i, "water_height")]
    local steepness = tile_steepness(i)
    local temp = tile_map[iindex(i, "temperature")]
    local height = tile_map[iindex(i, "height")]

    if tile_map[iindex(i, "is_beach")] == 1 then
        tile_map[iindex(i, "terrain")] = "Ds" --Beach Sands
    elseif water_height >= level_water_ford_min then
        if water_height >= level_water_deep_min then
            if temp > deep_water_freeze_point then
                if water_type == "grey" then
                    tile_map[iindex(i, "terrain")] = "Wog" --Gray Deep Water
                elseif water_type == "blue" then
                    tile_map[iindex(i, "terrain")] = "Wo" --Medium deep water
                elseif water_type == "turquoise" then
                    tile_map[iindex(i, "terrain")] = "Wot" --Tropical deep water
                end
            else
                tile_map[iindex(i, "terrain")] = "Ai" --Ice
            end
        elseif water_height >= level_water_shallow_min then
            if temp > shallow_water_freeze_point then
                if tile_map[iindex(i, "steepness")] >= level_steepness_reef_min and water_height < level_water_reef_max and math.random() < reef_placement_chance then
                    -- YES, keep the steepness here, it's different than the steepness variables - i know, it's confusing, but it solves a issue
					if water_type=="grey" then
                        tile_map[iindex(i, "terrain")] = "Wwrg" --Gray Coastal Reef
                    elseif water_type=="blue" then
                        tile_map[iindex(i, "terrain")] = "Wwr" --Medium Coastal Reef
                    elseif water_type=="turquoise" then
                        tile_map[iindex(i, "terrain")] = "Wwrt" --Tropical Coastal Reef
                    end
					std_print("REEF  "..tile_map[iindex(i, "steepness")])
					reef_total_count = reef_total_count + 1
					x,y = index_to_coords(i)
					TEST2[#TEST2 + 1] = {x,y}

                else
                    if water_type=="grey" then
                        tile_map[iindex(i, "terrain")] = "Wwg" --Gray shallow water
                    elseif water_type=="blue" then
                        tile_map[iindex(i, "terrain")] = "Ww" --Medium shallow water
                    elseif water_type=="turquoise" then
                        tile_map[iindex(i, "terrain")] = "Wwt" --Tropical shallow water
                    end
                end
            else
                tile_map[iindex(i, "terrain")] = "Ai" --Ice
            end
        else
            if temp>ford_freeze_point then
                tile_map[iindex(i, "terrain")] = "Wwf" --Ford
            else
                --MERGE seasheels
                tile_map[iindex(i, "terrain")] = "Ai" --Ice
            end
        end
    elseif steepness >= level_steepness_hills_min then
        if steepness >= level_steepness_impassable_mountains_min  then
            if math.random()>0.5 then
                tile_map[iindex(i, "overlay")] = "Xm" --Impassable mountains
            end
            if desert_mountains_chosen then
                tile_map[iindex(i, "terrain")] = "Mdd" --Desert mountain
            else
                if temp<freeze_point then
                    tile_map[iindex(i, "terrain")] = "Ms" --Snowy mountain
                elseif moisture < level_moisture_semi_dry_grass_max then
                    tile_map[iindex(i, "terrain")] = "Md" --Dry mountain
                else
                    tile_map[iindex(i, "terrain")] = "Mm" --Regular mountain
                end
            end
        elseif steepness >= level_steepness_mountains_min then
            if desert_mountains_chosen then
                tile_map[iindex(i, "terrain")] = "Mdd" --Desert mountain
            else
                if temp<freeze_point then
                    tile_map[iindex(i, "terrain")] = "Ms" --Snowy mountain
                elseif moisture < level_moisture_semi_dry_grass_max then
                    tile_map[iindex(i, "terrain")] = "Md" --Dry mountain
                else
                    tile_map[iindex(i, "terrain")] = "Mm" --Regular mountain
                end
            end
        else
            if temp<freeze_point then
                tile_map[iindex(i, "terrain")] = "Ha" --Snowy hills
            elseif moisture < level_moisture_semi_dry_grass_max then
                if moisture < level_moisture_desert_max then
                    tile_map[iindex(i, "terrain")] = "Hd" --Dunes
                else
                    tile_map[iindex(i, "terrain")] = "Hhd" --Dry hills
                end
            else
                tile_map[iindex(i, "terrain")] = "Hh" --Regular hills
            end
        end
    elseif water_height >= level_water_regular_dirt_min then
        if temp>freeze_point then
			if water_height >= level_water_mud_min then
				if height>(level_sea_surface+swamp_sea_height_dif) then --TODO, while this makes a bit of sence, I would like to make (randomly placed, or by a more complex algorthm (taking into account where swamps do occur)) areas around the sea where swamp could spawn
					if water_height >= level_water_reed_min then
						tile_map[iindex(i, "terrain")] = "Ss" --Reeds
					else
						tile_map[iindex(i, "terrain")] = "Sm" --Mud
					end
				else
					tile_map[iindex(i, "terrain")] = "Wwf" --Ford instead of reed close to sea
				end
			elseif water_height >= level_water_dark_dirt_min then
				tile_map[iindex(i, "terrain")] = "Rb" --Dark dirt
			else
				tile_map[iindex(i, "terrain")] = "Re" --Regular dirt
			end
        else
            tile_map[iindex(i, "terrain")] = "Ai" --Ice if frozen
        end
    else
		if temp<freeze_point then
            tile_map[iindex(i, "terrain")] = "Aa" --Snow
        else
			if moisture < level_moisture_desert_max then
				tile_map[iindex(i, "terrain")] = "Dd" --Desert
			elseif moisture < level_moisture_dry_dirt_max  then
				tile_map[iindex(i, "terrain")] = "Rd" --Dry dirt
			elseif moisture < level_moisture_dry_grass_max then
				tile_map[iindex(i, "terrain")] = "Gd" --Dry grass
			elseif moisture < level_moisture_semi_dry_grass_max then
				if tags.forest and tile_map[iindex(i, "overlay")]~="Fp" then
					tile_map[iindex(i, "terrain")] = "Gll" --Leaf Litter
				else
					tile_map[iindex(i, "terrain")] = "Gs" --Semi-dry grass
				end
			else
				if tags.forest and tile_map[iindex(i, "overlay")]~="Fp" then
					tile_map[iindex(i, "terrain")] = "Gll" --Leaf Litter
				else
					tile_map[iindex(i, "terrain")] = "Gg" --Grass
				end
			end
		end
	end
	iupdate_tile_tags(i)
end

local function get_bottom_adjacent_hexes(i) --TODO how to convert this to indexes?
	local x = (i-1) % map_width2
	local under = i + map_width2
	if x ~= 0 and x ~= map_width + 1 and under <= all_tiles_count then
		if x % 2 == 0 then
			return {under-1,under,under+1}
		else
			return {i-1,under,i+1}
		end
	end
	return {}
end

local function get_top_adjacent_hexes(i) --TODO how to convert this to indexes?
	local x = (i-1) % map_width2
	local above = i - map_width2
	if x ~= 0 and x ~= map_width + 1 and above > 0 then
		if x % 2 == 0 then
			return {i-1,above,i+1}
		else
			return {above-1,above,above+1}
		end
	end
	return {}
end

local function get_west_triangle_hexes(i) --TODO how to convert this to indexes?
	local x = (i-1) % map_width2
	if x > 1 then
		if x % 2 == 0 then
			if i + map_width2 <= all_tiles_count then
				return {i-1,i-1+map_width2,i-2}
			end
		else
			if i - map_width2 > 0 then
				return {i-1,i-1-map_width2,i-2}
			end
		end
	end
	return {}
end

local function get_east_triangle_hexes(i) --TODO how to convert this to indexes?
	local x = (i-1) % map_width2
	if x < map_width then
		if x % 2 == 0 then
			if i + map_width2 <= all_tiles_count then
				return {i+1,i+1+map_width2,i+2}
			end
		else
			if i - map_width2 > 0 then
				return {i+1,i+1-map_width2,i+2}
			end
		end
	end
	return {}
end

local function place_volcanos()

	local volcano_chance = math.sqrt(mountain_terrain_factor * 66)/100
	local volcano_frequency = 2.5
	local volcano_amount_randomness = 1
	local volcano_grouping_factor = 5 -- from 0 up (0 means that value is * by math.random(), higher )

	if volcano_chance > math.random() then
		local candidates = {}
		local adjacent_locs = {}
		local volcanic_center = math.random(1,all_tiles_count)
		local volcano_goal = randomize_whole_number(volcano_frequency*math.sqrt(map_area_scale),volcano_amount_randomness)
		if volcano_goal > 0 then
			for i = 1, all_tiles_count do
				if tile_steepness(i) >= level_steepness_mountains_min then
					for iter,i2 in pairs(get_bottom_adjacent_hexes(i)) do
						if tile_steepness(i2) < level_steepness_mountains_min then
							break
						end
						if iter == 3 then
							table.insert(candidates,{ihex_distance(i,volcanic_center) *random_bell_curve(volcano_grouping_factor),i})
						end
					end
				end
			end
			table.sort(candidates, function(a, b) return a[1] < b[1] end)
			local c = 0
			for unused,candidate in pairs(candidates) do
				local i = candidate[2]
				if adjacent_locs[i] == nil then
					c = c + 1
					tile_map[iindex(i, "terrain")] = "Mv" --Volcano
					tile_map[iindex(i, "overlay")] = ""
					iset_tile_tag(i,"block_change",true)
					for unused2,i2 in pairs(get_bottom_adjacent_hexes(i)) do
						tile_map[iindex(i2, "terrain")] = "Md" --Dry mountains (only with these it's Volcano working (also works with Regular, but not as good as with dry ones :/ )
						tile_map[iindex(i2, "overlay")] = ""
						iset_tile_tag(i2,"block_change",true)
					end

					local all_coords = iget_ring(i,1,1)
					local x = (i-1) % map_width2
					if x > 1 then
						table.insert(all_coords, i - 2)
					end
					if x < map_width then
						table.insert(all_coords, i + 2)
					end
					for unused,i2 in pairs(all_coords) do
						adjacent_locs[i2] = true
					end
				end
				if c == volcano_goal then break end
			end
		end
	end
end

local function place_oasis(i)
	tile_map[iindex(i, "overlay")] = ""
	tile_map[iindex(i, "item")] = ""
	if tile_map[iindex(i, "temperature")] < freeze_point then
		tile_map[iindex(i, "terrain")]="Ai" --Ice
	else
		tile_map[iindex(i, "overlay")]="Do" --Oasis
	end
	for unused,i2 in ipairs(iget_ring(i,0,5)) do
		iset_tile_tag(i2,"oasis_close",true)
	end
	iupdate_tile_tags(i)
end

local function place_pond(i)
	tile_map[iindex(i, "overlay")] = ""
	tile_map[iindex(i, "item")] = ""
	if tile_map[iindex(i,"temperature")] < ford_freeze_point then
		tile_map[iindex(i, "terrain")] = "Ai" --Ice
	else
		if math.random() < 0.5 then
			tile_map[iindex(i, "terrain")] = "Wwf" --Ford
		else
			if tile_map[iindex(i,"temperature")] < -1 then --TODO add temperature tresholds for water
				tile_map[iindex(i, "terrain")] = "Wwg" --Gray shallow water
			elseif itile_tag_has_any(i,"desert") then
				tile_map[iindex(i, "terrain")] = "Wwt" --Tropical shallow water
			else
				tile_map[iindex(i, "terrain")] = "Ww" --Medium shallow water
			end
		end
	end
	iupdate_tile_tags(i)
end

local function place_bridge(i,dir,type,damaged,remove_items)-- "stone","wood","hanging","plank","cave","darkstone"
	local string
	if type == "wood" then string = "Bw"
	elseif type == "stone" then
		if tile_map[iindex(i,"temperature")] <= freeze_point then string = "Bsa"
		else string = "Bsb"
		end
	elseif type == "hanging" 	then string = "Bh"
	elseif type == "plank" 		then string = "Bp"
	elseif type == "cave" 		then string = "Bs"
	elseif type == "darkstone" 	then string = "Bcx"
	end
	dir = dir%3
	if dir == 0 then string = string .. [[|]]
	elseif dir == 1 then string = string .. [[/]]
	else string = string .. [[\]]
	end
	if type == "wood" and damaged then
		string = string .."r"
	end
	if remove_items then
		tile_map[iindex(i,"item")] = ""
	end
	tile_map[iindex(i,"overlay")] = string
	iupdate_tile_tags(i)
end

local water_lilies_blooming_percentage=0.5
if is_autumn then
	water_lilies_blooming_percentage=water_lilies_blooming_percentage/5
end

local function place_water_lilies(i)
	if math.random()<water_lilies_blooming_percentage and tile_map[iindex(i, "temperature")]>freeze_point + 3 then
		tile_map[iindex(i, "overlay")]="Ewf" --blooming(flowering) water lilies
	else
		tile_map[iindex(i, "overlay")]="Ewl" --water lilies
	end
	iupdate_tile_tags(i)
end

local function populate_overlay_map()

	do--CRATER
		local crater_disabled_chance = 0.7
		local crater_amount_randomness = 0.3
		local crater_frequency = 5
		local crater_min_distance = 2
		local crater_cluster_max_distance = 4
		local crater_cluster_chance = 0.5
		if  math.random() > crater_disabled_chance then
			local crater_goal = randomize_whole_number(crater_frequency*map_area_scale,crater_amount_randomness)
			local crater_candidates,distance_map,nearby_map = {},{},{}
			for i = 1, all_tiles_count do
				if tile_map[iindex(i, "overlay")] == "" and tile_map[iindex(i, "is_beach")]==0 and tile_map[iindex(i, "water_height")] < level_water_mud_min and tile_steepness(i) < level_steepness_hills_min then
					table.insert(crater_candidates, i)
					if tile_map[iindex(i, "soil_moisture")] < level_moisture_desert_max then --Double the chance for desert tiles
						table.insert(crater_candidates, i)
					end
				end
			end
			crater_candidates = shuffle_array(crater_candidates)


			local function place_crater(i)
				iset_tile_tag(i,"overlay",true)
				tile_map[iindex(i, "overlay")] = "Dc" --Crater
				for unused,i2 in ipairs(iget_ring(i, 0, crater_min_distance - 1)) do
					distance_map[i2] = true
				end
				for unused,i2 in ipairs(iget_ring(i, crater_min_distance, crater_cluster_max_distance)) do
					nearby_map[i2] = true
				end
			end

			local iter = 1
			local place_crater_at_random = true
			for c = 1, crater_goal do
				if place_crater_at_random or math.random() > crater_cluster_chance then
					while crater_candidates[iter] and distance_map[crater_candidates[iter]] do
						iter = iter + 1
					end
					if not crater_candidates[iter] then break end
					place_crater(crater_candidates[iter])
					iter = iter + 1
					place_crater_at_random = false
				else
					local iter2 = #crater_candidates
					while crater_candidates[iter2] and (distance_map[crater_candidates[iter2]] or not nearby_map[crater_candidates[iter2]]) do
						iter2 = iter2 - 1
					end
					if not crater_candidates[iter2] then
						c = c - 1
						place_crater_at_random = true
					else
						place_crater(crater_candidates[iter2])
						iter2 = iter2 + 1
						place_crater_at_random = false
					end
				end
				if not crater_candidates[iter] then break end
			end
		end
	end

	local candidate_list={}
	local buffer_count=0
	local unplaced_count=0
	local water_height=0
	local deepest_water_found=0
	local steepness=0
	local moisture=0
	local temp=0

	do--Water lilies
		candidate_list = {}
		local lilies_goal=0
		for i = 1, all_tiles_count do
			water_height=tile_map[iindex(i, "water_height")]
			if water_height>deepest_water_found then
				deepest_water_found=water_height
			end
			if tile_map[iindex(i, "overlay")] == "" and water_height >= level_water_ford_min and water_height < (level_water_shallow_min + level_water_deep_min) / 2 and (tile_map[iindex(i, "height")] + water_height) > (level_sea_surface+30) and tile_map[iindex(i, "temperature")]>freeze_point then
				table.insert(candidate_list, {i=i, value=tile_map[iindex(i, "water_flow")]})
			end
		end
		lilies_goal=math.floor(water_lilies_factor*#candidate_list*0.5)
		unplaced_count=lilies_goal
		buffer_count=math.floor((#candidate_list-lilies_goal)*0.6) --cuts away the 40% of worst canidates
		table.sort(candidate_list, function(a, b) return a.value < b.value end)
		for i,c in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				unplaced_count=unplaced_count-1
				place_water_lilies(c.i)
				tile_map[iindex(c.i, "item")] = "minor"
			else
				break
			end
		end
	end

	do--Kelp forest
		candidate_list = {}
		local kelp_goal = 0
		local kelp_max_depth = level_water_deep_min * 0.7 + deepest_water_found * 0.3
		local kelp_wanted_depth = (level_water_ford_min + kelp_max_depth) / 2
		for i = 1, all_tiles_count do
			water_height=tile_map[iindex(i, "water_height")]
			if tile_map[iindex(i, "overlay")] == "" and water_height >= level_water_ford_min and water_height < kelp_max_depth and tile_map[iindex(i, "temperature")]>freeze_point + 1 then
				table.insert(candidate_list, {i = i, value=water_height})
			end
		end
		kelp_goal=math.floor(swamp_terrain_factor*#candidate_list*(0.5+seawater_terrain_factor*2))
		unplaced_count=kelp_goal
		buffer_count=math.floor((#candidate_list-kelp_goal)*0.5) --cuts away the 50% of worst canidates

		--Sort by kelp_wanted_depth
		table.sort(candidate_list, function(a, b) return (kelp_wanted_depth-math.abs(a.value-kelp_wanted_depth)) > (kelp_wanted_depth-math.abs(b.value-kelp_wanted_depth)) end)

		for i,c in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				unplaced_count=unplaced_count-1
				tile_map[iindex(c.i, "overlay")]="Wkf" --Kelp Forest
				tile_map[iindex(c.i, "item")] = "minor"
				iupdate_tile_tags(c.i)
			else
				break
			end
		end
	end

	do--"Stones with Sand Drifts" and Stones
		local sanddrift_desert_percentage = 0.2
		local sanddrift_dry_dirt_percentage = 0.2 --only dry dirt next to desert can get sanddrifts
		for i = 1, all_tiles_count do
			if tile_map[iindex(i, "overlay")] == "" and tile_map[iindex(i, "soil_moisture")] < level_moisture_dry_dirt_max and tile_map[iindex(i, "temperature")]>freeze_point and tile_steepness(i) < level_steepness_mountains_min then
				if tile_map[iindex(i, "soil_moisture")] < level_moisture_desert_max and tile_map[iindex(i, "temperature")] > freeze_point then
					if math.random() < sanddrift_desert_percentage then
						if math.random()>0.95 then
							tile_map[iindex(i, "overlay")] = "Es" --Stones
						else
							tile_map[iindex(i, "overlay")] = "Esd" --Stones with Sand Drifts
						end
						tile_map[iindex(i, "item")] = "minor"
						iupdate_tile_tags(i)
					end
				elseif tile_map[iindex(i, "soil_moisture")] < level_moisture_dry_dirt_max and tile_map[iindex(i, "temperature")] > freeze_point then
					if math.random() < sanddrift_dry_dirt_percentage then
						--Add sanddrifts to adjacent desert tiles, for better transition
						local c = 0
						for unused,i2 in ipairs(iget_ring(i,1,1)) do
							if tile_map[iindex(i2, "overlay")] == "" and tile_steepness(i2) < level_steepness_mountains_min and tile_map[iindex(i2, "soil_moisture")] < level_moisture_desert_max and tile_map[iindex(i2, "temperature")] > freeze_point then
								tile_map[iindex(i2, "overlay")] = "Esd" --Stones with Sand Drifts
								tile_map[iindex(i2, "item")] = "minor"
								c = c + 1
								iupdate_tile_tags(i2)
							end
						end
						if c > 0 then
							tile_map[iindex(i, "overlay")] = "Esd" --Stones with Sand Drifts
							tile_map[iindex(i, "item")] = "minor"
							iupdate_tile_tags(i)
						end
					end
				end
			end
		end
	end

	do--Stones for none-desert
		candidate_list={}
		local stone_goal=0
		for i = 1, all_tiles_count do
			steepness = tile_steepness(i)
			water_height=tile_map[iindex(i, "water_height")]
			if tile_map[iindex(i, "overlay")] == "" and water_height < level_water_shallow_min and tile_map[iindex(i, "temperature")]>freeze_point and steepness < level_steepness_mountains_min and tile_map[iindex(i, "soil_moisture")] >= level_moisture_desert_max then
				if water_height >= level_water_ford_min or water_height < level_water_reed_min then -- avoid reed tiles
					table.insert(candidate_list, {i=i, value=steepness})
				end
			end
		end
		stone_goal=math.floor(mountain_terrain_factor*#candidate_list*0.4)
		unplaced_count=stone_goal
		buffer_count=math.floor((#candidate_list-stone_goal)*0.5) --cuts away the 50% of worst canidates
		table.sort(candidate_list, function(a, b) return a.value > b.value end)
		for unused,c in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				unplaced_count=unplaced_count-1
				tile_map[iindex(c.i, "overlay")]="Es" --Stones
				tile_map[iindex(c.i, "item")] = "minor"--MERGE overwork minor system
				iupdate_tile_tags(c.i)
			else
				break
			end
		end
	end

	do--Desert Plants
		candidate_list={}
		local desert_plant_goal=0
		for i = 1, all_tiles_count do
			moisture=tile_map[iindex(i, "soil_moisture")]
			if tile_map[iindex(i, "overlay")] == "" and tile_map[iindex(i, "is_beach")] == 0 and moisture < level_moisture_dry_grass_max and tile_map[iindex(i, "temperature")]>freeze_point and tile_steepness(i) < level_steepness_hills_min and water_height < level_water_mud_min then
				table.insert(candidate_list, {i=i, value=moisture})
			end
		end
		desert_plant_goal=math.floor(desert_terrain_goal*0.2)
		unplaced_count=desert_plant_goal
		buffer_count=math.floor((#candidate_list-desert_plant_goal)*0.5) --cuts away the 50% of worst canidates
		table.sort(candidate_list, function(a, b) return a.value > b.value end)
		for unused,c in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				unplaced_count=unplaced_count-1
				if math.random()>0.7 then
					tile_map[iindex(c.i, "overlay")]="Edp" --Desert Plants
				else
					tile_map[iindex(c.i, "overlay")]="Edpp" --Desert Plants without Bones
				end
				tile_map[iindex(c.i, "item")] = "minor"
				iupdate_tile_tags(c.i)
			else
				break
			end
		end
	end

	do--Oasis
		local oasis_amount_randomness = 0.5
		local oasis_map = {}
		local oasis_goal = 0
		local moisture = 0

		--fill oasis_map with good desert tiles
		for i = 1, all_tiles_count do
			moisture = tile_map[iindex(i, "soil_moisture")]
			if moisture < level_moisture_dry_dirt_max then
				oasis_map[i] = moisture
			else
				oasis_map[i] = -100 -- stay away!
			end
		end
		ismooth_map(oasis_map,3,1) --Will stay 3 tiles inside a desert with this


		local candidate_v = {}
		local candidate_i = {}
		local candidate_count = 0
		for i = 1, all_tiles_count do
			moisture = oasis_map[i]
			if tile_map[iindex(i, "overlay")] == "" and moisture > 0 and tile_steepness(i) < level_steepness_mountains_min then --really doesn't look good on mountains
				candidate_count = candidate_count + 1
				candidate_i[candidate_count] = i
				candidate_v[i] = moisture
			end
		end

		oasis_goal = randomize_whole_number((desert_terrain_goal + 100) * 0.005, oasis_amount_randomness) --desert_terrain_goal+100 is to compensate for smaller deserts getting too few oasis
		oasis_goal = math.min(oasis_goal, candidate_count)
		std_print("OASIS GOAL "..oasis_goal)
		unplaced_count = oasis_goal
		buffer_count = math.floor((candidate_count - oasis_goal) * 0.5) --cuts away the 50% of worst canidates
		table.sort(candidate_i, function(a, b) return candidate_v[a] > candidate_v[b] end)
		for _,i in ipairs(candidate_i) do
			if buffer_count > 0 and math.random() < buffer_count / (buffer_count + unplaced_count) then
				buffer_count = buffer_count - 1 --leave tile empty
			elseif unplaced_count > 0 then
				--check if adjacant Oasis
				if not itile_tag_has_any(i, "oasis_close") then
					unplaced_count = unplaced_count-1
					place_oasis(i) --TODO add freeze to the oasis tiles
				else
					buffer_count = buffer_count - 1 --leave tile empty
				end
			else
				break
			end
		end
	end

	do--Mixed Flowers
		candidate_list = {}
		local flowers_goal = 0
		local flowers_wanted_moisture = 1 - (1 - level_moisture_semi_dry_grass_max) / 2
		for i = 1, all_tiles_count do
			moisture=tile_map[iindex(i, "soil_moisture")]
			water_height=tile_map[iindex(i, "water_height")]
			if tile_map[iindex(i, "overlay")] == "" and tile_map[iindex(i, "is_beach")] == 0 and moisture >= level_moisture_dry_grass_max and tile_steepness(i) < level_steepness_mountains_min and tile_map[iindex(i, "temperature")]>freeze_point+1 then
				if (water_height < level_water_regular_dirt_min) or (water_height < level_water_ford_min and water_height >= level_water_reed_min and tile_map[iindex(i, "height")]>(level_sea_surface + swamp_sea_height_dif)) then --Skip most water with exception for reed
					table.insert(candidate_list, { i=i, value=moisture})
				end
			end
		end
		flowers_goal=math.floor(flowers_factor*#candidate_list*0.5)
		if is_autumn then
			flowers_goal=math.floor(flowers_goal/5)
		end
		unplaced_count=flowers_goal
		buffer_count=math.floor((#candidate_list-flowers_goal)*0.8) --cuts away the 20% of worst canidates

		--sort by flowers_wanted_moisture
		table.sort(candidate_list, function(a, b) return (flowers_wanted_moisture-math.abs(a.value-flowers_wanted_moisture)) > (flowers_wanted_moisture-math.abs(b.value-flowers_wanted_moisture)) end)

		for i,c in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				unplaced_count=unplaced_count-1
				tile_map[iindex(c.i, "overlay")]="Efm" --Mixed Flowers
				tile_map[iindex(c.i, "item")] = "minor"
				iupdate_tile_tags(c.i)
			else
				break
			end
		end
	end

	do--Snowbits at the edge of snow biome
		candidate_list = {}
		local snowbits_goal = 0
		for i = 1, all_tiles_count do
			temp = tile_map[iindex(i, "temperature")]
			water_height = tile_map[iindex(i, "water_height")]
			if water_height >= level_water_ford_min then
				if water_height >= level_water_deep_min then
					temp = temp - deep_water_freeze_point
				elseif water_height >= level_water_shallow_min then
					temp = temp - shallow_water_freeze_point
				else
					temp = temp - ford_freeze_point
				end
			end
			if tile_map[iindex(i, "overlay")] == "" and tile_steepness(i) < level_steepness_mountains_min and temp>freeze_point and temp<freeze_point + 0.5 then
				table.insert(candidate_list, { i = i, value=temp})
			end
		end
		snowbits_goal=math.floor(math.min(0.5,snow_terrain_factor*2)*#candidate_list)
		unplaced_count=snowbits_goal
		buffer_count=math.floor((#candidate_list-snowbits_goal)*0.6) --cuts away the 40% of worst canidates
		table.sort(candidate_list, function(a, b) return a.value < b.value end)
		for i,c in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				unplaced_count=unplaced_count-1
				tile_map[iindex(c.i, "overlay")]="Esa" --Snowbits
				tile_map[iindex(c.i, "item")] = "minor"
				iupdate_tile_tags(c.i)
			else
				break
			end
		end
	end

	do--Snowbits inside of snow biome
		candidate_list = {}
		local snowbits_goal=0
		for i = 1, all_tiles_count do
			local tags = itile_tags(i)
			temp = tile_map[iindex(i, "temperature")]
			steepness = tile_steepness(i)
			if tile_map[iindex(i, "overlay")]=="" and tile_map[iindex(i, "water_height")] < level_water_reed_min and steepness < level_steepness_mountains_min and temp<freeze_point then
				table.insert(candidate_list, { i=i, value=steepness})
			end
		end
		snowbits_goal=math.floor(#candidate_list*0.1)
		unplaced_count=snowbits_goal
		buffer_count=math.floor((#candidate_list-snowbits_goal)*0.6) --cuts away the 40% of worst canidates
		table.sort(candidate_list, function(a, b) return a.value > b.value end)
		for i,c in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				unplaced_count=unplaced_count-1
				tile_map[iindex(c.i, "overlay")]="Esa" --Snowbits
				tile_map[iindex(c.i, "item")] = "minor"
				iupdate_tile_tags(c.i)
			else
				break
			end
		end
	end

	do--Small Mushrooms, Mushroom Farm and Mushroom Grove
		candidate_list = {}
		local mushroom_goal = 0
		local mushroom_wanted_moisture = 1 - (1 - level_moisture_semi_dry_grass_max) / 2
		for i = 1, all_tiles_count do
			local tags = itile_tags(i)
			moisture=tile_map[iindex(i, "soil_moisture")]
			water_height=tile_map[iindex(i, "water_height")]
			if tile_map[iindex(i, "overlay")] == "" and tile_map[iindex(i, "is_beach")] == 0 and moisture >= level_moisture_dry_dirt_max and tile_steepness(i) < level_steepness_mountains_min and tile_map[iindex(i, "temperature")]>freeze_point then
				if water_height < level_water_regular_dirt_min or (water_height < level_water_reed_min and tile_map[iindex(i, "height")]>(level_sea_surface+swamp_sea_height_dif)) then
					table.insert(candidate_list, { i=i, value=moisture})
				end
			end
		end
		mushroom_goal=math.floor((mushroom_factor+forest_terrain_factor*mushroom_factor)*#candidate_list*0.05)
		if is_autumn then
			mushroom_goal=mushroom_goal*8
		end
		unplaced_count=mushroom_goal
		buffer_count=math.floor((#candidate_list-mushroom_goal)*0.6) --cuts away the 40% of worst canidates

		--sort by mushroom_wanted_moisture
		table.sort(candidate_list, function(a, b) return (mushroom_wanted_moisture-math.abs(a.value-mushroom_wanted_moisture)) > (mushroom_wanted_moisture-math.abs(b.value-mushroom_wanted_moisture)) end)

		for i,c in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				unplaced_count=unplaced_count-1
				if math.random() < 0.07 then
					if math.random()<0.9 then
						tile_map[iindex(c.i, "overlay")]="Tf" --Mushroom Grove
					else
						tile_map[iindex(c.i, "overlay")]="Emf" --Mushroom Farm
					end
					iupdate_tile_tags(c.i)
				else
					tile_map[iindex(c.i, "overlay")]="Em" --Small Mushrooms
					tile_map[iindex(c.i, "item")] = "minor"
				end
			else
				break
			end
		end
	end

	do--Seashells --MERGE seashells
		candidate_list = {}
		local seashells_goal=0
		local image_string_base="terrain/embellishments/seashells"
		for i = 1, all_tiles_count do
			if not itile_tag_has_any(i, "overlay","block_change") then
				local value=0
				water_height=tile_map[iindex(i, "water_height")]
				if itile_tag_has_any(i, "water") then
					if water_height >= level_water_deep_min then
					elseif water_height >= level_water_shallow_min then
						value=0.1
					elseif water_height >= level_water_ford_min then
						value=2
					end
				elseif itile_tag_has_any(i, "beach") then
					value=5
				end
				if value~=0 then
					if (tile_map[iindex(i, "height")]+water_height)<(level_sea_surface+50) then
						value=value+2
					end
					table.insert(candidate_list, { i = i , value=value})
				end
			end
		end
		seashells_goal=math.floor(#candidate_list*0.04)
		unplaced_count=seashells_goal
		buffer_count=math.floor((#candidate_list-seashells_goal)*0.3) --cuts away the 70% of worst canidates

		--sort by value
		table.sort(candidate_list, function(a, b) return a.value > b.value end)

		for i,c in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				unplaced_count=unplaced_count-1
				if itile_tag_has_any(c.i, "beach") then
					tile_map[iindex(c.i, "overlay")]="Ewsh" --Seashells
					tile_map[iindex(c.i, "item")] = "minor"
				else --underwater, we now place seashell images and "submerge" them
					local nr_string=math.random(1,5)
					if nr_string==1 then
						nr_string=""
					else
						nr_string=tostring(nr_string)
					end
					local image_string=image_string_base..nr_string..".png"
					image_string=image_string..isubmerge_tile_string(c.i)
					if math.random()>0.5 then
						image_string=image_string.."~FL(vert)"
					end
					tile_map[iindex(c.i, "item")]=image_string
					iupdate_tile_tags(c.i)
				end
				iupdate_tile_tags(c.i)
			else
				break
			end
		end
	end

	do
		local c = randomize_whole_number(seawater_terrain_goal/20000,1)
		if c ~= 0 then
			for unused, i in ipairs(shuffle_array(all_tiles)) do
				if itile_tag_has_all(i,"deep_water","sea") and not itile_tag_has_any(i,"manmade","block_change","item","overlay") then
					local image_string = "scenery/whirlpool.png"
					if math.random() < 0.5 then
						image_string=image_string.."~FL(vert)"
					end
					tile_map[iindex(i, "item")] = image_string
					iupdate_tile_tags(i)
					c = c - 1
					if c == 0 then
						break
					end
				end
			end
		end
	end
end

local side_1_tiles = {}
local side_1_tiles_index = 1
local side_2_tiles = {}
local side_2_tiles_index = 1

local function split_map_in_two_teams()
	--Will iterate by spliting the map in 2 via painting new lines across it.
	--then compare the sum of good base locations for each side and pick the most even split.

	local side_1_value_sum,side_2_value_sum=0,0
	local highest_lowsum_found_sum=-math.huge
	local highest_lowsum_found_loc={}
	local value_map={}
	local old_line={}
	local new_line={}
	local start_loc={}
	local end_loc={}
	local old_tiles_removed={}
	local newly_tiles_added={}

	--populate value_map, the value is how good the terrain is for base building
	for i = 1, all_tiles_count do
		local tags=itile_tags(i)
		local value=0
		if tags.grass_dirt then
			value=9
			if tags.forest then
				value=5
			end
		end
		if tags.hill or tags.desert or tags.swamp or tags.snow then
			value=4
			if tags.forest then
				value=2
			end
		end
		value_map[i]=value
	end

	--Get start loc in middle of Map
	start_loc= 1 + ((map_height2)>>1) * map_width2 -- + 1 so it's exacly one half
	end_loc = (((map_height + 1)>>1) + 1) * map_width2

	for i = 1, (all_tiles_count-map_width2) >> 1 do
		side_1_value_sum=side_1_value_sum+value_map[i]
	end

	--the in-between is rest of tiles on map, may be useful for checksum
	--debug
	local middle_tiles_value_sum = 0
	for i = ((all_tiles_count-map_width2) >> 1) + 1, (all_tiles_count+map_width2 - 1) >> 1 do
		middle_tiles_value_sum=middle_tiles_value_sum+value_map[i]
	end

	for i = ((all_tiles_count+map_width2 - 1) >> 1) + 1, all_tiles_count do
		side_2_value_sum=side_2_value_sum+value_map[i]
	end

	--Iterate over map by drawing lines and comparing
	new_line=ihex_line(start_loc,end_loc)
	old_line=new_line
	for i=1,map_height + map_width2 do


		--set next line start/end
		if i < (map_height2) // 2 + 1 then
			start_loc = start_loc - map_width2
			end_loc   = end_loc + map_width2
		elseif i < (map_height2) // 2 + map_width2 then
			start_loc= start_loc + 1
			end_loc=   end_loc - 1
		else
			start_loc = start_loc + map_width2
			end_loc   = end_loc - map_width2
		end

		new_line=ihex_line(start_loc,end_loc)
		-- debug
		--do
		-- 	wesnoth.map.add_label({x=(start_loc-1)%map_width2, y =math.floor((start_loc-1)/map_width2),text = i,color = "230,12,80"})
		-- 	wesnoth.map.add_label({x=(end_loc-1)%map_width2, y =math.floor((end_loc-1)/map_width2),text = i,color = "23,45,250"})
		-- 	std_print("line  ",start_loc,end_loc)
		--end
		do --Add/remove values from side_1_value_sum/side_2_value_sum --TODO this part under could be reworked (takej majority of this function time) but not too big delay in overall code, takes about 0.005 seconds
			local found=false

			--debug
			-- std_print(i,start_loc,end_loc)
			-- if i == 7 then
			-- 	for j,tile_1 in ipairs(new_line) do
			-- 		local x,y = index_to_coords(tile_1)
			-- 		wesnoth.map.add_label({x=x,y=y,text="LINE"})
			-- 		std_print("LINE",x,y,i)
			-- 	end
			-- end

			--new tiles on line and values to remove from value_sum
			for j,tile_1 in ipairs(new_line) do
				found=false
				for k,tile_2 in ipairs(old_line) do
					if tile_1==tile_2 then
						found=true
						break
					end
				end
				if not found then
					if j<=#new_line/2 then --Half way point should coninside with centre of map
						side_1_value_sum=side_1_value_sum-value_map[tile_1]
					else
						side_2_value_sum=side_2_value_sum-value_map[tile_1]
					end
				end
			end

			--tiles leaving line and values to re-add to value_sum
			for j,tile_1 in ipairs(old_line) do
				found=false
				for k,tile_2 in ipairs(new_line) do
					if tile_1==tile_2 then
						found=true
						break
					end
				end
				if not found then
					if j>#old_line/2 then --Half way point should coninside with center of map
						side_1_value_sum=side_1_value_sum+value_map[tile_1]
					else
						side_2_value_sum=side_2_value_sum+value_map[tile_1]
					end
				end
			end
		end

		--compare values, pick the one with the highest low sum (the most even one)
		local val = math.min(side_1_value_sum, side_2_value_sum)
		if val > highest_lowsum_found_sum then
			highest_lowsum_found_sum = val

			highest_lowsum_found_loc = {start_loc, end_loc}
		end

		--Update values for next round
		old_line = new_line
	end

	map_split_data = highest_lowsum_found_loc
end

local function place_windmill(i,damaged)
	if damaged then
		local submerge = isubmerge_tile_string(i,true, -3, 15)
		local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
		tile_map[iindex(i,"overlay")] = ""
		tile_map[iindex(i,"item")] = "scenery/windmill-derelict.png" .. submerge .. flip
	else
		tile_map[iindex(i,"overlay")] = "Wm" --Windmill
		tile_map[iindex(i,"item")] = ""
	end
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
end
local function place_lighthouse(i,remove_overlay)
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	local submerge = isubmerge_tile_string(i,true, 0, 15)
	tile_map[iindex(i, "item")] = "scenery/lighthouse.png" .. submerge .. flip -- TODO don't overwrite
	if remove_overlay then
		tile_map[iindex(i, "overlay")] = ""
	end
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
	for unused,i2 in ipairs(iget_ring(i,0,5)) do
		iset_tile_tag(i2,"lighthouse_close",true)
	end
end
local function place_shipwreck(i,tileset)
	local chest,skeleton = true, true
	if not itile_tag_has_any(i, "overlay") and math.random() < 0.3 and tile_map[iindex(i, "water_height")] < level_water_shallow_min then
		tile_map[iindex(i, "overlay")] = "Edt" --Trash
	end
	local image = ""
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	local submerge = isubmerge_tile_string(i,true,0,15)
	if math.random() < 0.9 and tile_map[iindex(i, "water_height")] >= level_water_deep_min then
		image = "scenery/shipwreck-1.png"	--best looking in deep water
	elseif math.random() < 0.4 and tile_map[iindex(i, "water_height")] < level_water_deep_min and tile_map[iindex(i, "water_height")] >= level_water_mud_min then
		image = "scenery/wreck-2.png"	--this looks good, but not on land and not in deep water
	elseif math.random() < 0.5 then
		image = "scenery/wreck.png"
	else
		image = "scenery/wreck-3.png"
	end
	--TODO submerge
	tile_map[iindex(i, "item")] = image .. submerge .. flip
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
	if tileset then
		tileset:remove(i)
	end
	for unused,i2 in pairs(shuffle_array(adjacent_locations[i])) do
		if not itile_tag_has_any(i2, "item","overlay","manmade","mountain") and tile_map[iindex(i2, "water_height")] < level_water_shallow_min then
			--TODO or just stones/kelp/lilies... on the tile
			if skeleton and math.random()<0.1 then
				skeleton = false
				local submerge = isubmerge_tile_string(i2,true) --TODO false maybe, but not working so ig
				local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
				tile_map[iindex(i2, "item")] = "items/bones.png" .. submerge .. flip
				if tileset then
					tileset:remove(i)
				end
				iupdate_tile_tags(i2)
			elseif chest and math.random()<0.1 and tile_map[iindex(i2, "water_height")] < level_water_mud_min then
				chest = false
				local submerge = isubmerge_tile_string(i2,true)
				local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
				tile_map[iindex(i2, "item")] = "items/chest-plain-open.png"..submerge..flip
				if tileset then
					tileset:remove(i)
				end
				iupdate_tile_tags(i2)
			elseif not itile_tag_has_any(i2, "overlay") and math.random() < 0.15 then
				tile_map[iindex(i2, "overlay")] = "Edt" --Trash
				iupdate_tile_tags(i2)
			end
		end
	end
end
local function place_brazier(i,burning)
	if burning then
		tile_map[iindex(i, "overlay")] = "Ebn"
	else
		tile_map[iindex(i, "overlay")] = "Eb"
	end
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
end
local function place_campfire(i,burning)
	if burning then
		tile_map[iindex(i, "overlay")] = "Ecf"
	else
		local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
		local submerge = isubmerge_tile_string(i,true)-- may be false , but idk
		tile_map[iindex(i, "item")] = "scenery/campfire_remains.png"..flip
	end
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
end
local function place_blacksmith_gear(i,big)
	local image = big and "scenery/blacksmith_gear.png" or "items/anvil.png"
	local submerge = isubmerge_tile_string(i,true)
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	tile_map[iindex(i, "item")] = image..submerge..flip
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
end
local function place_armor(i,golden)
	local image = golden and "items/armor-golden.png" or "items/armor.png"
	local submerge = isubmerge_tile_string(i,true)
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	tile_map[iindex(i, "item")] = image..submerge..flip
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
end
local function place_barrel(i,stack)
	local image = stack and "scenery/barrel_stack.png" or "items/barrel.png"
	local submerge = isubmerge_tile_string(i,true)
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	tile_map[iindex(i, "item")] = image..submerge..flip
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
end
local function place_box(i,stack)
	local image = stack and "items/box.png" or "items/box.png"--TODO add "scenery/box_stack.png" on first place, once art is created
	local submerge = isubmerge_tile_string(i,true)
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	tile_map[iindex(i, "item")] = image..submerge..flip
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
end
local function place_fishing_gear(i)
	local image = itile_tag_has_any(i,"water","swamp","ice") and "scenery/fishing_platform.png" or "scenery/fishing_gear.png"
	local submerge = isubmerge_tile_string(i,true,0,15)
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	tile_map[iindex(i, "item")] = image..submerge..flip
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
end
local function place_hunting_gear(i)
	local submerge = isubmerge_tile_string(i,true)
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	tile_map[iindex(i, "item")] = "scenery/hunting_gear.png"..submerge..flip
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
end
local function place_skulls(i)
	local submerge = isubmerge_tile_string(i,true)
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	if math.random() < 0.12 then
		tile_map[iindex(i, "item")] = "items/bonestack.png"..submerge..flip
	else
		tile_map[iindex(i, "item")] = "items/burial.png"..submerge..flip
	end
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
end
local function place_orcish_flag(i)
	local submerge = isubmerge_tile_string(i,true)
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	tile_map[iindex(i, "item")] = "items/orcish-flag.png"..submerge..flip
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
end
local function place_altar(i,dark)
	local image = dark and "items/altar-evil.png" or "items/altar.png"
	local submerge = isubmerge_tile_string(i,true)
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	tile_map[iindex(i, "item")] = image..submerge..flip
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
end
local function pave_tile(i,type,damaged,clean)--dirt, stone, cave(dwarven village)
	if tile_map[iindex(i,"soil_moisture")] < level_moisture_desert_max then
		tile_map[iindex(i,"terrain")] = "Rrd" -- Rocky sands
	else
		if type == "dirt" then
			if tile_map[iindex(i, "soil_moisture")] < level_moisture_dry_dirt_max then
				tile_map[iindex(i,"terrain")] = "Rd" --Dry Dirt
			else
				tile_map[iindex(i,"terrain")] = "Re" --Regular Dirt
			end
		elseif type == "stone" then
			if tile_map[iindex(i,"temperature")] < freeze_point then
				tile_map[iindex(i,"terrain")] = "Rra" --Icy Cobbles
			else
				if damaged then
					if math.random() < 0.6 then
						tile_map[iindex(i,"terrain")] = "Rp" --Overgrown Cobbles
					else
						tile_map[iindex(i,"terrain")] = "Rr" --Regular Cobbles
					end
				else
					if clean then --clean takes effect only if undamaged, looks bad when combine clean and regular on one place :/
						tile_map[iindex(i,"terrain")] =	"Rrc" --Clean Gray Cobbles
					else
						tile_map[iindex(i,"terrain")] = "Rr" --Regular Cobbles
					end
				end
			end
		elseif type == "cave" then
			tile_map[iindex(i,"terrain")] = "Ur"--Cave Path
		end
	end
	if tile_map[iindex(i, "overlay")] == "" and tile_map[iindex(i,"temperature")] < freeze_point and math.random() < 0.7 then
		tile_map[iindex(i, "overlay")]="Esa" --Snowbits
	end
	iupdate_tile_tags(i)
	iset_tile_tag(i,"paving",true)
	iset_tile_tag(i,"manmade",true)
end
local function dry_tile(i,f)
	local m = tile_map[iindex(i,"soil_moisture")] - f
	tile_map[iindex(i,"soil_moisture")] = m
	assign_standard_terrain(i)
	if itile_tag_has_any(i,"forest") then
		place_forest(i)
	end
end

local villages_castle_type = { --"Orcish","Human","Sunken_Human","Elven","Dwarven","Dwarven_Underground","Encampment","Aquatic_Encampment","Aquatic_Castle","Desert","Troll"
	adobe = 	{"Desert"},
	tent = 		{"Encampment"},
	orcish = 	{"Orcish"},
	elven = 	{"Elven"},
	cottage = 	{"Human","Encampment"},
	human = 	{"Human"},
	windmill = 	{"Human","Encampment"},
	stone = 	{"Human","Encampment"},
	tropical = 	{"Encampment"},
	drake = 	{"Troll"},
	cave = 		{"Troll"},
	dwarven = 	{"Dwarven"},
	hut = 		{"Encampment"},
	cabin = 	{"Encampment"},
	igloo = 	{"Encampment"},
	swamp = 	{"Sunken_Human","Encampment"},
	merfolk = 	{"Aquatic_Encampment"}
}
local villages_bridge_type = { -- "stone","wood","hanging","plank","cave","darkstone"
	--Hanging one is hard to assign
	adobe = 	{"stone","wood","plank"},
	tent = 		{"hanging","wood","plank"},
	orcish = 	{"wood","plank"},
	elven = 	{"stone","hanging","wood","plank"},
	cottage = 	{"wood","plank"},
	human = 	{"stone"},
	windmill = 	{"stone","wood","plank"},
	stone = 	{"stone","wood","plank"},
	tropical = 	{"hanging","wood","plank"},
	drake = 	{"stone","cave"},
	cave = 		{"cave"},
	dwarven = 	{"stone","cave","darkstone"},
	hut = 		{"hanging","wood","plank"},
	cabin = 	{"wood","plank"},
	igloo = 	{"hanging","wood","plank"},
	swamp = 	{"hanging","wood","plank"},
	merfolk = 	{"stone","hanging","wood","plank"}
}
local village_ruin_type = {
	adobe = 	{"stone"},
	tent = 		{"wood"},
	orcish = 	{"stone"},
	elven = 	{"stone"},
	cottage = 	{"wood"},
	human = 	{"stone"},
	windmill = 	{"wood"},
	stone = 	{"stone"},
	tropical = 	{"wood"},
	drake = 	{"stone"},
	cave = 		{"stone"},
	dwarven = 	{"stone"},
	hut = 		{"wood"},
	cabin = 	{"wood"},
	igloo = 	{"wood"},
	swamp = 	{"wood"},
	merfolk = 	{"stone"}
}
local function item_castle_ruins()
	local r = math.random()
	if r < 0.33 then
		return "scenery/castle-ruins.png"
	elseif r < 0.66 then
		return "scenery/castle-ruins2.png"
	else
		return "scenery/castle-ruins3.png"
	end
end
local function rubble_tile(i,f,t)
	local wooden = false
	if t == "wood" then
		wooden = true
	end
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	local submerge = isubmerge_tile_string(i,true,0,0)
	if tile_map[iindex(i, "rubble")] > 0.6 * f then
		tile_map[iindex(i, "overlay")] = "Dr" -- Rubble
		if tile_map[iindex(i, "rubble")] > 0.7 * f then
			if wooden then
				tile_map[iindex(i, "item")] = "scenery/trash.png"..submerge..flip
			else
				if math.random() < 0.7 then
					tile_map[iindex(i, "item")] = "scenery/rubble.png"..submerge..flip
				else
					tile_map[iindex(i, "item")] = item_castle_ruins()..submerge..flip
				end
			end
		end
	elseif tile_map[iindex(i, "rubble")] > 0.55 * f then
		if wooden then
			tile_map[iindex(i, "item")] = "scenery/trash.png"..submerge..flip
		else
			if math.random() < 0.7 then
				tile_map[iindex(i, "item")] = "scenery/rubble.png"..submerge..flip
			else
				tile_map[iindex(i, "item")] = item_castle_ruins()..submerge..flip
			end
		end
		if tile_map[iindex(i, "rubble")] > 0.525 * f then
			tile_map[iindex(i, "overlay")] = "Edt" -- Trash
		end
	elseif tile_map[iindex(i, "rubble")] > 0.5 * f then
		tile_map[iindex(i, "overlay")] = "Edt" -- Trash
		if tile_map[iindex(i, "rubble")] > 0.475 * f then
			if wooden then
				tile_map[iindex(i, "item")] = "scenery/trash.png"..submerge..flip
			else
				tile_map[iindex(i, "item")] = item_castle_ruins()..submerge..flip
			end
		end
	elseif tile_map[iindex(i, "rubble")] > 0.55 * f then
		if wooden then
			tile_map[iindex(i, "item")] = "scenery/trash.png"..submerge..flip
		else
			tile_map[iindex(i, "item")] = item_castle_ruins()..submerge..flip
		end
	end
	iupdate_tile_tags(i)
end
local function place_tree_stumps(i)
	local snow = tile_map[iindex(i, "temperature")] <= freeze_point and "_snow" or ""
	local submerge = isubmerge_tile_string(i,false)
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	tile_map[iindex(i, "item")] = "scenery/tree_stumps_"..math.random(1,3)..snow..".png"..submerge..flip --TODO don't ovewrite, under but place on top!
	iupdate_tile_tags(i)
	--TODO tree stumps are small item
end
local function place_grain_farm(i) --add option for ruined village :D
	tile_map[iindex(i, "overlay")] = "Gvs"	--Farmland
	if tile_map[iindex(i, "temperature")] < freeze_point then
		tile_map[iindex(i, "terrain")] = "Aa"	--Snow
	else
		if not ((tile_map[iindex(i, "terrain")] == "Gg" or tile_map[iindex(i, "terrain")] == "Gs" or tile_map[iindex(i, "terrain")] == "Gd") and 0.3 > math.random()) then
			if math.random() < 0.8 then
				tile_map[iindex(i, "terrain")] = "Gll"	--Leaf Litter
			else
				tile_map[iindex(i, "terrain")] = "Rb"	--Dark Dirt
			end
		end
	end
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	if math.random() < 0.1 then
		tile_map[iindex(i, "item")] = "items/scarecrow.png"..flip
	elseif math.random() < 0.35 and is_autumn then --TODO better season handling
		local r = math.random()
		if r < 0.3 then
			tile_map[iindex(i, "item")] = "items/straw-bale1.png"..flip
		elseif r < 0.6 then
			tile_map[iindex(i, "item")] = "items/straw-bale2.png"..flip
		else
			tile_map[iindex(i, "item")] = "items/grain-sheaf.png"..flip
		end
	else
		tile_map[iindex(i, "item")] = ""
	end
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
end
local function place_mushroom_farm(i)
	if math.random() < 0.5 then
		if math.random() < 0.2 then
			tile_map[iindex(i, "overlay")] = "Em" --Small Mushrooms
		else
			tile_map[iindex(i, "overlay")] = "Emf"	--Mushroom farm
		end
	else
		tile_map[iindex(i, "overlay")] = "Tf"	--Big Mushrooms
	end
	if tile_steepness(i) < level_steepness_hills_min and not (tile_map[iindex(i, "temperature")] < freeze_point) then
		local r = math.random()
		if r < 0.05 then
			tile_map[iindex(i, "terrain")] = "Re"	--Regular dirt
		elseif r < 0.4 then
			tile_map[iindex(i, "terrain")] = "Rb"	--Dark Dirt
		elseif r < 0.7 then
			tile_map[iindex(i, "terrain")] = "Gll"	--Leaf Litter
		elseif r < 0.95 then
			tile_map[iindex(i, "terrain")] = "Uue"	--Earthy Cave
		else
			tile_map[iindex(i, "terrain")] = "Uu"	--Cave
		end
	end
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
end
local function place_kelp_farm(i)
	tile_map[iindex(i, "overlay")] = "Wkf"	--Kelp
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
end
local function place_fence(i)
	tile_map[iindex(i, "item")] = ""
	tile_map[iindex(i, "overlay")]="Eff" --Fence
	iupdate_tile_tags(i)
	iset_tile_tag(i,"manmade",true)
end

local place_village_by_type
local function place_village(i, type, damaged, ruined, decorate, max_town_size) --types: adobe,tent,orcish,elven,cottage,human,windmill,stone,tropical,drake,cave,dwarven,hut,cabin,igloo,swamp,merfolk
	if not ruined and is_in_playable_area(i) then
		villages_count = villages_count + 1
	end
	std_print((i-1)%32,(i-1)//32,type)
	local snow = tile_map[iindex(i, "temperature")] < freeze_point
	local desert = tile_map[iindex(i, "soil_moisture")] < level_moisture_desert_max and not snow
	local ruin_type = village_ruin_type[type][math.random(1,#village_ruin_type[type])]
	if ruined then
		tile_map[iindex(i, "overlay")] = ""
		tile_map[iindex(i, "item")] = ""
		rubble_tile(i,math.random()*0.2+0.9,ruin_type)
		place_village_ruins(type,i,false)
	else
		tile_map[iindex(i, "overlay")] = village(type,snow,desert,damaged)
		tile_map[iindex(i, "item")] = ""
		iupdate_tile_tags(i)
	end
	for unused, i2 in ipairs(iget_ring(i,0,1)) do
		iset_tile_tag(i2,"village_adjacent",true)
	end
	if decorate then
		local camp_type = villages_castle_type[type][math.random(1,#villages_castle_type[type])]
		local bridge_type = villages_bridge_type[type][math.random(1,#villages_bridge_type[type])]
		local ruin_type = village_ruin_type[type][math.random(1,#village_ruin_type[type])]


		-- large structures --
		local paving = 0.1						--ON-OFF
		local paving_type = "dirt"				--STRING
		local paving_clean = 0					--ON-OFF
		local paving_tiles = math.random(3,5)	--AMOUNT

		local town = 0.02 						--ON-OFF--multiple villages close together, reinforeced with paving and castle
		local town_size = 3						--VALUE
		local town_ruined = ruined or damaged	--ON-OFF --This is not to ruin villages without the art for it ,:)
		local town_paving_bonus = 0				--VALUE
		local town_camp_bonus = 0				--VALUE
		local town_camp_keep_bonus = 0			--VALUE
		local town_camp_bonus_tiles = 0			--VALUE
		local town_cut_trees_bonus = 0			--VALUE
		local town_bridge_bonus = 0 			--VALUE
		local town_fire_bonus = 0				--VALUE
		local town_fire_bonus_campfire = 0		--VALUE

		local camp = 0 							--ON-OFF -- little castle (BALANCE THIS ONE), one or multiple outposts
		local camp_size = math.random(1,3)		--VALUE
		local camp_keep = 0.25					--ON-OFF --some camps still won't have 2+ tiles of camp adjacent generated
		local camp_paving_bonus = 0				--VALUE
		local camp_walls_bonus = 0 				--VALUE
		local camp_bridge_bonus = 0				--VALUE
		local camp_fire_bonus = 0				--VALUE
		local camp_fire_bonus_campfire = 0		--VALUE

		local walls = 0.02						--ON-OFF


		-- bridges --
		local bridge = 0 		--ON-OFF-- over river, can be stone or regular, reinforced with paving

		local wharf = 0 		--ON-OFF

		local boat = 0			--ON-OFF--TODO docking boat


		-- misc -- (due to hard placement/ working with them later on)
		local cut_trees = 0.5					--ON-OFF
		local cut_trees_min_range = 1			--VALUE
		local cut_trees_outer_ring_width = 1 	--VALUE

		local fence = 0							--ON-OFF-- pen, rangery, regular fence --TODO add rangery
		local fence_around = 0					--ON-OFF
		local fence_around_chance = 0.5 		--CHANCE reduces amount of corners, 1 all valid corners get a fence, 0 means no fence at all
		local fence_paddock_count = 1			--AMOUNT

		local rubble = 0						--ON-OFF
		local rubble_factor = math.random() * 0.4 + 0.8 --VALUE-- how much to add rubble, the frequency isn't linear, adjust carefully
		local dry_factor = math.random() * 0.8 + 1.6	--VALUE--how much to dry tiles, linear

		local remains = 0.001					--ON-OFF
		local remains_factor = math.random() * 0.4 + 0.8--VALUE


		-- landscapes --
		local big_tree = 0						--ON-OFF
		local big_tree_oak = 0					--ON-OFF
		local big_tree_dead = 0.05				--CHANCE further increased on bad terrain
		local big_tree_circle = 0				--ON-OFF

		local pond = 0 							--ON-OFF--pond or oasis
		local pond_trees = 0.5					--ON-OFF

		local grain_farm = 0					--ON-OFF
		local grain_farm_amount = 0.9			--CHANCE of otherwise fine tiles NOT being discarded
		local big_grain_farm = 0.5				--ON-OFF
		local small_grain_farm_max_tiles = 7	--AMOUNT
		local grain_windmill_bonus = 0.2

		local mushroom_farm = 0					--ON-OFF
		local big_mushroom_farm = 0.15			--ON-OFF
		local small_mushroom_farm_max_tiles = math.random(3,5)	--AMOUNT

		local kelp_farm = 0						--ON-OFF
		local big_kelp_farm = 0.2				--ON-OFF
		local small_kelp_farm_max_tiles = math.random(5,6)	--AMOUNT


		-- buildings --
		local lighthouse = 0				--ON-OFF

		local windmill = 0					--ON-OFF

		local dwarven_building = 0			--ON-OFF
		local dwarven_building_mine = 1		--ON-OFF


		-- scattered around settlement --
		local torches = 0 				--ON-OFF--TODO

		local fire = 0					--ON-OFF
		local fire_campfire = 0 		--ON-OFF 0 means allways brazier
		local fire_burning = 0			--CHANCE
		local fire_brazier_max = 1		--AMOUNT

		local orcish_flags = 0			--ON-OFF
		local orcish_flags_amount = 1.3	--AMOUNT +/- 100%

		local skulls = 0				--ON-OFF
		local skulls_amount = 1.6		--AMOUNT +/- 100%

		local shipwreck = 0				--ON-OFF


		-- gear --
		local altar = 0				--ON-OFF
		local altar_dark = 0		--CHANCE

		local blacksmith = 0		--ON-OFF
		local blacksmith_gear = 0.2	--CHANCE

		local hunting_gear = 0		--ON-OFF

		local fishing_gear = 0		--ON-OFF

		local storage = 0			--ON-OFF
		local storage_barrel = 0.5	--CHANCE
		local storage_big = 0.2		--CHANCE


		-- small plants --
		local desert_plants = 0		--ON-OFF

		local flowers = 0			--ON-OFF

		local water_lilies = 0		--ON-OFF


		-- monoliths and stones --
		local monoliths = 0				--ON-OFF
		local monoliths_damaged = 0		--CHANCE --UNUSED
		local monoliths_amount = 1.4	--AMOUNT +/- 100%

		local rocks = 0					--ON-OFF
		local rocks_amount = 1.4		--AMOUNT +/- 100%



		if type == "adobe" then


			-- large structures --
			paving = 0.3						--ON-OFF
			paving_type = "stone"				--STRING
			paving_clean = 0.05					--ON-OFF
			paving_tiles = math.random(3,5)	    --AMOUNT

			town = 0.04 						--ON-OFF--multiple villages close together, reinforeced with paving and castle
			town_size = 3						--VALUE
			town_ruined = false	    			--ON-OFF --This is not to ruin villages without the art for it ,:)
			town_paving_bonus = 2				--VALUE
			town_camp_bonus = 0.2				--VALUE
			town_camp_keep_bonus = 0.05			--VALUE
			town_camp_bonus_tiles = math.random(2,3)--VALUE
			town_cut_trees_bonus = 0.01			--VALUE
			town_bridge_bonus = 0.2 			--VALUE
			town_fire_bonus = 0.05				--VALUE
			town_fire_bonus_campfire = -0.1		--VALUE

			camp = 0.1 							--ON-OFF -- little castle (BALANCE THIS ONE), one or multiple outposts
			camp_size = math.random(1,4)		--VALUE
			camp_keep = 0.3						--ON-OFF --some camps still won't have 2+ tiles of camp adjacent generated
			camp_paving_bonus = 0.65			--VALUE
			camp_walls_bonus = 0.001 			--VALUE
			camp_bridge_bonus = 0.3				--VALUE
			camp_fire_bonus = 0.25				--VALUE
			camp_fire_bonus_campfire = -0.1		--VALUE

			walls = 0.02						--ON-OFF


			-- bridges --
			bridge = 0.2 	--ON-OFF-- over river, can be stone or regular, reinforced with paving

			wharf = 0.3 	--ON-OFF

			boat = 0		--ON-OFF--TODO docking boat


			-- misc -- (due to hard placement/ working with them later on)
			cut_trees = 0.15				--ON-OFF
			cut_trees_min_range = 1			--VALUE
			cut_trees_outer_ring_width = 1 	--VALUE

			fence = 0.3						--ON-OFF-- pen, rangery, regular fence --TODO add rangery
			fence_around = 0.3				--ON-OFF
			fence_around_chance = 0.5 		--CHANCE reduces amount of corners, 1 all valid corners get a fence, 0 means no fence at all
			fence_paddock_count = 1			--AMOUNT


			-- landscapes --
			big_tree = 0.01						--ON-OFF
			big_tree_oak = 0.99					--ON-OFF
			big_tree_dead = 0.1					--CHANCE further increased on bad terrain
			big_tree_circle = 0				    --ON-OFF

			pond = 0.2 							--ON-OFF--pond or oasis
			pond_trees = 0.6					--ON-OFF

			grain_farm = 0.02					   --ON-OFF
			grain_farm_amount = 0.7			    --CHANCE of otherwise fine tiles NOT being discarded
			big_grain_farm = 0.2				--ON-OFF
			small_grain_farm_max_tiles = 4	    --AMOUNT
			grain_windmill_bonus = 0.001


			-- buildings --
			lighthouse = 0.05				    --ON-OFF


			-- scattered around settlement --
			torches = 0 				--ON-OFF--TODO

			fire = 0.1					--ON-OFF
			fire_campfire = 0.2 	    --ON-OFF 0 means allways brazier
			fire_burning = 0.9			--CHANCE
			fire_brazier_max = 1		--AMOUNT

			skulls = 0.005			    --ON-OFF
			skulls_amount = 1.3		    --AMOUNT +/- 100%


			-- gear --
			altar = 0.001				--ON-OFF
			altar_dark = 0.5		    --CHANCE

			blacksmith = 0.1	    --ON-OFF
			blacksmith_gear = 0.15	--CHANCE

			hunting_gear = 0		--ON-OFF

			fishing_gear = 0.15		--ON-OFF

			storage = 0.15		    --ON-OFF
			storage_barrel = 0.1	--CHANCE
			storage_big = 0.05		--CHANCE


			-- small plants --
			desert_plants = 0.15		--ON-OFF

			flowers = 0.001			    --ON-OFF

			water_lilies = 0		--ON-OFF


			-- monoliths and stones --
			monoliths = 0.1			--ON-OFF
			monoliths_damaged = 0		--CHANCE --UNUSED
			monoliths_amount = 1.8	    --AMOUNT +/- 100%

			rocks = 0					--ON-OFF
			rocks_amount = 1.4		    --AMOUNT +/- 100%


		elseif type == "tent" then


			-- large structures --
			paving = 0.05						--ON-OFF
			paving_type = "dirt"				--STRING
			paving_clean = 0					--ON-OFF
			paving_tiles = math.random(1,4)	    --AMOUNT

			town = 0.01 						--ON-OFF--multiple villages close together, reinforeced with paving and castle
			town_size = 3						--VALUE
			town_ruined = false	    			--ON-OFF --This is not to ruin villages without the art for it ,:)
			town_paving_bonus = 0.3				--VALUE
			town_camp_bonus = 0.8				--VALUE
			town_camp_keep_bonus = 0.01			--VALUE
			town_camp_bonus_tiles = math.random(2,4)--VALUE
			town_cut_trees_bonus = 0.2			--VALUE
			town_bridge_bonus = 0.4 			--VALUE
			town_fire_bonus = 0.2				--VALUE
			town_fire_bonus_campfire = 0		--VALUE

			camp = 0.005 						--ON-OFF -- little castle (BALANCE THIS ONE), one or multiple outposts
			camp_size = math.random(1,2)		--VALUE
			camp_keep = 0.5						--ON-OFF --some camps still won't have 2+ tiles of camp adjacent generated
			camp_paving_bonus = 0.2				--VALUE
			camp_walls_bonus = 0.1 				--VALUE
			camp_bridge_bonus = 0.3				--VALUE
			camp_fire_bonus = 0.3				--VALUE
			camp_fire_bonus_campfire = -0.7		--VALUE

			walls = 0.05						--ON-OFF


			-- bridges --
			bridge = 0 		--ON-OFF-- over river, can be stone or regular, reinforced with paving

			wharf = 0 		--ON-OFF

			boat = 0		--ON-OFF--TODO docking boat --TODO high chance


			-- misc -- (due to hard placement/ working with them later on)
			cut_trees = 0.05				--ON-OFF
			cut_trees_min_range = math.random(0,1)--VALUE
			cut_trees_outer_ring_width = 1 	--VALUE

			fence = 0.000001				--ON-OFF-- pen, rangery, regular fence --TODO add rangery
			fence_around = 1				--ON-OFF
			fence_around_chance = 0.4 		--CHANCE reduces amount of corners, 1 all valid corners get a fence, 0 means no fence at all
			fence_paddock_count = 1			--AMOUNT


			-- landscapes --


			-- buildings --


			-- scattered around settlement --
			torches = 0 				--ON-OFF--TODO

			fire = 0.35					--ON-OFF
			fire_campfire = 1	 		--ON-OFF 0 means allways brazier
			fire_burning = 0.3			--CHANCE
			fire_brazier_max = 1		--AMOUNT

			orcish_flags = 0			--ON-OFF --possibly if tents are for orcs, currently not possible, just noting
			orcish_flags_amount = 1.3	--AMOUNT +/- 100%


			-- gear --
			fishing_gear = 0.15		--ON-OFF

			storage = 0.0001		--ON-OFF
			storage_barrel = 0		--CHANCE
			storage_big = 0			--CHANCE


			-- small plants --


			-- monoliths and stones --


		elseif type == "orcish" then


			-- large structures --
			paving = 0.05						--ON-OFF
			paving_type = "dirt"				--STRING
			paving_clean = 0					--ON-OFF
			paving_tiles = math.random(4,6)	    --AMOUNT

			town = 0.015 						--ON-OFF--multiple villages close together, reinforeced with paving and castle
			town_size = 3						--VALUE
			town_paving_bonus = 0.1				--VALUE
			town_camp_bonus = 0.3				--VALUE
			town_camp_keep_bonus = 0.05			--VALUE
			town_camp_bonus_tiles = 2			--VALUE
			town_cut_trees_bonus = 0.3			--VALUE
			town_bridge_bonus = 0.05 			--VALUE
			town_fire_bonus = 0.02				--VALUE
			town_fire_bonus_campfire = -0.0001	--VALUE

			camp = 0.2 							--ON-OFF -- little castle (BALANCE THIS ONE), one or multiple outposts
			camp_size = math.random(1,4)		--VALUE
			camp_keep = 0.15					--ON-OFF --some camps still won't have 2+ tiles of camp adjacent generated
			camp_paving_bonus = 0.1				--VALUE
			camp_walls_bonus = 0.0001 			--VALUE
			camp_bridge_bonus = 0.01			--VALUE
			camp_fire_bonus = 0.2				--VALUE
			camp_fire_bonus_campfire = -0.001	--VALUE

			walls = 0.0001						--ON-OFF


			-- bridges --
			bridge = 0.01 	--ON-OFF-- over river, can be stone or regular, reinforced with paving

			wharf = 0.05 	--ON-OFF

			boat = 0		--ON-OFF--TODO docking boat


			-- misc -- (due to hard placement/ working with them later on)
			cut_trees = 0.6					--ON-OFF
			cut_trees_min_range = 1			--VALUE
			cut_trees_outer_ring_width = 1 	--VALUE

			fence = 0.15					--ON-OFF-- pen, rangery, regular fence --TODO add rangery
			fence_around = 0.7				--ON-OFF
			fence_around_chance = 0.5 		--CHANCE reduces amount of corners, 1 all valid corners get a fence, 0 means no fence at all
			fence_paddock_count = 1			--AMOUNT


			-- landscapes --
			pond = 0.001 						--ON-OFF--pond or oasis
			pond_trees = 0						--ON-OFF

			grain_farm = 0.05				    --ON-OFF
			grain_farm_amount = 0.9			    --CHANCE of otherwise fine tiles NOT being discarded
			big_grain_farm = 0					--ON-OFF
			small_grain_farm_max_tiles = 5	    --AMOUNT
			grain_windmill_bonus = 0

			mushroom_farm = 0.05					--ON-OFF
			big_mushroom_farm = 0.15			--ON-OFF
			small_mushroom_farm_max_tiles = math.random(3,5)	--AMOUNT

			kelp_farm = 0						--ON-OFF
			big_kelp_farm = 0.2				    --ON-OFF
			small_kelp_farm_max_tiles = math.random(5,6)	--AMOUNT


			-- buildings --


			-- scattered around settlement --
			torches = 0 				--ON-OFF--TODO

			fire = 0.1					--ON-OFF
			fire_campfire = 0.999 	    --ON-OFF 0 means allways brazier
			fire_burning = 0.5			--CHANCE
			fire_brazier_max = 1		--AMOUNT

			orcish_flags = 0.25			--ON-OFF
			orcish_flags_amount = 1.35	--AMOUNT +/- 100%

			skulls = 0.2			    --ON-OFF
			skulls_amount = 1.6		    --AMOUNT +/- 100%

			shipwreck = 0				--ON-OFF


			-- gear --
			altar = 0				--ON-OFF
			altar_dark = 0		    --CHANCE

			blacksmith = 0.1	    --ON-OFF
			blacksmith_gear = 0		--CHANCE

			hunting_gear = 0.02		--ON-OFF

			fishing_gear = 0.005	--ON-OFF

			storage = 0.05		    --ON-OFF
			storage_barrel = 0.9	--CHANCE
			storage_big = 0.05		--CHANCE


			-- small plants --
			desert_plants = 0.0001	--ON-OFF

			flowers = 0			    --ON-OFF

			water_lilies = 0		--ON-OFF


			-- monoliths and stones --
			monoliths = 0.003			--ON-OFF
			monoliths_damaged = 0		--CHANCE --UNUSED
			monoliths_amount = 0.9	    --AMOUNT +/- 100%

			rocks = 0.01				--ON-OFF
			rocks_amount = 0.9		    --AMOUNT +/- 100%


		elseif type == "elven" then


			-- large structures --
			paving = 0.05						--ON-OFF
			paving_type = "dirt"				--STRING
			paving_clean = 0					--ON-OFF
			paving_tiles = math.random(2,4)	    --AMOUNT

			town = 0.03 						--ON-OFF--multiple villages close together, reinforeced with paving and castle
			town_size = 3						--VALUE
			town_ruined = false	    			--ON-OFF --This is not to ruin villages without the art for it ,:)
			town_paving_bonus = 0.05			--VALUE
			town_camp_bonus = 0.2				--VALUE
			town_camp_keep_bonus = 0.01			--VALUE
			town_camp_bonus_tiles = math.random(0,3)--VALUE
			town_cut_trees_bonus = 0			--VALUE
			town_bridge_bonus = 0.3 			--VALUE
			town_fire_bonus = 0.05				--VALUE
			town_fire_bonus_campfire = 0		--VALUE

			camp = 0.1 							--ON-OFF -- little castle (BALANCE THIS ONE), one or multiple outposts
			camp_size = math.random(1,3)		--VALUE
			camp_keep = 0.3					--ON-OFF --some camps still won't have 2+ tiles of camp adjacent generated
			camp_paving_bonus = 0.05			--VALUE
			camp_walls_bonus = 0.01 			--VALUE
			camp_bridge_bonus = 0.3				--VALUE
			camp_fire_bonus = 0.1				--VALUE
			camp_fire_bonus_campfire = -0.5		--VALUE

			walls = 0.1							--ON-OFF


			-- bridges --
			bridge = 0.2 	--ON-OFF-- over river, can be stone or regular, reinforced with paving

			wharf = 0.3 	--ON-OFF

			boat = 0		--ON-OFF--TODO docking boat


			-- misc -- (due to hard placement/ working with them later on)
			cut_trees = 0					--ON-OFF
			cut_trees_min_range = 1			--VALUE
			cut_trees_outer_ring_width = 1 	--VALUE

			fence = 0.04					--ON-OFF-- pen, rangery, regular fence --TODO add rangery
			fence_around = 0.95				--ON-OFF
			fence_around_chance = 0.5 		--CHANCE reduces amount of corners, 1 all valid corners get a fence, 0 means no fence at all
			fence_paddock_count = 1			--AMOUNT


			-- landscapes --
			big_tree = 0.15						--ON-OFF
			big_tree_oak = 0					--ON-OFF
			big_tree_dead = 0.04				--CHANCE further increased on bad terrain
			big_tree_circle = 0.2			    --ON-OFF

			pond = 0.02 						--ON-OFF--pond or oasis
			pond_trees = 0.7					--ON-OFF

			grain_farm = 0.01				    --ON-OFF
			grain_farm_amount = 0.9			    --CHANCE of otherwise fine tiles NOT being discarded
			big_grain_farm = 0					--ON-OFF
			small_grain_farm_max_tiles = 6	    --AMOUNT
			grain_windmill_bonus = 0.05

			mushroom_farm = 0					--ON-OFF
			big_mushroom_farm = 0.15			--ON-OFF
			small_mushroom_farm_max_tiles = math.random(3,5)	--AMOUNT

			kelp_farm = 0.01					--ON-OFF
			big_kelp_farm = 0				    --ON-OFF
			small_kelp_farm_max_tiles = math.random(2,4)	--AMOUNT


			-- buildings --
			lighthouse = 0.1			    --ON-OFF

			windmill = 0.005				--ON-OFF

			dwarven_building = 0.005		--ON-OFF
			dwarven_building_mine = 0.01	--ON-OFF


			-- scattered around settlement --
			torches = 0 				--ON-OFF--TODO

			fire = 0.01					--ON-OFF
			fire_campfire = 0.001 	    --ON-OFF 0 means allways brazier
			fire_burning = 0.15			--CHANCE
			fire_brazier_max = 1		--AMOUNT

			orcish_flags = 0			--ON-OFF
			orcish_flags_amount = 1.3	--AMOUNT +/- 100%

			skulls = 0				    --ON-OFF
			skulls_amount = 1.6		    --AMOUNT +/- 100%

			shipwreck = 0				--ON-OFF


			-- gear --
			altar = 0.1				--ON-OFF
			altar_dark = 0		    --CHANCE

			blacksmith = 0.1	    --ON-OFF
			blacksmith_gear = 0.001	--CHANCE

			hunting_gear = 0.001	--ON-OFF

			fishing_gear = 0.25		--ON-OFF

			storage = 0.02			    --ON-OFF
			storage_barrel = 0.1	--CHANCE
			storage_big = 0.3		--CHANCE


			-- small plants --
			desert_plants = 0.3		--ON-OFF

			flowers = 0.3			    --ON-OFF

			water_lilies = 0.3		--ON-OFF


			-- monoliths and stones --
			monoliths = 0.05				--ON-OFF
			monoliths_damaged = 0		--CHANCE --UNUSED
			monoliths_amount = 1.4	    --AMOUNT +/- 100%

			rocks = 0					--ON-OFF
			rocks_amount = 1.4		    --AMOUNT +/- 100%


		elseif type == "cottage" then


			-- large structures --
			paving = 0.2						--ON-OFF
			paving_type = "dirt"				--STRING
			paving_clean = 0					--ON-OFF
			paving_tiles = math.random(3,5)	    --AMOUNT

			town = 0.025 						--ON-OFF--multiple villages close together, reinforeced with paving and castle
			town_size = 3						--VALUE
			town_paving_bonus = 0.4				--VALUE
			town_camp_bonus = 0.5				--VALUE
			town_camp_keep_bonus = 0.3			--VALUE
			town_camp_bonus_tiles = math.random(2,4)--VALUE
			town_cut_trees_bonus = 0.3			--VALUE
			town_bridge_bonus = 0.3 			--VALUE
			town_fire_bonus = 0.1				--VALUE
			town_fire_bonus_campfire = -1		--VALUE

			camp = 0.2 							--ON-OFF -- little castle (BALANCE THIS ONE), one or multiple outposts
			camp_size = math.random(1,3)		--VALUE
			camp_keep = 0.5						--ON-OFF --some camps still won't have 2+ tiles of camp adjacent generated
			camp_paving_bonus = 0.002			--VALUE
			camp_walls_bonus = 0.05				--VALUE
			camp_bridge_bonus = 0.1				--VALUE
			camp_fire_bonus = 0.15				--VALUE
			camp_fire_bonus_campfire = -0.001	--VALUE

			walls = 0.06						--ON-OFF


			-- bridges --
			bridge = 0.25 		--ON-OFF-- over river, can be stone or regular, reinforced with paving

			wharf = 0.05 		--ON-OFF

			boat = 0		--ON-OFF--TODO docking boat


			-- misc -- (due to hard placement/ working with them later on)
			cut_trees = 0.3					--ON-OFF
			cut_trees_min_range = 1			--VALUE
			cut_trees_outer_ring_width = 1 	--VALUE

			fence = 0.1						--ON-OFF-- pen, rangery, regular fence --TODO add rangery
			fence_around = 0.25				--ON-OFF
			fence_around_chance = 0.5 		--CHANCE reduces amount of corners, 1 all valid corners get a fence, 0 means no fence at all
			fence_paddock_count = 1			--AMOUNT


			-- landscapes --
			big_tree = 0.0001					--ON-OFF
			big_tree_oak = 0					--ON-OFF
			big_tree_dead = 0.05				--CHANCE further increased on bad terrain
			big_tree_circle = 0				    --ON-OFF

			pond = 0.05 						--ON-OFF--pond or oasis
			pond_trees = 0.1					--ON-OFF

			grain_farm = 0.65				    --ON-OFF
			grain_farm_amount = 0.8			    --CHANCE of otherwise fine tiles NOT being discarded
			big_grain_farm = 0.15				--ON-OFF
			small_grain_farm_max_tiles = 7	    --AMOUNT
			grain_windmill_bonus = 0.15

			mushroom_farm = 0					--ON-OFF
			big_mushroom_farm = 0.15			--ON-OFF
			small_mushroom_farm_max_tiles = math.random(3,5)	--AMOUNT

			kelp_farm = 0						--ON-OFF
			big_kelp_farm = 0.2				    --ON-OFF
			small_kelp_farm_max_tiles = math.random(5,6)	--AMOUNT


			-- buildings --
			lighthouse = 0.0000001		    --ON-OFF

			windmill = 0.15					--ON-OFF

			dwarven_building = 0.005		--ON-OFF
			dwarven_building_mine = 1		--ON-OFF


			-- scattered around settlement --
			torches = 0 				--ON-OFF--TODO

			fire = 0.02					--ON-OFF
			fire_campfire = 0.2 		    --ON-OFF 0 means allways brazier
			fire_burning = 0.5			--CHANCE
			fire_brazier_max = 1		--AMOUNT

			orcish_flags = 0			--ON-OFF
			orcish_flags_amount = 1.3	--AMOUNT +/- 100%

			skulls = 0				    --ON-OFF
			skulls_amount = 1.6		    --AMOUNT +/- 100%

			shipwreck = 0				--ON-OFF


			-- gear --
			altar = 0.0000001		--ON-OFF
			altar_dark = 0.0001	    --CHANCE

			blacksmith = 0.1		   --ON-OFF
			blacksmith_gear = 0.02	--CHANCE

			hunting_gear = 0.0001	--ON-OFF

			fishing_gear = 0.005	--ON-OFF

			storage = 0.02			    --ON-OFF
			storage_barrel = 0.5	--CHANCE
			storage_big = 0.25		--CHANCE


			-- small plants --
			desert_plants = 0		--ON-OFF

			flowers = 0			    --ON-OFF

			water_lilies = 0		--ON-OFF


			-- monoliths and stones --
			monoliths = 0				--ON-OFF
			monoliths_damaged = 0		--CHANCE --UNUSED
			monoliths_amount = 1.4	    --AMOUNT +/- 100%

			rocks = 0					--ON-OFF
			rocks_amount = 1.4		    --AMOUNT +/- 100%


		elseif type == "human" then


			-- large structures --
			paving = 0.3						--ON-OFF
			paving_type = "stone"				--STRING
			paving_clean = 0.35					--ON-OFF
			paving_tiles = math.random(3,5)	    --AMOUNT

			town = 0.3	 						--ON-OFF--multiple villages close together, reinforeced with paving and castle
			town_size = 3						--VALUE
			town_ruined = false
			town_paving_bonus = 0.69			--VALUE --TODO add more paving tile for towns :D
			town_camp_bonus = 0.5				--VALUE
			town_camp_keep_bonus = 0.5			--VALUE
			town_camp_bonus_tiles = 3			--VALUE
			town_cut_trees_bonus = 0.7			--VALUE
			town_bridge_bonus = 0.75			--VALUE
			town_fire_bonus = 0.2				--VALUE
			town_fire_bonus_campfire = 0		--VALUE

			camp = 0.2 							--ON-OFF -- little castle (BALANCE THIS ONE), one or multiple outposts
			camp_size = math.random(1,3)		--VALUE
			camp_keep = 0.25					--ON-OFF --some camps still won't have 2+ tiles of camp adjacent generated
			camp_paving_bonus = 0.005			--VALUE
			camp_walls_bonus = 0.05				--VALUE
			camp_bridge_bonus = 0.01			--VALUE
			camp_fire_bonus = 0.5				--VALUE
			camp_fire_bonus_campfire = 0		--VALUE

			walls = 0.15						--ON-OFF


			-- bridges --
			bridge = 0.2	--ON-OFF-- over river, can be stone or regular, reinforced with paving

			wharf = 0.001	--ON-OFF

			boat = 0		--ON-OFF--TODO docking boat


			-- misc -- (due to hard placement/ working with them later on)
			cut_trees = 0.25					--ON-OFF
			cut_trees_min_range = 1			--VALUE
			cut_trees_outer_ring_width = 1 	--VALUE

			fence = 0.005					--ON-OFF-- pen, rangery, regular fence --TODO add rangery
			fence_around = 1				--ON-OFF
			fence_around_chance = 0.35 		--CHANCE reduces amount of corners, 1 all valid corners get a fence, 0 means no fence at all
			fence_paddock_count = 1			--AMOUNT


			-- landscapes --
			big_tree = 0.05						--ON-OFF
			big_tree_oak = 1					--ON-OFF
			big_tree_dead = 0.05				--CHANCE further increased on bad terrain
			big_tree_circle = 0				    --ON-OFF

			pond = 0.0000001					--ON-OFF--pond or oasis
			pond_trees = 0						--ON-OFF

			grain_farm = 0.05				    --ON-OFF
			grain_farm_amount = 0.3			    --CHANCE of otherwise fine tiles NOT being discarded
			big_grain_farm = 0					--ON-OFF
			small_grain_farm_max_tiles = 5	    --AMOUNT
			grain_windmill_bonus = 0.1

			mushroom_farm = 0					--ON-OFF
			big_mushroom_farm = 0.15			--ON-OFF
			small_mushroom_farm_max_tiles = math.random(3,5)	--AMOUNT

			kelp_farm = 0						--ON-OFF
			big_kelp_farm = 0.2				    --ON-OFF
			small_kelp_farm_max_tiles = math.random(5,6)	--AMOUNT


			-- buildings --
			lighthouse = 0.5			    --ON-OFF

			windmill = 0					--ON-OFF

			dwarven_building = 0.00001		--ON-OFF
			dwarven_building_mine = 0		--ON-OFF


			-- scattered around settlement --
			torches = 0 				--ON-OFF--TODO

			fire = 0.3					--ON-OFF
			fire_campfire = 0 		    --ON-OFF 0 means allways brazier
			fire_burning = 0.7			--CHANCE
			fire_brazier_max = 1		--AMOUNT

			orcish_flags = 0			--ON-OFF
			orcish_flags_amount = 1.3	--AMOUNT +/- 100%

			skulls = 0				    --ON-OFF
			skulls_amount = 1.6		    --AMOUNT +/- 100%

			shipwreck = 0				--ON-OFF


			-- gear --
			altar = 0.05			--ON-OFF
			altar_dark = 0		    --CHANCE

			blacksmith = 0.15	    --ON-OFF
			blacksmith_gear = 0.25	--CHANCE

			hunting_gear = 0		--ON-OFF

			fishing_gear = 0		--ON-OFF

			storage = 0.1		    --ON-OFF
			storage_barrel = 0.5	--CHANCE
			storage_big = 0.35		--CHANCE


			-- small plants --
			desert_plants = 0		--ON-OFF

			flowers = 0			    --ON-OFF

			water_lilies = 0		--ON-OFF


			-- monoliths and stones --
			monoliths = 0.01			--ON-OFF
			monoliths_damaged = 0		--CHANCE --UNUSED
			monoliths_amount = 1.0	    --AMOUNT +/- 100%

			rocks = 0					--ON-OFF
			rocks_amount = 1.4		    --AMOUNT +/- 100%


		elseif type == "windmill" then


			-- large structures --
			paving = 0.25						--ON-OFF
			paving_type = "dirt"				--STRING
			paving_clean = 0					--ON-OFF
			paving_tiles = math.random(2,4)	    --AMOUNT

			town = 0.01 						--ON-OFF--multiple villages close together, reinforeced with paving and castle
			town_size = 3						--VALUE
			town_ruined = false
			town_paving_bonus = 0.7				--VALUE
			town_camp_bonus = 0.3				--VALUE
			town_camp_keep_bonus = 0.05			--VALUE
			town_camp_bonus_tiles = math.random(1,2)--VALUE
			town_cut_trees_bonus = 0.1			--VALUE
			town_bridge_bonus = 0.3 			--VALUE
			town_fire_bonus = 0.02				--VALUE
			town_fire_bonus_campfire = 0		--VALUE

			camp = 0.04							--ON-OFF -- little castle (BALANCE THIS ONE), one or multiple outposts
			camp_size = math.random(1,2)		--VALUE
			camp_keep = 0.3						--ON-OFF --some camps still won't have 2+ tiles of camp adjacent generated
			camp_paving_bonus = 0.01			--VALUE
			camp_walls_bonus = 0.1 				--VALUE
			camp_bridge_bonus = 0.05			--VALUE
			camp_fire_bonus = 0.05				--VALUE
			camp_fire_bonus_campfire = 0		--VALUE

			walls = 0.05						--ON-OFF


			-- bridges --
			bridge = 0.6 	--ON-OFF-- over river, can be stone or regular, reinforced with paving

			wharf = 0.2		--ON-OFF

			boat = 0		--ON-OFF--TODO docking boat


			-- misc -- (due to hard placement/ working with them later on)
			cut_trees = 0.85					--ON-OFF
			cut_trees_min_range = 1			--VALUE
			cut_trees_outer_ring_width = math.random(1,2)--VALUE

			fence = 0.2						--ON-OFF-- pen, rangery, regular fence --TODO add rangery
			fence_around = 1				--ON-OFF
			fence_around_chance = 0.5 		--CHANCE reduces amount of corners, 1 all valid corners get a fence, 0 means no fence at all
			fence_paddock_count = 1			--AMOUNT


			-- landscapes --
			big_tree = 0.0001					--ON-OFF
			big_tree_oak = 0					--ON-OFF
			big_tree_dead = 0.05				--CHANCE further increased on bad terrain
			big_tree_circle = 0				    --ON-OFF

			pond = 0.15 						--ON-OFF--pond or oasis
			pond_trees = 0						--ON-OFF

			grain_farm = 0.15				    --ON-OFF
			grain_farm_amount = 0.85		    --CHANCE of otherwise fine tiles NOT being discarded
			big_grain_farm = 0.8				--ON-OFF
			small_grain_farm_max_tiles = 9	    --AMOUNT
			grain_windmill_bonus = 0.1

			mushroom_farm = 0					--ON-OFF
			big_mushroom_farm = 0.15			--ON-OFF
			small_mushroom_farm_max_tiles = math.random(3,5)	--AMOUNT

			kelp_farm = 0.0000001				--ON-OFF
			big_kelp_farm = 0.2				    --ON-OFF
			small_kelp_farm_max_tiles = math.random(5,6)	--AMOUNT


			-- buildings --
			lighthouse = 0.05			    --ON-OFF

			windmill = 0.18					--ON-OFF

			dwarven_building = 0			--ON-OFF
			dwarven_building_mine = 1		--ON-OFF


			-- scattered around settlement --
			torches = 0 				--ON-OFF--TODO

			fire = 0.02					--ON-OFF
			fire_campfire = 0 		    --ON-OFF 0 means allways brazier
			fire_burning = 0.15			--CHANCE
			fire_brazier_max = 1		--AMOUNT

			orcish_flags = 0			--ON-OFF
			orcish_flags_amount = 1.3	--AMOUNT +/- 100%

			skulls = 0				    --ON-OFF
			skulls_amount = 1.6		    --AMOUNT +/- 100%

			shipwreck = 0				--ON-OFF


			-- gear --
			altar = 0				--ON-OFF
			altar_dark = 0		    --CHANCE

			blacksmith = 0		    --ON-OFF
			blacksmith_gear = 0.2	--CHANCE

			hunting_gear = 0		--ON-OFF

			fishing_gear = 0.005	--ON-OFF

			storage = 0.12		    --ON-OFF
			storage_barrel = 0.04	--CHANCE
			storage_big = 0.35		--CHANCE


			-- small plants --
			desert_plants = 0		--ON-OFF

			flowers = 0.3		    --ON-OFF

			water_lilies = 0.02		--ON-OFF


			-- monoliths and stones --
			monoliths = 0				--ON-OFF
			monoliths_damaged = 0		--CHANCE --UNUSED
			monoliths_amount = 1.4	    --AMOUNT +/- 100%

			rocks = 0					--ON-OFF
			rocks_amount = 1.4		    --AMOUNT +/- 100%


		elseif type == "stone" then


			-- large structures --
			paving = 0.1						--ON-OFF
			if math.random() < 0.85 then paving_type = "stone" else paving_type = "dirt" end--STRING --TODO, also both camp types
			paving_clean = 0					--ON-OFF
			paving_tiles = math.random(2,4)	    --AMOUNT

			town = 0.03							--ON-OFF--multiple villages close together, reinforeced with paving and castle
			town_size = math.random(1,2)		--VALUE
			town_paving_bonus = 0.5				--VALUE
			town_camp_bonus = 0.25				--VALUE
			town_camp_keep_bonus = 0.4			--VALUE
			town_camp_bonus_tiles = 3			--VALUE
			town_cut_trees_bonus = 0.2			--VALUE
			town_bridge_bonus = 0.3				--VALUE
			town_fire_bonus = 0.1				--VALUE
			town_fire_bonus_campfire = -1		--VALUE

			camp = 0.12							--ON-OFF -- little castle (BALANCE THIS ONE), one or multiple outposts
			camp_size = math.random(2,3)		--VALUE
			camp_keep = 0.1						--ON-OFF --some camps still won't have 2+ tiles of camp adjacent generated
			camp_paving_bonus = 0.1				--VALUE
			camp_walls_bonus = 0.2 				--VALUE
			camp_bridge_bonus = 0.2				--VALUE
			camp_fire_bonus = 0.2				--VALUE
			camp_fire_bonus_campfire = -0.05	--VALUE

			walls = 0.1							--ON-OFF


			-- bridges --
			bridge = 0.01	--ON-OFF-- over river, can be stone or regular, reinforced with paving

			wharf = 0 		--ON-OFF

			boat = 0		--ON-OFF--TODO docking boat


			-- misc -- (due to hard placement/ working with them later on)
			cut_trees = 0.1					--ON-OFF
			cut_trees_min_range = 0			--VALUE
			cut_trees_outer_ring_width = 2 	--VALUE

			fence = 0.18					--ON-OFF-- pen, rangery, regular fence --TODO add rangery
			fence_around = 0.1				--ON-OFF
			fence_around_chance = 0.6 		--CHANCE reduces amount of corners, 1 all valid corners get a fence, 0 means no fence at all
			fence_paddock_count = 1			--AMOUNT


			-- landscapes --
			big_tree = 0.01						--ON-OFF
			big_tree_oak = 0					--ON-OFF
			big_tree_dead = 0.05				--CHANCE further increased on bad terrain
			big_tree_circle = 0				    --ON-OFF

			pond = 0.1 							--ON-OFF--pond or oasis
			pond_trees = 0.35					--ON-OFF

			grain_farm = 0.1				    --ON-OFF
			grain_farm_amount = 0.4			    --CHANCE of otherwise fine tiles NOT being discarded
			big_grain_farm = 0					--ON-OFF
			small_grain_farm_max_tiles = 5	    --AMOUNT
			grain_windmill_bonus = 0.15

			mushroom_farm = 0					--ON-OFF
			big_mushroom_farm = 0.15			--ON-OFF
			small_mushroom_farm_max_tiles = math.random(3,5)	--AMOUNT

			kelp_farm = 0						--ON-OFF
			big_kelp_farm = 0.2				    --ON-OFF
			small_kelp_farm_max_tiles = math.random(5,6)	--AMOUNT


			-- buildings --
			lighthouse = 0.01			    --ON-OFF

			windmill = 0.1					--ON-OFF

			dwarven_building = 0.2			--ON-OFF
			dwarven_building_mine = 0.85	--ON-OFF


			-- scattered around settlement --
			torches = 0 				--ON-OFF--TODO

			fire = 0.05					--ON-OFF
			fire_campfire = 0.7		    --ON-OFF 0 means allways brazier
			fire_burning = 0.2			--CHANCE
			fire_brazier_max = 1		--AMOUNT

			orcish_flags = 0			--ON-OFF
			orcish_flags_amount = 1.3	--AMOUNT +/- 100%

			skulls = 0.01			    --ON-OFF
			skulls_amount = 1.15	    --AMOUNT +/- 100%

			shipwreck = 0				--ON-OFF


			-- gear --
			altar = 0				--ON-OFF
			altar_dark = 0		    --CHANCE

			blacksmith = 0.09	    --ON-OFF
			blacksmith_gear = 0		--CHANCE

			hunting_gear = 0.01		--ON-OFF

			fishing_gear = 0.07		--ON-OFF

			storage = 0.05		    --ON-OFF
			storage_barrel = 0.1	--CHANCE
			storage_big = 0.00001	--CHANCE


			-- small plants --
			desert_plants = 0.01	--ON-OFF

			flowers = 0.01		    --ON-OFF

			water_lilies = 0.0000001--ON-OFF


			-- monoliths and stones --
			monoliths = 0.02			--ON-OFF
			monoliths_damaged = 0		--CHANCE --UNUSED
			monoliths_amount = 1	    --AMOUNT +/- 100%

			rocks = 0					--ON-OFF
			rocks_amount = 1.4		    --AMOUNT +/- 100%


		elseif type == "tropical" then


			-- large structures --
			paving = 0.05						--ON-OFF
			paving_type = "dirt"				--STRING
			paving_clean = 0					--ON-OFF
			paving_tiles = math.random(2,4)	    --AMOUNT

			town = 0.01 						--ON-OFF--multiple villages close together, reinforeced with paving and castle
			town_size = 3						--VALUE
			town_paving_bonus = 0.45			--VALUE
			town_camp_bonus = 0.2				--VALUE
			town_camp_keep_bonus = 0.05			--VALUE
			town_camp_bonus_tiles = 1			--VALUE
			town_cut_trees_bonus = 0.2			--VALUE
			town_bridge_bonus = 0.1				--VALUE
			town_fire_bonus = 0.01				--VALUE
			town_fire_bonus_campfire = 0		--VALUE

			camp = 0.05							--ON-OFF -- little castle (BALANCE THIS ONE), one or multiple outposts
			camp_size = math.random(1,3)		--VALUE
			camp_keep = 0.1						--ON-OFF --some camps still won't have 2+ tiles of camp adjacent generated
			camp_paving_bonus = 0.01			--VALUE
			camp_walls_bonus = 0.0000001		--VALUE
			camp_bridge_bonus = 0.05			--VALUE
			camp_fire_bonus = 0.5				--VALUE
			camp_fire_bonus_campfire = 0		--VALUE

			walls = 0.03						--ON-OFF


			-- bridges --
			bridge = 0.15 	--ON-OFF-- over river, can be stone or regular, reinforced with paving

			wharf = 0.5 	--ON-OFF

			boat = 0		--ON-OFF--TODO docking boat


			-- misc -- (due to hard placement/ working with them later on)
			cut_trees = 0.15					--ON-OFF
			cut_trees_min_range = 1			--VALUE
			cut_trees_outer_ring_width = 1 	--VALUE

			fence = 0.04					--ON-OFF-- pen, rangery, regular fence --TODO add rangery
			fence_around = 0.85				--ON-OFF
			fence_around_chance = 0.45 		--CHANCE reduces amount of corners, 1 all valid corners get a fence, 0 means no fence at all
			fence_paddock_count = 1			--AMOUNT


			-- landscapes --
			big_tree = 0.05						--ON-OFF
			big_tree_oak = 0					--ON-OFF
			big_tree_dead = 0.05				--CHANCE further increased on bad terrain
			big_tree_circle = 0.02			    --ON-OFF

			pond = 0.03							--ON-OFF--pond or oasis
			pond_trees = 0.5					--ON-OFF

			grain_farm = 0.15				    --ON-OFF
			grain_farm_amount = 0.7			    --CHANCE of otherwise fine tiles NOT being discarded
			big_grain_farm = 0					--ON-OFF
			small_grain_farm_max_tiles = 6	    --AMOUNT
			grain_windmill_bonus = 0.15

			mushroom_farm = 0.05				--ON-OFF
			big_mushroom_farm = 0				--ON-OFF
			small_mushroom_farm_max_tiles = math.random(2,4)	--AMOUNT

			kelp_farm = 0						--ON-OFF
			big_kelp_farm = 0.2				    --ON-OFF
			small_kelp_farm_max_tiles = math.random(5,6)	--AMOUNT


			-- buildings --
			lighthouse = 0				    --ON-OFF

			windmill = 0.005				--ON-OFF

			dwarven_building = 0			--ON-OFF
			dwarven_building_mine = 1		--ON-OFF


			-- scattered around settlement --
			torches = 0 				--ON-OFF--TODO

			fire = 0.25					--ON-OFF
			fire_campfire = 1 		    --ON-OFF 0 means allways brazier
			fire_burning = 0.35			--CHANCE
			fire_brazier_max = 1		--AMOUNT

			orcish_flags = 0			--ON-OFF --TODO needs to be slitted to goblin village to add this, (only if goblin village is added)
			orcish_flags_amount = 1.3	--AMOUNT +/- 100%

			skulls = 0.001			    --ON-OFF
			skulls_amount = 1.3		    --AMOUNT +/- 100%

			shipwreck = 0				--ON-OFF


			-- gear --
			altar = 0				--ON-OFF
			altar_dark = 0		    --CHANCE

			blacksmith = 0		    --ON-OFF
			blacksmith_gear = 0.2	--CHANCE

			hunting_gear = 0		--ON-OFF

			fishing_gear = 0.4		--ON-OFF

			storage = 0.06			   --ON-OFF
			storage_barrel = 0.95	--CHANCE
			storage_big = 0.02		--CHANCE


			-- small plants --
			desert_plants = 0.1		--ON-OFF

			flowers = 0.05			   --ON-OFF

			water_lilies = 0.05		--ON-OFF


			-- monoliths and stones --
			monoliths = 0				--ON-OFF
			monoliths_damaged = 0		--CHANCE --UNUSED
			monoliths_amount = 1.4	    --AMOUNT +/- 100%

			rocks = 0					--ON-OFF
			rocks_amount = 1.4		    --AMOUNT +/- 100%


		elseif type == "drake" then


			-- large structures --
			paving = 0.15						--ON-OFF
			paving_type = "stone"				--STRING
			paving_clean = 0.25					--ON-OFF
			paving_tiles = math.random(3,5)	    --AMOUNT

			town = 0.03 						--ON-OFF--multiple villages close together, reinforeced with paving and castle
			town_size = 3						--VALUE
			town_ruined = false
			town_paving_bonus = 0.3				--VALUE
			town_camp_bonus = 0.3				--VALUE
			town_camp_keep_bonus = 0.05			--VALUE
			town_camp_bonus_tiles = math.random(2,3)--VALUE
			town_cut_trees_bonus = 0.5			--VALUE
			town_bridge_bonus = 0.2				--VALUE
			town_fire_bonus = 0.1				--VALUE
			town_fire_bonus_campfire = -0.2		--VALUE

			camp = 0.015 						--ON-OFF -- little castle (BALANCE THIS ONE), one or multiple outposts
			camp_size = math.random(0,2)		--VALUE
			camp_keep = 0.05					--ON-OFF --some camps still won't have 2+ tiles of camp adjacent generated
			camp_paving_bonus = 0.2				--VALUE
			camp_walls_bonus = 0.1 				--VALUE
			camp_bridge_bonus = 0.15			--VALUE
			camp_fire_bonus = 0.4				--VALUE
			camp_fire_bonus_campfire = 0.2		--VALUE

			walls = 0.04						--ON-OFF


			-- bridges --
			bridge = 0.01	--ON-OFF-- over river, can be stone or regular, reinforced with paving

			wharf = 0 		--ON-OFF

			boat = 0		--ON-OFF--TODO docking boat


			-- misc -- (due to hard placement/ working with them later on)
			cut_trees = 0.9					--ON-OFF
			cut_trees_min_range = 1			--VALUE
			cut_trees_outer_ring_width = 1 	--VALUE

			fence = 0.05					--ON-OFF-- pen, rangery, regular fence --TODO add rangery
			fence_around = 0				--ON-OFF
			fence_around_chance = 0.5 		--CHANCE reduces amount of corners, 1 all valid corners get a fence, 0 means no fence at all
			fence_paddock_count = 1			--AMOUNT


			-- landscapes --
			big_tree = 0.1						--ON-OFF
			big_tree_oak = 0.05					--ON-OFF
			big_tree_dead = 1					--CHANCE further increased on bad terrain
			big_tree_circle = 0.015			    --ON-OFF

			pond = 0.05 						--ON-OFF--pond or oasis
			pond_trees = 0						--ON-OFF

			grain_farm = 0					    --ON-OFF
			grain_farm_amount = 0.9			    --CHANCE of otherwise fine tiles NOT being discarded
			big_grain_farm = 0.5				--ON-OFF
			small_grain_farm_max_tiles = 7	    --AMOUNT
			grain_windmill_bonus = 0.2

			mushroom_farm = 0					--ON-OFF
			big_mushroom_farm = 0.15			--ON-OFF
			small_mushroom_farm_max_tiles = math.random(3,5)	--AMOUNT

			kelp_farm = 0						--ON-OFF
			big_kelp_farm = 0.2				    --ON-OFF
			small_kelp_farm_max_tiles = math.random(5,6)	--AMOUNT


			-- buildings --
			lighthouse = 0				    --ON-OFF

			windmill = 0					--ON-OFF

			dwarven_building = 0			--ON-OFF
			dwarven_building_mine = 1		--ON-OFF


			-- scattered around settlement --
			torches = 0 				--ON-OFF--TODO

			fire = 0.2					--ON-OFF
			fire_campfire = 0.2		    --ON-OFF 0 means allways brazier
			fire_burning = 0.85			--CHANCE
			fire_brazier_max = 1		--AMOUNT

			orcish_flags = 0			--ON-OFF
			orcish_flags_amount = 1.3	--AMOUNT +/- 100%

			skulls = 0.04			    --ON-OFF
			skulls_amount = 1.6		    --AMOUNT +/- 100%

			shipwreck = 0.001			--ON-OFF


			-- gear --
			altar = 0				--ON-OFF
			altar_dark = 0		    --CHANCE

			blacksmith = 0.15	    --ON-OFF
			blacksmith_gear = 0.3	--CHANCE

			hunting_gear = 0.15		--ON-OFF

			fishing_gear = 0		--ON-OFF

			storage = 0.02			    --ON-OFF
			storage_barrel = 0.05	--CHANCE
			storage_big = 0.35		--CHANCE


			-- small plants --
			desert_plants = 0.1		--ON-OFF

			flowers = 0			    --ON-OFF

			water_lilies = 0		--ON-OFF


			-- monoliths and stones --
			monoliths = 0.05			--ON-OFF
			monoliths_damaged = 0		--CHANCE --UNUSED
			monoliths_amount = 1.0	    --AMOUNT +/- 100%

			rocks = 0.1					--ON-OFF
			rocks_amount = 1.0		    --AMOUNT +/- 100%


		elseif type == "cave" then


			-- large structures --
			paving = 0.02						--ON-OFF
			paving_type = "cave"				--STRING
			paving_clean = 0					--ON-OFF
			paving_tiles = math.random(2,4)	    --AMOUNT

			town = 0.015 						--ON-OFF--multiple villages close together, reinforeced with paving and castle
			town_size = 3						--VALUE
			town_ruined = false
			town_paving_bonus = 0.1				--VALUE
			town_camp_bonus = 0.6					--VALUE
			town_camp_keep_bonus = 0.01			--VALUE
			town_camp_bonus_tiles = 2			--VALUE
			town_cut_trees_bonus = 0.05			--VALUE
			town_bridge_bonus = 0.15 				--VALUE
			town_fire_bonus = 0.05				--VALUE
			town_fire_bonus_campfire = 0		--VALUE

			camp = 0.1 							--ON-OFF -- little castle (BALANCE THIS ONE), one or multiple outposts
			camp_size = math.random(2,4)		--VALUE
			camp_keep = 0.9						--ON-OFF --some camps still won't have 2+ tiles of camp adjacent generated
			camp_paving_bonus = 0.1				--VALUE
			camp_walls_bonus = 0.1 				--VALUE
			camp_bridge_bonus = 0.15				--VALUE
			camp_fire_bonus = 0.05				--VALUE
			camp_fire_bonus_campfire = 0		--VALUE

			walls = 0.1							--ON-OFF


			-- bridges --
			bridge = 0.15 	--ON-OFF-- over river, can be stone or regular, reinforced with paving

			wharf = 0 		--ON-OFF

			boat = 0		--ON-OFF--TODO docking boat


			-- misc -- (due to hard placement/ working with them later on)
			cut_trees = 0.15				--ON-OFF
			cut_trees_min_range = 0			--VALUE
			cut_trees_outer_ring_width = 2 	--VALUE

			fence = 0						--ON-OFF-- pen, rangery, regular fence --TODO add rangery
			fence_around = 0				--ON-OFF
			fence_around_chance = 0.5 		--CHANCE reduces amount of corners, 1 all valid corners get a fence, 0 means no fence at all
			fence_paddock_count = 1			--AMOUNT


			-- landscapes --
			big_tree = 0.02						--ON-OFF
			big_tree_oak = 0.02					--ON-OFF
			big_tree_dead = 0.1					--CHANCE further increased on bad terrain
			big_tree_circle = 0.0001		    --ON-OFF

			pond = 0.05							--ON-OFF--pond or oasis
			pond_trees = 0.6					--ON-OFF

			grain_farm = 0					    --ON-OFF
			grain_farm_amount = 0.9			    --CHANCE of otherwise fine tiles NOT being discarded
			big_grain_farm = 0.5				--ON-OFF
			small_grain_farm_max_tiles = 7	    --AMOUNT
			grain_windmill_bonus = 0.2

			mushroom_farm = 0.15				--ON-OFF
			big_mushroom_farm = 0.2				--ON-OFF
			small_mushroom_farm_max_tiles = math.random(2,5)	--AMOUNT

			kelp_farm = 0						--ON-OFF
			big_kelp_farm = 0.2				    --ON-OFF
			small_kelp_farm_max_tiles = math.random(5,6)	--AMOUNT


			-- buildings --
			lighthouse = 0				    --ON-OFF

			windmill = 0					--ON-OFF

			dwarven_building = 0.05			--ON-OFF
			dwarven_building_mine = 0.85	--ON-OFF --TODO add damaged factor


			-- scattered around settlement --
			torches = 0 				--ON-OFF--TODO

			fire = 0.04					--ON-OFF
			fire_campfire = 1 		    --ON-OFF 0 means allways brazier
			fire_burning = 0.15			--CHANCE
			fire_brazier_max = 1		--AMOUNT

			orcish_flags = 0.005		--ON-OFF
			orcish_flags_amount = 1		--AMOUNT +/- 100%

			skulls = 0.15				    --ON-OFF
			skulls_amount = 1.5		    --AMOUNT +/- 100%	--TODO

			shipwreck = 0				--ON-OFF


			-- gear --
			altar = 0				--ON-OFF
			altar_dark = 0		    --CHANCE

			blacksmith = 0.04		    --ON-OFF
			blacksmith_gear = 0.0000001--CHANCE

			hunting_gear = 0		--ON-OFF

			fishing_gear = 0		--ON-OFF

			storage = 0.02		    --ON-OFF
			storage_barrel = 1		--CHANCE
			storage_big = 0.05		--CHANCE


			-- small plants --
			desert_plants = 0.01	--ON-OFF

			flowers = 0			    --ON-OFF

			water_lilies = 0		--ON-OFF


			-- monoliths and stones --
			monoliths = 0				--ON-OFF
			monoliths_damaged = 0		--CHANCE --UNUSED
			monoliths_amount = 1.4	    --AMOUNT +/- 100%

			rocks = 0.2					--ON-OFF
			rocks_amount = 1.6		    --AMOUNT +/- 100%


		elseif type == "dwarven" then


			-- large structures --
			paving = 0.3						--ON-OFF
			paving_type = "cave"				--STRING
			paving_clean = 0					--ON-OFF
			paving_tiles = math.random(3,4)	    --AMOUNT

			town = 0.03 						--ON-OFF--multiple villages close together, reinforeced with paving and castle
			town_size = 3						--VALUE
			town_ruined = false
			town_paving_bonus = 0.3				--VALUE
			town_camp_bonus = 0.4				--VALUE
			town_camp_keep_bonus = 0.8			--VALUE
			town_camp_bonus_tiles = 1			--VALUE
			town_cut_trees_bonus = 0.049		--VALUE
			town_bridge_bonus = 0.3				--VALUE
			town_fire_bonus = 0.25				--VALUE
			town_fire_bonus_campfire = 0		--VALUE

			camp = 0.07							--ON-OFF -- little castle (BALANCE THIS ONE), one or multiple outposts
			camp_size = math.random(2,3)		--VALUE
			camp_keep = 0.1						--ON-OFF --some camps still won't have 2+ tiles of camp adjacent generated
			camp_paving_bonus = 0.3				--VALUE
			camp_walls_bonus = 0 				--VALUE
			camp_bridge_bonus = 0.3				--VALUE
			camp_fire_bonus = 0.4				--VALUE
			camp_fire_bonus_campfire = 0		--VALUE

			walls = 0.1							--ON-OFF


			-- bridges --
			bridge = 0.25 		--ON-OFF-- over river, can be stone or regular, reinforced with paving

			wharf = 0 		--ON-OFF

			boat = 0		--ON-OFF--TODO docking boat


			-- misc -- (due to hard placement/ working with them later on)
			cut_trees = 0.95				--ON-OFF
			cut_trees_min_range = 1			--VALUE
			cut_trees_outer_ring_width = 1 	--VALUE

			fence = 0						--ON-OFF-- pen, rangery, regular fence --TODO add rangery
			fence_around = 0				--ON-OFF
			fence_around_chance = 0.5 		--CHANCE reduces amount of corners, 1 all valid corners get a fence, 0 means no fence at all
			fence_paddock_count = 1			--AMOUNT


			-- landscapes --
			big_tree = 0.03						--ON-OFF
			big_tree_oak = 1					--ON-OFF
			big_tree_dead = 0.05				--CHANCE further increased on bad terrain
			big_tree_circle = 0.0001		    --ON-OFF

			pond = 0 							--ON-OFF--pond or oasis
			pond_trees = 0.5					--ON-OFF

			grain_farm = 0					    --ON-OFF
			grain_farm_amount = 0.9			    --CHANCE of otherwise fine tiles NOT being discarded
			big_grain_farm = 0.5				--ON-OFF
			small_grain_farm_max_tiles = 7	    --AMOUNT
			grain_windmill_bonus = 0.2

			mushroom_farm = 0					--ON-OFF
			big_mushroom_farm = 0.15			--ON-OFF
			small_mushroom_farm_max_tiles = math.random(3,5)--AMOUNT

			kelp_farm = 0						--ON-OFF
			big_kelp_farm = 0.2				    --ON-OFF
			small_kelp_farm_max_tiles = math.random(5,6)	--AMOUNT


			-- buildings --
			lighthouse = 0.05			    --ON-OFF

			windmill = 0.15					--ON-OFF

			dwarven_building = 0.2			--ON-OFF
			dwarven_building_mine = 0.75	--ON-OFF


			-- scattered around settlement --
			torches = 0.25 				--ON-OFF--TODO

			fire = 0.05					--ON-OFF
			fire_campfire = 0 		    --ON-OFF 0 means allways brazier
			fire_burning = 0.55			--CHANCE
			fire_brazier_max = 1		--AMOUNT

			orcish_flags = 0			--ON-OFF
			orcish_flags_amount = 1.3	--AMOUNT +/- 100%

			skulls = 0				    --ON-OFF
			skulls_amount = 1.6		    --AMOUNT +/- 100%

			shipwreck = 0				--ON-OFF


			-- gear --
			altar = 0				--ON-OFF
			altar_dark = 0		    --CHANCE

			blacksmith = 0.2	    --ON-OFF
			blacksmith_gear = 0.15	--CHANCE

			hunting_gear = 0		--ON-OFF

			fishing_gear = 0.00001	--ON-OFF

			storage = 0.15		    --ON-OFF
			storage_barrel = 0.85	--CHANCE
			storage_big = 0.4		--CHANCE


			-- small plants --
			desert_plants = 0		--ON-OFF

			flowers = 0			    --ON-OFF

			water_lilies = 0		--ON-OFF


			-- monoliths and stones --
			monoliths = 0.07			--ON-OFF
			monoliths_damaged = 0		--CHANCE --UNUSED
			monoliths_amount = 1.45	    --AMOUNT +/- 100%

			rocks = 0					--ON-OFF
			rocks_amount = 1.4		    --AMOUNT +/- 100%


		elseif type == "hut" then


			-- large structures --
			paving = 0.05						--ON-OFF
			paving_type = "dirt"				--STRING
			paving_clean = 0					--ON-OFF
			paving_tiles = math.random(2,4)	    --AMOUNT

			town = 0.02 						--ON-OFF--multiple villages close together, reinforeced with paving and castle
			town_size = 3						--VALUE
			town_ruined = false
			town_paving_bonus = 0.2				--VALUE
			town_camp_bonus = 0.1				--VALUE
			town_camp_keep_bonus = 0.1			--VALUE
			town_camp_bonus_tiles = 1			--VALUE
			town_cut_trees_bonus = 0.6			--VALUE
			town_bridge_bonus = 0.2 			--VALUE
			town_fire_bonus = 0.1				--VALUE
			town_fire_bonus_campfire = -0.1		--VALUE

			camp = 0.04							--ON-OFF -- little castle (BALANCE THIS ONE), one or multiple outposts
			camp_size = math.random(1,2)		--VALUE
			camp_keep = 0.15					--ON-OFF --some camps still won't have 2+ tiles of camp adjacent generated
			camp_paving_bonus = 0.1				--VALUE
			camp_walls_bonus = 0.0001			--VALUE
			camp_bridge_bonus = 0.05			--VALUE
			camp_fire_bonus = 0.1				--VALUE
			camp_fire_bonus_campfire = -0.1		--VALUE

			walls = 0.005						--ON-OFF


			-- bridges --
			bridge = 0.02	--ON-OFF-- over river, can be stone or regular, reinforced with paving

			wharf = 0.1		--ON-OFF

			boat = 0		--ON-OFF--TODO docking boat


			-- misc -- (due to hard placement/ working with them later on)
			cut_trees = 0.35				--ON-OFF
			cut_trees_min_range = 0			--VALUE
			cut_trees_outer_ring_width = 1 	--VALUE

			fence = 0.15					--ON-OFF-- pen, rangery, regular fence --TODO add rangery
			fence_around = 0.25				--ON-OFF
			fence_around_chance = 0.4 		--CHANCE reduces amount of corners, 1 all valid corners get a fence, 0 means no fence at all
			fence_paddock_count = 1			--AMOUNT


			-- landscapes --
			big_tree = 0.0001					--ON-OFF
			big_tree_oak = 0					--ON-OFF
			big_tree_dead = 0.05				--CHANCE further increased on bad terrain
			big_tree_circle = 0				    --ON-OFF

			pond = 0.15							--ON-OFF--pond or oasis
			pond_trees = 0.75					--ON-OFF

			grain_farm = 0.15					--ON-OFF
			grain_farm_amount = 0.3			    --CHANCE of otherwise fine tiles NOT being discarded
			big_grain_farm = 0					--ON-OFF
			small_grain_farm_max_tiles = math.random(3,4)  --AMOUNT
			grain_windmill_bonus = 0.1

			mushroom_farm = 0.03				--ON-OFF
			big_mushroom_farm = 0				--ON-OFF
			small_mushroom_farm_max_tiles = math.random(1,2)	--AMOUNT

			kelp_farm = 0						--ON-OFF
			big_kelp_farm = 0.2				    --ON-OFF
			small_kelp_farm_max_tiles = math.random(5,6)	--AMOUNT


			-- buildings --
			lighthouse = 0				    --ON-OFF

			windmill = 0.0005				--ON-OFF

			dwarven_building = 0.1			--ON-OFF
			dwarven_building_mine = 1		--ON-OFF


			-- scattered around settlement --
			torches = 0 				--ON-OFF--TODO

			fire = 0.15					--ON-OFF
			fire_campfire = 0.95	    --ON-OFF 0 means allways brazier
			fire_burning = 0.15			--CHANCE
			fire_brazier_max = 1		--AMOUNT

			orcish_flags = 0			--ON-OFF
			orcish_flags_amount = 1.3	--AMOUNT +/- 100%

			skulls = 0				    --ON-OFF
			skulls_amount = 1.6		    --AMOUNT +/- 100%

			shipwreck = 0				--ON-OFF


			-- gear --
			altar = 0				--ON-OFF
			altar_dark = 0		    --CHANCE

			blacksmith = 0.01	    --ON-OFF
			blacksmith_gear = 0		--CHANCE

			hunting_gear = 0.03		--ON-OFF

			fishing_gear = 0.2		--ON-OFF

			storage = 0.03		    --ON-OFF
			storage_barrel = 1		--CHANCE
			storage_big = 0			--CHANCE


			-- small plants --
			desert_plants = 0.01	--ON-OFF

			flowers = 0			    --ON-OFF

			water_lilies = 0		--ON-OFF


			-- monoliths and stones --
			monoliths = 0				--ON-OFF
			monoliths_damaged = 0		--CHANCE --UNUSED
			monoliths_amount = 1.4	    --AMOUNT +/- 100%

			rocks = 0					--ON-OFF
			rocks_amount = 1.4		    --AMOUNT +/- 100%


		elseif type == "cabin" then --TODO add piles of wood


			-- large structures --
			paving = 0							--ON-OFF
			paving_type = "dirt"				--STRING
			paving_clean = 0					--ON-OFF
			paving_tiles = math.random(2,5)	    --AMOUNT

			town = 0.005 						--ON-OFF--multiple villages close together, reinforeced with paving and castle
			town_size = 3						--VALUE
			town_ruined = false				    --ON-OFF --This is not to ruin villages without the art for it ,:)
			town_paving_bonus = 0.4				--VALUE
			town_camp_bonus = 0.3					--VALUE
			town_camp_keep_bonus = 0.3			--VALUE
			town_camp_bonus_tiles = 2			--VALUE
			town_cut_trees_bonus = 0.1			--VALUE
			town_bridge_bonus = 0.05 			--VALUE
			town_fire_bonus = 0.2					--VALUE
			town_fire_bonus_campfire = 0		--VALUE

			camp = 0 							--ON-OFF -- little castle (BALANCE THIS ONE), one or multiple outposts
			camp_size = math.random(1,2)		--VALUE
			camp_keep = 0						--ON-OFF --some camps still won't have 2+ tiles of camp adjacent generated
			camp_paving_bonus = 0				--VALUE
			camp_walls_bonus = 0 				--VALUE
			camp_bridge_bonus = 0				--VALUE
			camp_fire_bonus = 0					--VALUE
			camp_fire_bonus_campfire = 0		--VALUE

			walls = 0.001						--ON-OFF


			-- bridges --
			bridge = 0.005 	--ON-OFF-- over river, can be stone or regular, reinforced with paving

			wharf = 0.000001--ON-OFF

			boat = 0		--ON-OFF--TODO docking boat


			-- misc -- (due to hard placement/ working with them later on)
			cut_trees = 0.8				--ON-OFF
			cut_trees_min_range = 0			--VALUE
			cut_trees_outer_ring_width = math.random(2,3) --VALUE

			fence = 0.3						--ON-OFF-- pen, rangery, regular fence --TODO add rangery
			fence_around = 1				--ON-OFF
			fence_around_chance = 0.75 		--CHANCE reduces amount of corners, 1 all valid corners get a fence, 0 means no fence at all
			fence_paddock_count = 1			--AMOUNT


			-- landscapes --
			big_tree = 0						--ON-OFF
			big_tree_oak = 0					--ON-OFF
			big_tree_dead = 0.05				--CHANCE further increased on bad terrain
			big_tree_circle = 0				    --ON-OFF

			pond = 0.001 						--ON-OFF--pond or oasis
			pond_trees = 0.2					--ON-OFF

			grain_farm = 0					    --ON-OFF
			grain_farm_amount = 0.9			    --CHANCE of otherwise fine tiles NOT being discarded
			big_grain_farm = 0.5				--ON-OFF
			small_grain_farm_max_tiles = 7	    --AMOUNT
			grain_windmill_bonus = 0.2

			mushroom_farm = 0					--ON-OFF
			big_mushroom_farm = 0.15			--ON-OFF
			small_mushroom_farm_max_tiles = math.random(3,5)	--AMOUNT

			kelp_farm = 0						--ON-OFF
			big_kelp_farm = 0.2				    --ON-OFF
			small_kelp_farm_max_tiles = math.random(5,6)	--AMOUNT


			-- buildings --
			lighthouse = 0				    --ON-OFF

			windmill = 0.25					--ON-OFF

			dwarven_building = 0			--ON-OFF
			dwarven_building_mine = 1		--ON-OFF


			-- scattered around settlement --
			torches = 0 				--ON-OFF--TODO

			fire = 0.4					--ON-OFF
			fire_campfire = 1 		    --ON-OFF 0 means allways brazier
			fire_burning = 0.85			--CHANCE
			fire_brazier_max = 1		--AMOUNT

			orcish_flags = 0			--ON-OFF
			orcish_flags_amount = 1.3	--AMOUNT +/- 100%

			skulls = 0				    --ON-OFF
			skulls_amount = 1.6		    --AMOUNT +/- 100%

			shipwreck = 0				--ON-OFF


			-- gear --
			altar = 0				--ON-OFF
			altar_dark = 0		    --CHANCE

			blacksmith = 0.005	    --ON-OFF
			blacksmith_gear = 0		--CHANCE

			hunting_gear = 0.15		--ON-OFF

			fishing_gear = 0.05		--ON-OFF

			storage = 0.01		    --ON-OFF
			storage_barrel = 0.8	--CHANCE
			storage_big = 0.25		--CHANCE


			-- small plants --
			desert_plants = 0		--ON-OFF

			flowers = 0.1			    --ON-OFF

			water_lilies = 0		--ON-OFF


			-- monoliths and stones --
			monoliths = 0				--ON-OFF
			monoliths_damaged = 0		--CHANCE --UNUSED
			monoliths_amount = 1.4	    --AMOUNT +/- 100%

			rocks = 0					--ON-OFF
			rocks_amount = 1.4		    --AMOUNT +/- 100%


		elseif type == "igloo" then --TODO currently unused


			-- large structures --
			paving = 0.1						--ON-OFF
			paving_type = "dirt"				--STRING
			paving_clean = 0					--ON-OFF
			paving_tiles = math.random(3,5)	    --AMOUNT

			town = 0.02 						--ON-OFF--multiple villages close together, reinforeced with paving and castle
			town_size = 3						--VALUE
			town_ruined = ruined or damaged	    --ON-OFF --This is not to ruin villages without the art for it ,:)
			town_paving_bonus = 0				--VALUE
			town_camp_bonus = 0					--VALUE
			town_camp_keep_bonus = 0			--VALUE
			town_camp_bonus_tiles = 0			--VALUE
			town_cut_trees_bonus = 0			--VALUE
			town_bridge_bonus = 0 				--VALUE
			town_fire_bonus = 0					--VALUE
			town_fire_bonus_campfire = 0		--VALUE

			camp = 0 							--ON-OFF -- little castle (BALANCE THIS ONE), one or multiple outposts
			camp_size = math.random(1,3)		--VALUE
			camp_keep = 0.25					--ON-OFF --some camps still won't have 2+ tiles of camp adjacent generated
			camp_paving_bonus = 0				--VALUE
			camp_walls_bonus = 0 				--VALUE
			camp_bridge_bonus = 0				--VALUE
			camp_fire_bonus = 0					--VALUE
			camp_fire_bonus_campfire = 0		--VALUE

			walls = 0.02						--ON-OFF


			-- bridges --
			bridge = 0 		--ON-OFF-- over river, can be stone or regular, reinforced with paving

			wharf = 0 		--ON-OFF

			boat = 0		--ON-OFF--TODO docking boat


			-- misc -- (due to hard placement/ working with them later on)
			cut_trees = 0.5					--ON-OFF
			cut_trees_min_range = 1			--VALUE
			cut_trees_outer_ring_width = 1 	--VALUE

			fence = 0						--ON-OFF-- pen, rangery, regular fence --TODO add rangery
			fence_around = 0				--ON-OFF
			fence_around_chance = 0.5 		--CHANCE reduces amount of corners, 1 all valid corners get a fence, 0 means no fence at all
			fence_paddock_count = 1			--AMOUNT


			-- landscapes --
			big_tree = 0						--ON-OFF
			big_tree_oak = 0					--ON-OFF
			big_tree_dead = 0.05				--CHANCE further increased on bad terrain
			big_tree_circle = 0				    --ON-OFF

			pond = 0 							--ON-OFF--pond or oasis
			pond_trees = 0.5					--ON-OFF

			grain_farm = 0					    --ON-OFF
			grain_farm_amount = 0.9			    --CHANCE of otherwise fine tiles NOT being discarded
			big_grain_farm = 0.5				--ON-OFF
			small_grain_farm_max_tiles = 7	    --AMOUNT
			grain_windmill_bonus = 0.2

			mushroom_farm = 0					--ON-OFF
			big_mushroom_farm = 0.15			--ON-OFF
			small_mushroom_farm_max_tiles = math.random(3,5)	--AMOUNT

			kelp_farm = 0						--ON-OFF
			big_kelp_farm = 0.2				    --ON-OFF
			small_kelp_farm_max_tiles = math.random(5,6)	--AMOUNT


			-- buildings --
			lighthouse = 0				    --ON-OFF

			windmill = 0					--ON-OFF

			dwarven_building = 0			--ON-OFF
			dwarven_building_mine = 1		--ON-OFF


			-- scattered around settlement --
			torches = 0 				--ON-OFF--TODO

			fire = 0					--ON-OFF
			fire_campfire = 0 		    --ON-OFF 0 means allways brazier
			fire_burning = 0			--CHANCE
			fire_brazier_max = 1		--AMOUNT

			orcish_flags = 0			--ON-OFF
			orcish_flags_amount = 1.3	--AMOUNT +/- 100%

			skulls = 0				    --ON-OFF
			skulls_amount = 1.6		    --AMOUNT +/- 100%

			shipwreck = 0				--ON-OFF


			-- gear --
			altar = 0				--ON-OFF
			altar_dark = 0		    --CHANCE

			blacksmith = 0		    --ON-OFF
			blacksmith_gear = 0.2	--CHANCE

			hunting_gear = 0		--ON-OFF

			fishing_gear = 0		--ON-OFF

			storage = 0			    --ON-OFF
			storage_barrel = 0.5	--CHANCE
			storage_big = 0.2		--CHANCE


			-- small plants --
			desert_plants = 0		--ON-OFF

			flowers = 0			    --ON-OFF

			water_lilies = 0		--ON-OFF


			-- monoliths and stones --
			monoliths = 0				--ON-OFF
			monoliths_damaged = 0		--CHANCE --UNUSED
			monoliths_amount = 1.4	    --AMOUNT +/- 100%

			rocks = 0					--ON-OFF
			rocks_amount = 1.4		    --AMOUNT +/- 100%


		elseif type == "swamp" then


			-- large structures --
			paving = 0.2						--ON-OFF
			paving_type = "dirt"				--STRING
			paving_clean = 0					--ON-OFF
			paving_tiles = math.random(2,4)	    --AMOUNT

			town = 0.02 						--ON-OFF--multiple villages close together, reinforeced with paving and castle
			town_size = 3						--VALUE
			town_ruined = false
			town_paving_bonus = 0.5				--VALUE
			town_camp_bonus = 0.25					--VALUE
			town_camp_keep_bonus = 0.2			--VALUE
			town_camp_bonus_tiles = 1			--VALUE
			town_cut_trees_bonus = 0.4			--VALUE
			town_bridge_bonus = 0.2 			--VALUE
			town_fire_bonus = 0.1				--VALUE
			town_fire_bonus_campfire = -0.05	--VALUE

			camp = 0.15							--ON-OFF -- little castle (BALANCE THIS ONE), one or multiple outposts
			camp_size = math.random(2,3)		--VALUE
			camp_keep = 0.6						--ON-OFF --some camps still won't have 2+ tiles of camp adjacent generated
			camp_paving_bonus = 0.0001			--VALUE
			camp_walls_bonus = 0.1 				--VALUE
			camp_bridge_bonus = 0.05			--VALUE
			camp_fire_bonus = 0.2				--VALUE
			camp_fire_bonus_campfire = -0.05	--VALUE

			walls = 0.05						--ON-OFF


			-- bridges --
			bridge = 0.1 	--ON-OFF-- over river, can be stone or regular, reinforced with paving

			wharf = 0.3		--ON-OFF

			boat = 0.2		--ON-OFF--TODO docking boat


			-- misc -- (due to hard placement/ working with them later on)
			cut_trees = 0.15				--ON-OFF
			cut_trees_min_range = math.random(0,1)--VALUE
			cut_trees_outer_ring_width =  1	--VALUE

			fence = 0.1						--ON-OFF-- pen, rangery, regular fence --TODO add rangery
			fence_around = 0.8				--ON-OFF
			fence_around_chance = 0.55 		--CHANCE reduces amount of corners, 1 all valid corners get a fence, 0 means no fence at all
			fence_paddock_count = 1			--AMOUNT


			-- landscapes --
			big_tree = 0.04						--ON-OFF
			big_tree_oak = 0					--ON-OFF
			big_tree_dead = 0.05				--CHANCE further increased on bad terrain
			big_tree_circle = 0.05				    --ON-OFF

			pond = 0.5 							--ON-OFF--pond or oasis
			pond_trees = 0.3					--ON-OFF

			grain_farm = 0.1				    --ON-OFF
			grain_farm_amount = 0.7			    --CHANCE of otherwise fine tiles NOT being discarded
			big_grain_farm = 0				--ON-OFF
			small_grain_farm_max_tiles = 4	    --AMOUNT
			grain_windmill_bonus = 0.1

			mushroom_farm = 0.1					--ON-OFF
			big_mushroom_farm = 0				--ON-OFF
			small_mushroom_farm_max_tiles = math.random(1,3)	--AMOUNT

			kelp_farm = 0.05					--ON-OFF
			big_kelp_farm = 0				    --ON-OFF
			small_kelp_farm_max_tiles = math.random(1,3)	--AMOUNT


			-- buildings --
			lighthouse = 0				    --ON-OFF

			windmill = 0.1					--ON-OFF

			dwarven_building = 0			--ON-OFF
			dwarven_building_mine = 1		--ON-OFF


			-- scattered around settlement --
			torches = 0 				--ON-OFF--TODO

			fire = 0.02					--ON-OFF
			fire_campfire = 1 		    --ON-OFF 0 means allways brazier
			fire_burning = 0.2			--CHANCE
			fire_brazier_max = 1		--AMOUNT

			orcish_flags = 0			--ON-OFF
			orcish_flags_amount = 1.3	--AMOUNT +/- 100%

			skulls = 0.05				    --ON-OFF
			skulls_amount = 0.95	    --AMOUNT +/- 100%

			shipwreck = 0				--ON-OFF


			-- gear --
			altar = 0.08			--ON-OFF
			altar_dark = 1		    --CHANCE

			blacksmith = 0		    --ON-OFF
			blacksmith_gear = 0.2	--CHANCE

			hunting_gear = 0		--ON-OFF

			fishing_gear = 0.2		--ON-OFF

			storage = 0			    --ON-OFF
			storage_barrel = 0.5	--CHANCE
			storage_big = 0.2		--CHANCE


			-- small plants --
			desert_plants = 0.1		--ON-OFF

			flowers = 0.051			    --ON-OFF

			water_lilies = 0.2		--ON-OFF


			-- monoliths and stones --
			monoliths = 0				--ON-OFF
			monoliths_damaged = 0		--CHANCE --UNUSED
			monoliths_amount = 1.4	    --AMOUNT +/- 100%

			rocks = 0					--ON-OFF
			rocks_amount = 1.4		    --AMOUNT +/- 100%


		elseif type == "merfolk" then

			-- large structures --
			paving = 0							--ON-OFF
			paving_type = "dirt"				--STRING
			paving_clean = 0					--ON-OFF
			paving_tiles = math.random(3,5)	    --AMOUNT

			town = 0.04 						--ON-OFF--multiple villages close together, reinforeced with paving and castle
			town_size = 3						--VALUE
			town_paving_bonus = 0				--VALUE
			town_camp_bonus = 0.35				--VALUE
			town_camp_keep_bonus = 0.4			--VALUE
			town_camp_bonus_tiles = 1			--VALUE
			town_cut_trees_bonus = 0			--VALUE
			town_bridge_bonus = 0 				--VALUE
			town_fire_bonus = 0					--VALUE
			town_fire_bonus_campfire = 0		--VALUE

			camp = 0.1 							--ON-OFF -- little castle (BALANCE THIS ONE), one or multiple outposts
			camp_size = math.random(1,3)		--VALUE
			camp_keep = 0.5						--ON-OFF --some camps still won't have 2+ tiles of camp adjacent generated
			camp_paving_bonus = 0				--VALUE
			camp_walls_bonus = 0.03				--VALUE
			camp_bridge_bonus = 0				--VALUE
			camp_fire_bonus = 0					--VALUE
			camp_fire_bonus_campfire = 0		--VALUE

			walls = 0.04						--ON-OFF


			-- bridges --
			bridge = 0 		--ON-OFF-- over river, can be stone or regular, reinforced with paving

			wharf = 0.0001	--ON-OFF

			boat = 0		--ON-OFF--TODO docking boat


			-- misc -- (due to hard placement/ working with them later on)
			cut_trees = 0					--ON-OFF
			cut_trees_min_range = 1			--VALUE
			cut_trees_outer_ring_width = 1 	--VALUE

			fence = 0						--ON-OFF-- pen, rangery, regular fence --TODO add rangery
			fence_around = 0				--ON-OFF
			fence_around_chance = 0.5 		--CHANCE reduces amount of corners, 1 all valid corners get a fence, 0 means no fence at all
			fence_paddock_count = 1			--AMOUNT


			-- landscapes --
			big_tree = 0						--ON-OFF
			big_tree_oak = 0					--ON-OFF
			big_tree_dead = 0.05				--CHANCE further increased on bad terrain
			big_tree_circle = 0				    --ON-OFF

			pond = 0 							--ON-OFF--pond or oasis
			pond_trees = 0.5					--ON-OFF

			grain_farm = 0					    --ON-OFF
			grain_farm_amount = 0.9			    --CHANCE of otherwise fine tiles NOT being discarded
			big_grain_farm = 0.5				--ON-OFF
			small_grain_farm_max_tiles = 7	    --AMOUNT
			grain_windmill_bonus = 0.2

			mushroom_farm = 0					--ON-OFF
			big_mushroom_farm = 0.15			--ON-OFF
			small_mushroom_farm_max_tiles = math.random(3,5)	--AMOUNT

			kelp_farm = 0.25					--ON-OFF
			big_kelp_farm = 0.2				    --ON-OFF
			small_kelp_farm_max_tiles = math.random(5,6)	--AMOUNT


			-- buildings --
			lighthouse = 0				    --ON-OFF

			windmill = 0					--ON-OFF

			dwarven_building = 0			--ON-OFF
			dwarven_building_mine = 1		--ON-OFF


			-- scattered around settlement --
			torches = 0 				--ON-OFF--TODO

			fire = 0					--ON-OFF
			fire_campfire = 0 		    --ON-OFF 0 means allways brazier
			fire_burning = 0			--CHANCE
			fire_brazier_max = 1		--AMOUNT

			orcish_flags = 0			--ON-OFF
			orcish_flags_amount = 1.3	--AMOUNT +/- 100%

			skulls = 0.03			    --ON-OFF
			skulls_amount = 1		    --AMOUNT +/- 100%

			shipwreck = 0.2				--ON-OFF


			-- gear --
			altar = 0				--ON-OFF
			altar_dark = 0		    --CHANCE

			blacksmith = 0		    --ON-OFF
			blacksmith_gear = 0.2	--CHANCE

			hunting_gear = 0		--ON-OFF

			fishing_gear = 0.001	--ON-OFF

			storage = 0.05		    --ON-OFF
			storage_barrel = 0.05	--CHANCE
			storage_big = 0.15		--CHANCE


			-- small plants --
			desert_plants = 0		--ON-OFF

			flowers = 0			    --ON-OFF

			water_lilies = 0.13		--ON-OFF


			-- monoliths and stones --
			monoliths = 0				--ON-OFF
			monoliths_damaged = 0		--CHANCE --UNUSED
			monoliths_amount = 1.4	    --AMOUNT +/- 100%

			rocks = 0					--ON-OFF
			rocks_amount = 1.4		    --AMOUNT +/- 100%


		end

		local desert = tile_map[iindex(i, "soil_moisture")] < level_moisture_desert_max
		local dry = tile_map[iindex(i, "soil_moisture")] < level_moisture_dry_dirt_max --desert is also dry
		local dry_grass = tile_map[iindex(i, "soil_moisture")] < level_moisture_dry_grass_max

		if desert then
			big_tree_dead = big_tree_dead * 10
		elseif dry then
			big_tree_dead = big_tree_dead * 5
		elseif dry_grass then
			big_tree_dead = big_tree_dead * 2
		end


		paving_clean = paving_clean > math.random()

		town = town > math.random() --TODO make towns only when in good terrain around
		if town then
			if max_town_size and max_town_size > town_size then
				town_size = max_town_size
			end
			paving = paving + town_paving_bonus
			paving_tiles = paving_tiles + math.random(0,2)
			cut_trees = cut_trees + town_cut_trees_bonus
			fence = fence * (1-fence_around)			--so paddock/ other fence chaces are still same
			fence_around = 0							--no fences around in towns
			camp = camp + town_camp_bonus
			camp_size = camp_size + town_camp_bonus_tiles
			camp_keep = camp_keep + town_camp_keep_bonus
			walls = walls + 0.05
			lighthouse = lighthouse * 1.5
			wharf = wharf * 1.5
			fire = fire + town_fire_bonus
			fire_campfire = fire_campfire + town_fire_bonus_campfire
			fire_burning = fire_burning * 1.3
			fire_brazier_max = fire_brazier_max + math.random(0,1)
			bridge = bridge + town_bridge_bonus
		end

		camp = camp > math.random()
		camp_keep = camp_keep > math.random()

		if camp then
			paving = paving + camp_paving_bonus
			walls = walls + camp_walls_bonus
			bridge = bridge + camp_bridge_bonus
			fire = fire + camp_fire_bonus
			fire_campfire = fire_campfire + camp_fire_bonus_campfire
			fire_burning = fire_burning * 1.3
		end

		paving = paving > math.random() and not itile_tag_has_any(i, "water","swamp","ice","mountain","hill")
		bridge = bridge > math.random()
		wharf = wharf > math.random()

		if damaged then
			rubble = rubble + 0.2
			remains = remains + 0.1
		end
		if ruined then
			rubble = rubble + 0.3
			remains = remains + 0.15
		end
		if damaged or ruined then
			fire_burning = 0
		end

		rubble = rubble > math.random()
		remains = remains > math.random()

		big_tree_oak = big_tree_oak > math.random()
		big_tree_circle = big_tree_circle > math.random()

		grain_farm = grain_farm > math.random()

		big_grain_farm = big_grain_farm > math.random()
		big_mushroom_farm = big_mushroom_farm > math.random()
		big_kelp_farm = big_kelp_farm > math.random()

		dwarven_building_mine = dwarven_building_mine > math.random()

		if grain_farm then
			windmill = windmill + grain_windmill_bonus
		end

		local adjacent_tiles = iget_ring(i,1,1)
		local free_adjacent_tiles = TileSet:new(0)
		for unused,i in ipairs(adjacent_tiles) do
			if not itile_tag_has_any(i,"manmade","block_change") then
				free_adjacent_tiles:add(i)
			end
		end

		if paving then
			print("paving "..(i-1)%32 ..", "..(i-1)//32)
			pave_tile(i,paving_type,damaged,paving_clean)

			local seen = {[i] = true}
			local candidates = TileSet:new_from_table({i})
			for iter = 1, paving_tiles do
				local i2 = candidates:get_random()
				candidates:remove(i2)
				if i2 == nil then break end
				if not itile_tag_has_any(i2,"village") then
					tile_map[iindex(i2,"item")] = ""
					tile_map[iindex(i2,"overlay")] = ""
				end
				pave_tile(i2,paving_type,damaged,paving_clean)
				for unused,i3 in ipairs(iget_ring(i2,1,1)) do
					if not seen[i3] then
						seen[i3] = true
						if not itile_tag_has_any(i3, "manmade","water","swamp","ice","mountain","hill") and ihex_distance(i,i3) < 3 then
							candidates:add(i3)
						end
					end
				end
			end
		end

		if town then
			local ring = iget_ring(i,1,2)
			for iter = 1, town_size do
				local i2 = place_village_by_type(ring,type,damaged,town_ruined,false,0.5)
				if i2 then
					if paving and not itile_tag_has_any(i, "water","swamp","ice","mountain","hill") then
						pave_tile(i2,paving_type,damaged,paving_clean)
					end
				else
					break
				end
			end
		end

		if camp then
			local castle_condition
			if camp_type == "Aquatic_Encampment" or camp_type == "Aquatic_Castle" then -- We don't use aquatic castle yet, if we'd use, not sure whether we want to place them even into swamps
				castle_condition = function(i) return itile_tag_has_any(i,"water","swamp","ice") end
			elseif camp_type == "Sunken_Human" then
				castle_condition = function(i) return itile_tag_has_any(i,"flatland","hill","water","swamp","ice") and tile_map[iindex(i,"water_height")] < level_water_deep_min end
			else
				castle_condition = function(i) return itile_tag_has_any(i,"flatland","hill") end
			end
			local castle_tiles = {}
			local c = 0
			for unused,i2 in ipairs(shuffle_array(iget_ring(i,1,3))) do
				local d = ihex_distance(i,i2)
				if ((d == 1 and math.random() < 0.1) or (d == 2 and math.random() < 0.5) or (d == 3 and math.random() < 0.066))
				and castle_condition(i2) and ((itile_tag_has_any(i2,"paving") and not itile_tag_has_any(i2,"item","overlay","block_change","camp_adjacent")) or not itile_tag_has_any(i2,"manmade","block_change","camp_adjacent")) then
					if c == camp_size then
						goto finished
					end
					tile_map[iindex(i2,"terrain")] = camp_tile(i2,camp_type,false,math.random() < 0.1 or damaged)
					tile_map[iindex(i2,"item")] = ""
					tile_map[iindex(i2,"overlay")] = ""
					iupdate_tile_tags(i2)
					table.insert(castle_tiles,i2)
					c = c + 1
				end
			end
			::finished::
			for unused, i2 in ipairs(castle_tiles) do
				for unused, i3 in ipairs(iget_ring(i2,1,1)) do
					iset_tile_tag(i3,"camp_adjacent",true)
					if camp_keep and itile_tag_has_any(i3,"castle") then
						tile_map[iindex(i2,"terrain")] = camp_tile(i2,camp_type,true,math.random() < 0.1 or damaged)
						iupdate_tile_tags(i2)
						camp_keep = false
					end
				end
			end
		end

		if walls > math.random() and not itile_tag_has_any(i,"camp_adjacent") then
			tile_map[iindex(i,"terrain")] = camp_tile(i,camp_type,false,damaged)
			iupdate_tile_tags(i)
			for unused, i2 in ipairs(iget_ring(i,0,1)) do
				iset_tile_tag(i2,"camp_adjacent",true)
			end
		end

		if bridge then --TODO join two tiles for roads, when creates abridge from nowhere to nowhere, we should conect it to the village at least
			for unused,i2 in ipairs(shuffle_array(iget_ring(i,1,2))) do --iterte bridge starting points
				if itile_tag_has_any(i2,"flatland","hill","camp") then
					for unused, i3 in ipairs(shuffle_array(iget_ring(i2,1,1))) do
						if itile_tag_has_any(i3,"water","swamp","ice") and not itile_tag_has_any(i3,"manmade","block_change") then
							local i4 = get_next_tile_in_line(i2,i3)
							if i4 and itile_tag_has_any(i4,"flatland","hill","camp") then
								place_bridge(i3,get_dir(i2,i3),bridge_type,math.random() < 0.1 or damaged,true)
								if paving then
									if not itile_tag_has_any(i2, "manmade","water","swamp","ice","mountain","hill") then
										tile_map[iindex(i2,"item")] = ""
										tile_map[iindex(i2,"overlay")] = ""
										pave_tile(i2,paving_type,damaged,paving_clean)
									end
									if not itile_tag_has_any(i4, "manmade","water","swamp","ice","mountain","hill") then
										tile_map[iindex(i4,"item")] = ""
										tile_map[iindex(i4,"overlay")] = ""
										pave_tile(i4,paving_type,damaged,paving_clean)
									end
								end
								wharf = false-- don't place wharf if we have bridge
								goto finished
							end
						end
					end
				end
			end
			::finished::
		end

		if wharf then --TODO these tile sould be excluded from the road generation (it's wharf not a bridge afterall)
			local wharf_type = math.random() < 0.5 and "plank" or "wood"
			for unused,i2 in ipairs(shuffle_array(iget_ring(i,1,1))) do --iterte bridge starting points
				if itile_tag_has_any(i2,"water","swamp","ice") and not itile_tag_has_any(i2,"manmade","block_change") then
					local i3 = get_next_tile_in_line(i,i2)
					if i3 and itile_tag_has_any(i3,"water","swamp","ice") and not itile_tag_has_any(i3,"manmade","block_change") then
						place_bridge(i2,get_dir(i,i2),wharf_type,math.random() < 0.1 or damaged,true)
						iset_tile_tag(i3,"block_change",true)--TODO works right, just reminder that this might be little unexpected use
															--When the warf would be removed, the blocker should be lifted too
						goto finished
					end
				end
			end
			::finished::
		end

		if boat > math.random() then --TODO

		end

		if cut_trees > math.random() then
			for unused, i2 in pairs(iget_ring(i, 1, cut_trees_min_range)) do
				if not itile_tag_has_any(i2, "manmade") and itile_tag_has_any(i2, "forest") then
					tile_map[iindex(i2, "overlay")] = ""
					place_tree_stumps(i2)
				end
			end
			for unused, i2 in pairs(iget_ring(i, cut_trees_min_range + 1, cut_trees_min_range + cut_trees_outer_ring_width)) do
				if math.random() < 0.5 and not itile_tag_has_any(i2, "manmade") and itile_tag_has_any(i2, "forest") then
					tile_map[iindex(i2, "overlay")] = ""
					place_tree_stumps(i2)
				end
			end
		end

		if fence > math.random() then
			if math.random() < fence_around then --Fence outer layer
				local north, south, west, east = i,i,i,i
				local n = math.random(0,2)
				local expand = {1,2,3,4}
				for iter = 1, n do
					local l = #expand
					local r = math.random(1,l)
					local e = expand[r]
					expand[r] = expand[l]
					expand[l] = nil
					if e == 1 then -- n = 0, ne = 1, se = 2, s = 3, sw = 4, nw = 5
						north = get_next_in_dir(north, 1)
						east = get_next_in_dir(east, 1)
					elseif e == 2 then
						south = get_next_in_dir(south, 2)
						east = get_next_in_dir(east, 2)
					elseif e == 3 then
						south = get_next_in_dir(south, 4)
						west = get_next_in_dir(west, 4)
					elseif e == 4 then
						north = get_next_in_dir(north, 5)
						west = get_next_in_dir(west, 5)
					end
				end
				if i==29+1+12*32 then print(north, south, west, east,n) end

				local fences = {}
				for unused, corner in ipairs({get_top_adjacent_hexes(north),get_west_triangle_hexes(west),get_east_triangle_hexes(east),get_bottom_adjacent_hexes(south)}) do
					if math.random() < fence_around_chance then
						A = false
						for unused, i2 in ipairs(corner) do
							if itile_tag_has_any(i2,"water","swamp","ice","mountain","forest","block_change") or (itile_tag_has_any(i2,"manmade") and not itile_tag_has_any(i2,"paving")) then
								goto next_corner
							end
							if i2==414 or i2 == 446 or i2 == 415 then
								print(i2,itile_tag_has_any(i2,"water","swamp","ice","mountain","forest","block_change"), itile_tag_has_any(i2,"manmade"), itile_tag_has_any(i2,"paving"))
								A = true
							end
						end
						for unused, i2 in ipairs(corner) do
							if A then
								print("fence",i,i2)

							end
							fences[#fences + 1] = i2
						end
					end
					::next_corner::
				end
				for unused, i2 in ipairs(fences) do -- placing fence block new fence, so it has to be moved after the loop
					place_fence(i2)
				end
			elseif fence_paddock_count > 0 then
				local valid = {}
				local candidates = {}
				local c = 0
				for unused,i2 in ipairs(shuffle_array(get_flat_rhombus(i,1,2))) do
					if not (itile_tag_has_any(i2,"water","swamp","ice","mountain","forest","block_change","beach") or (itile_tag_has_any(i2,"manmade") and not itile_tag_has_any(i2,"paving"))) then
						valid[i2] = true
						c = c + 1
						candidates[c] = i2
					end
				end

				for iter = 1, c do
					local i2 = candidates[iter]
					local bottom = get_bottom_adjacent_hexes(i2)
					if #bottom == 0 then
						goto next
					end
					for unused,i3 in ipairs(bottom) do
						if not valid[i3] then
							goto next
						end
					end
					place_fence(i2)
					valid[i2] = false
					for unused,i3 in ipairs(bottom) do
						place_fence(i3)
						valid[i3] = false
					end
					fence_paddock_count = fence_paddock_count - 1
					if fence_paddock_count == 0 then
						break
					end
					::next::
				end
			end
		end

		if rubble or remains then
			local dist = 3
			if rubble and not itile_tag_has_any(i,"camp","paving") then
				dry_tile(i,math.random()*dry_factor)
			end
			for iter = 1,dist - 1 do
				for unused, i2 in pairs(iget_ring(i,iter,iter)) do
					if not itile_tag_has_any(i2, "camp","block_change","mountain","deep_water","paving") then
						if rubble then
							dry_tile(i2,math.random()*dry_factor*(dist+1-iter)/(dist+1))
						end
						if not itile_tag_has_any(i2,"forest","village") then
							if rubble then
								tile_map[iindex(i2, "overlay")] = ""
								rubble_tile(i2,(1.1 + ((iter - 1)/(dist - 1))/2)*rubble_factor,ruin_type)
							end
							if remains and not itile_tag_has_any(i2, "overlay") and math.random() < (dist - iter)/dist * remains_factor then
								tile_map[iindex(i2, "overlay")] = "Edb" -- Remains
								iupdate_tile_tags(i2)
							end
						end
					end
				end
			end
			for unused, i2 in pairs(iget_ring(i,dist,dist)) do
				if math.random() < 0.5 and not itile_tag_has_any(i2, "camp","block_change","mountain","deep_water","paving") then
					dry_tile(i2,math.random()*dry_factor/(dist+1))
					if not itile_tag_has_any(i2,"forest","village") then
						if rubble then
							tile_map[iindex(i2, "overlay")] = ""
							rubble_tile(i2,1.6 * rubble_factor,ruin_type)
						end
						if remains and not itile_tag_has_any(i2, "overlay") and math.random() < remains_factor / dist then
							tile_map[iindex(i2, "overlay")] = "Edb" -- Remains
							iupdate_tile_tags(i2)
						end
					end
				end
			end
		end

		if big_tree > math.random() then
			local function place_great_tree(i,oak,dead,manmade)
				if oak then
					tile_map[iindex(i, "overlay")] = "Feth" --dead oak
				else
					if dead then
						tile_map[iindex(i, "overlay")] = "Fetd"
					elseif  tile_map[iindex(i, "temperature")] <= freeze_point-1 then
						tile_map[iindex(i, "overlay")] = "Feta"
					else
						tile_map[iindex(i, "overlay")] = "Fet"
					end
				end
				iupdate_tile_tags(i)
				if manmade then
					iset_tile_tag(i, "manmade",true)
				end
			end


			local parity = math.random(0,1)
			if not big_tree_circle then
				goto place_one
			end

			for iter,i2 in ipairs(adjacent_tiles) do
				if iter % 2 == parity then
					if itile_tag_has_any(i2,"manmade","block_change") or not itile_tag_has_any(i2,"flatland","hill") then
						goto next1
					end
				end
			end
			goto found
			::next1::
			parity = (parity + 1) % 2
			for iter,i2 in ipairs(adjacent_tiles) do
				if iter % 2 == parity then
					if itile_tag_has_any(i2,"manmade","block_change") or not itile_tag_has_any(i2,"flatland","hill") then
						goto place_one
					end
				end
			end
			::found::
			for iter,i2 in ipairs(adjacent_tiles) do
				if iter % 2 == parity then
					place_great_tree(i2,big_tree_oak,big_tree_dead > math.random(),true)
					free_adjacent_tiles:remove(i2)
				end
			end
			goto finish
			::place_one::
			free_adjacent_tiles:shuffle()
			local tiles, count = free_adjacent_tiles:iterate() for iter = count, 1, -1 do local i2 = tiles[iter]
				if ( itile_tag_has_any(i2,"paving") or not itile_tag_has_any(i2,"manmade")) and itile_tag_has_any(i2,"flatland","hill") and not itile_tag_has_any(i2,"keep","village","block_change") then
					place_great_tree(i2,big_tree_oak,big_tree_dead > math.random(),true)
					free_adjacent_tiles:remove(i2)
					break
				end
			end
			::finish::
		end

		if pond > math.random() then
			local pond_loc
			free_adjacent_tiles:shuffle()
			local tiles, count = free_adjacent_tiles:iterate() for iter = count, 1, -1 do local i2 = tiles[iter]
				if not itile_tag_has_any(i2,"manmade") and itile_tag_has_any(i2,"flatland") then
					for unused,i3 in ipairs(iget_ring(i2,1,1)) do
						if itile_tag_has_any(i3,"water","swamp","oasis","ice") then
							goto next_tile
						end
					end
					if itile_tag_has_any(i2,"desert") and not itile_tag_has_any(i2,"oasis_close") then
						place_oasis(i2)
					else
						place_pond(i2) --TODO tile does't loose the "flatland" tag
					end
					iset_tile_tag(i2,"manmade",true)
					free_adjacent_tiles:remove(i2)
					pond_loc = i2
					break
				end
				::next_tile::
			end
			if pond_loc and pond_trees > math.random() then
				for unused,i2 in ipairs(iget_ring(pond_loc,1,1)) do
					if not itile_tag_has_any(i2,"manmade","overlay") and (itile_tag_has_any(i2,"flatland") or (itile_tag_has_any(i2,"hills") and math.random() < 0.4)) and math.random() < 0.7 then
						place_forest(i2)
						free_adjacent_tiles:remove(i2)
					end
				end
			end
		end

		--free_adjacent_tiles aren't true anymore, lighthouse does attack them as well, maybe should be set at the right time and limited lifespan

		if grain_farm then
			local fine_tile = {}
			for unused,i2 in ipairs(iget_ring(i,1,3)) do
				if itile_tag_has_any(i2, "flatland") and not itile_tag_has_any(i2,"manmade") and not(itile_tag_has_any(i2,"forest") and cut_trees == false) and math.random() < grain_farm_amount and (not itile_tag_has_any(i2,"desert" or math.random() < 0.9)) then
					fine_tile[i2] = true
				end
			end
			if big_grain_farm then --my system, creating smooth, in ideal conditions big farms
				for unused,i2 in ipairs(iget_ring(i,1,3)) do
					if fine_tile[i2] then
						local last = false
						local first = false
						local ring = iget_ring(i2,1,1)
						for iter,i3 in ipairs(ring) do
							if fine_tile[i3] then
								if last == true or (iter == #ring and first == true) then
									place_grain_farm(i2)
								else
									last = true
									if iter == 1 then
										first = true
									end
								end
							else
								last = false
							end
						end
					end
				end
			else--Durzi old system, creates more sporadic farms, also looks very nice
				local placed = 0
				for unused,i2 in ipairs(iget_ring(i,1,3)) do
					if fine_tile[i2] and math.random() > placed / small_grain_farm_max_tiles then
						placed = placed + 1
						place_grain_farm(i2)
					end
				end
			end
		end

		if mushroom_farm > math.random() then
			local fine_tile = {}
			for unused,i2 in ipairs(iget_ring(i,1,2)) do
				if itile_tag_has_any(i2, "flatland","hill") and not itile_tag_has_any(i2,"manmade") and math.random() < 0.7 and (not itile_tag_has_any(i2,"desert" or math.random() < 0.9)) then
					fine_tile[i2] = true
				end
			end
			if big_mushroom_farm then --my system, creating smooth, in ideal conditions big farms
				for unused,i2 in ipairs(iget_ring(i,1,2)) do
					if fine_tile[i2] then
						local last = false
						local first = false
						local ring = iget_ring(i2,1,1)
						for iter,i3 in ipairs(ring) do
							if fine_tile[i3] then
								if last == true or (iter == #ring and first == true) then
									place_mushroom_farm(i2)
								else
									last = true
									if iter == 1 then
										first = true
									end
								end
							else
								last = false
							end
						end
					end
				end
			else--Durzi old system, creates more sporadic farms, also looks very nice
				local placed = 0
				for unused,i2 in ipairs(iget_ring(i,1,2)) do
					if fine_tile[i2] and math.random() > placed / small_mushroom_farm_max_tiles then
						placed = placed + 1
						place_mushroom_farm(i2)
					end
				end
			end
		end

		if kelp_farm > math.random() then
			local fine_tile = {}
			for unused,i2 in ipairs(iget_ring(i,1,2)) do
				if itile_tag_has_any(i2, "water") and not itile_tag_has_any(i2,"manmade") and math.random() < 0.7 then
					fine_tile[i2] = true
				end
			end
			if big_kelp_farm then --my system, creating smooth, in ideal conditions big farms
				for unused,i2 in ipairs(iget_ring(i,1,2)) do
					if fine_tile[i2] then
						local last = false
						local first = false
						local ring = iget_ring(i2,1,1)
						for iter,i3 in ipairs(ring) do
							if fine_tile[i3] then
								if last == true or (iter == #ring and first == true) then
									place_kelp_farm(i2)
								else
									last = true
									if iter == 1 then
										first = true
									end
								end
							else
								last = false
							end
						end
					end
				end
			else--Durzi old system, creates more sporadic farms, also looks very nice
				local placed = 0
				for unused,i2 in ipairs(iget_ring(i,1,2)) do
					if fine_tile[i2] and math.random() > placed / small_kelp_farm_max_tiles then
						placed = placed + 1
						place_kelp_farm(i2)
					end
				end
			end
		end

		if lighthouse > math.random() then
			local c = 0
			for unused,i2 in ipairs(iget_ring(i,1,3)) do
				if tile_map[iindex(i2,"water_height")] >= level_water_shallow_min then
					c = c + 1
				end
			end
			if c >= 11 then
				for unused,i2 in ipairs(shuffle_array(iget_ring(i,1,1))) do
					if itile_tag_has_any(i2,"flatland","hill","mountain") and not itile_tag_has_any(i2,"manmade","lighthouse_close") then
						for unused,i3 in ipairs(shuffle_array(iget_ring(i2,1,1))) do
							if itile_tag_has_any(i3,"water","ice") then
								if paving and not itile_tag_has_any(i, "water","swamp","ice","mountain","hill") then
									pave_tile(i2,paving_type,damaged,paving_clean)
								end
								place_lighthouse(i2,true)
								goto placed
							end
						end
					end
				end
			end
			::placed::
		end


		local windmill_max_range = grain_farm and 2 or 1
		if windmill > math.random() then
			for unused,i2 in ipairs(shuffle_array(iget_ring(i, 1, windmill_max_range))) do
				if itile_tag_has_any(i2, "flatland","hill") and not itile_tag_has_any(i2,"manmade") then
					place_windmill(i2,damaged)
					break
				end
			end
		end

		if dwarven_building > math.random() then
			for unused,i2 in ipairs(shuffle_array(iget_ring(i, 1, 2))) do
				if (itile_tag_has_any(i2,"hill","mountain") or (itile_tag_has_any(i2,"flatland") and math.random() < 0.02 )) and not itile_tag_has_any(i2,"manmade") then
					place_dwarven_building(i2,dwarven_building_mine and "mine" or "door",damaged and 1 or 0)
					break
				end
			end
		end


		if torches > math.random() then	--TODO, even for castles

		end

		if fire > math.random() then
			if fire_campfire > math.random() then
				for unused,i2 in pairs(shuffle_array(iget_ring(i,1,1))) do
					if itile_tag_has_any(i2,"flatland","hill","paving","castle") and not itile_tag_has_any(i2,"overlay","item","water","swamp","block_change","keep") then
						--tile_map[iindex(i2,"terrain")] = "Mv"
						iset_tile_tag(i2,"block_change",true)
						std_print("ITEM:  "..tile_map[iindex(i2,"item")],itile_tag_has_any(i2,"item"))
						place_campfire(i2,fire_burning > math.random())
						break --does iterate around different tile instead
					end
				end
			else
				local c = 0
				for unused,i2 in ipairs(shuffle_array(iget_ring(i,1,1))) do
					if itile_tag_has_any(i2,"flatland","hill","paving","castle") and not itile_tag_has_any(i2,"overlay","item","water","swamp","block_change","keep") then
						c = c + 1
						place_brazier(i2,fire_burning > math.random())
						if c == fire_brazier_max then
							break
						end
					end
				end
			end
		end

		if orcish_flags > math.random() then
			orcish_flags_amount = randomize_whole_number(orcish_flags_amount,1)
			if orcish_flags_amount <= 0 then goto found end
			local seen = {}
			local c = 0
			for unused,i2 in ipairs(shuffle_array(iget_ring(i,1,2))) do
				if (seen[i2] == nil or math.random() < 0.18) and not itile_tag_has_any(i2, "overlay","item","water","swamp","ice","mountain","keep") then
					place_orcish_flag(i2)--TODO place on top
					c = c + 1
					seen[i2] = true
					for unused,i3 in ipairs(iget_ring(i2,1,1)) do
						seen[i3] = true
					end
					if c == orcish_flags_amount then goto found end
				end
			end
			::found::
		end

		if skulls > math.random() then
			skulls_amount = randomize_whole_number(skulls_amount,1)
			if skulls_amount <= 0 then goto found end
			local seen = {}
			local c = 0
			for unused,i2 in ipairs(shuffle_array(iget_ring(i,1,2))) do
				if (seen[i2] == nil or math.random() < 0.3) and not itile_tag_has_any(i2, "overlay","item","water","swamp","ice","mountain","keep") then
					place_skulls(i2)--TODO place on top
					c = c + 1
					seen[i2] = true
					for unused,i3 in ipairs(iget_ring(i2,1,1)) do
						seen[i3] = true
					end
					if c == skulls_amount then goto found end
				end
			end
			::found::
		end

		if shipwreck > math.random() then -- for underwater (merfolk) villages, ships they've sunk, for whatever reason
			for unused,i2 in ipairs(shuffle_array(iget_ring(i,1,1))) do
				if itile_tag_has_any(i2,"water") and not itile_tag_has_any(i2,"manmade") then
					place_shipwreck(i2)
					break
				end
			end
		end



		if altar > math.random() then
			for unused,i2 in ipairs(shuffle_array(iget_ring(i,1,1))) do
				if  not itile_tag_has_any(i2,"overlay","item","water","swamp","ice","block_change","keep","mountain") then
					place_altar(i2,altar_dark > math.random())
					break
				end
			end
		end

		if blacksmith > math.random() then
			for unused,i2 in ipairs(shuffle_array(iget_ring(i,1,1))) do
				if itile_tag_has_any(i2,"flatland","paving","castle") and not itile_tag_has_any(i2,"overlay","item","water","swamp","ice","block_change","keep") then
					place_blacksmith_gear(i2,blacksmith_gear > math.random())
					break
				end
			end
		end

		if hunting_gear > math.random() then
			for unused,i2 in ipairs(shuffle_array(iget_ring(i,1,1))) do
				if itile_tag_has_any(i2,"flatland","hill","paving","castle") and not itile_tag_has_any(i2,"overlay","item","water","swamp","ice","block_change","keep") then
					place_hunting_gear(i2)
					break
				end
			end
		end

		if fishing_gear > math.random() then
			for unused,i2 in ipairs(shuffle_array(iget_ring(i,1,1))) do
				if itile_tag_has_any(i2,"flatland","hill","paving","castle","water","swamp","ice") and not itile_tag_has_any(i2,"overlay","item","block_change","keep") then
					for unused,i3 in ipairs(shuffle_array(iget_ring(i2,1,1))) do
						if itile_tag_has_any(i3,"water","swamp","ice") then
							place_fishing_gear(i2)
							goto finished
						end
					end
				end
			end
			::finished::
		end

		if storage > math.random() then
			for unused,i2 in ipairs(shuffle_array(iget_ring(i,1,1))) do
				if itile_tag_has_any(i2,"flatland","hill","paving","castle") and not itile_tag_has_any(i2,"overlay","item","water","swamp","ice","block_change","keep") then
					if storage_barrel > math.random() then
						place_barrel(i2,storage_big > math.random())
					else
						place_box(i2,storage_big > math.random())
					end
					break
				end
			end
		end



		if desert_plants > math.random() then
			for unused,i2 in ipairs(iget_ring(i,1,2)) do
				if math.random() < 0.9 and itile_tag_has_any(i2,"desert") and not itile_tag_has_any(i2,"manmade","overlay","item","block_change") then
					tile_map[iindex(i2, "overlay")]="Edpp" --Desert Plants without Bones
					iupdate_tile_tags(i2)
				end
			end
		end

		if flowers > math.random() then
			for unused,i2 in ipairs(iget_ring(i,1,2)) do
				if math.random() < 0.3 and itile_tag_has_any(i2,"grassland") and tile_map[iindex(i2,"moisture")] >= level_moisture_dry_grass_max and not itile_tag_has_any(i2,"manmade","overlay","item","block_change") then
					tile_map[iindex(i2, "overlay")]="Efm" --Mixed Flowers
					iupdate_tile_tags(i2)
				end
			end
		end

		if water_lilies > math.random() then
			for unused,i2 in ipairs(iget_ring(i,1,2)) do
				if math.random() < 0.2 and itile_tag_has_any(i2,"water","swamp","ice") and not itile_tag_has_any(i2,"manmade","overlay","item","block_change") then
					place_water_lilies(i2)
				end
			end
		end



		if monoliths > math.random() then
			monoliths_amount = randomize_whole_number(monoliths_amount,1)
			if monoliths_amount <= 0 then goto found end
			local seen = {}
			local c = 0
			for unused,i2 in ipairs(shuffle_array(iget_ring(i,1,2))) do
				if seen[i2] == nil and not itile_tag_has_any(i2, "overlay","item","mountain","camp","manmade","water","swamp","ice") then
					place_monolith(i2)
					c = c + 1
					seen[i2] = true
					for unused,i3 in ipairs(iget_ring(i2,1,1)) do
						seen[i3] = true
					end
					if c == monoliths_amount then goto found end
				end
			end
			::found::
		end

		if rocks > math.random() then
			rocks_amount = randomize_whole_number(rocks_amount,1)
			if monoliths_amount <= 0 then goto found end
			local seen = {}
			local c = 0
			for unused,i2 in ipairs(shuffle_array(iget_ring(i,1,2))) do
				if seen[i2] == nil and not itile_tag_has_any(i2, "overlay","item","mountain","camp","manmade","water","swamp","ice") then
					place_rock(i2)
					c = c + 1
					seen[i2] = true
					for unused,i3 in ipairs(iget_ring(i2,1,1)) do
						seen[i3] = true
					end
					if c == rocks_amount then goto found end
				end
			end
			::found::
		end

	end
end

function place_village_by_type(tiles,type,damaged,ruined,decorate,village_repulsion) --types: adobe,tent,orcish,elven,cottage,human,windmill,stone,tropical,drake,cave,dwarven,hut,cabin,igloo,swamp,merfolk
	village_repulsion = village_repulsion or 1
	local function village_placeable(type,fallback) --TODO make more steps of preferences, so villages are more in their home terrain :D, adobe is good even on other terrain types, when it's desert area/map, same goes for every village, would require more complex handling in future
		if type == "adobe" then
			if fallback then
				return function(i) return tile_map[iindex(i, "soil_moisture")] < level_moisture_desert_max and itile_tag_has_any(i,"flatland","hill") end
			else
				local flatland_tag = math.random() < 0.8 and "flatland" or "hill"
				return function(i) return tile_map[iindex(i, "soil_moisture")] < level_moisture_desert_max and itile_tag_has_any(i,flatland_tag) end
			end
		elseif type == "tent" then
			if fallback then
				return function(i) return itile_tag_has_any(i,"flatland","hill") end
			else
				local flatland_tag = math.random() < 0.8 and "flatland" or "hill"
				return function(i) return itile_tag_has_any(i,flatland_tag) end
			end
		elseif type == "orcish" then
			if fallback then
				return function(i) return itile_tag_has_any(i,"flatland","hill") end
			else
				local flatland_tag = math.random() < 0.6 and "flatland" or "hill"
				return function(i) return itile_tag_has_any(i,flatland_tag) and (tile_map[iindex(i, "soil_moisture")] >= level_moisture_desert_max) end
			end
		elseif type == "cave" then
			if fallback then
				return function(i) return itile_tag_has_any(i,"flatland","hill") end
			else
				local flatland_tag = math.random() < 0.6 and "flatland" or "hill"
				return function(i) return itile_tag_has_any(i,flatland_tag) and (tile_map[iindex(i, "soil_moisture")] >= level_moisture_desert_max) end
			end
		elseif type == "dwarven" then
			if fallback then
				return function(i) return itile_tag_has_any(i,"flatland","hill") end
			else
				local flatland_tag = math.random() < 0.5 and "flatland" or "hill"
				return function(i) return itile_tag_has_any(i,flatland_tag) and (tile_map[iindex(i, "soil_moisture")] >= level_moisture_desert_max) end
			end
		elseif type == "elven" then
			if fallback then
				return function(i) return itile_tag_has_any(i,"flatland","hill") end
			else
				local flatland_tag = math.random() < 0.9 and "flatland" or "hill"
				return function(i) return itile_tag_has_any(i,flatland_tag) and (tile_map[iindex(i, "soil_moisture")] >= level_moisture_desert_max) end
			end
		elseif type == "drake" then -- TODO huh - why no drake on deserts?
			if fallback then
				return function(i) return itile_tag_has_any(i,"flatland","hill") end
			else
				local flatland_tag = math.random() < 0.5 and "flatland" or "hill"
				return function(i) return itile_tag_has_any(i,flatland_tag) and (tile_map[iindex(i, "soil_moisture")] >= level_moisture_desert_max) end
			end
		elseif type == "tropical" then
			if fallback then
				return function(i) return itile_tag_has_any(i,"flatland","hill") end
			else
				return function(i) return itile_tag_has_any(i,"beach") end
			end
		elseif type == "stone" then
			if fallback then
				return function(i) return itile_tag_has_any(i,"flatland","hill","mountain") end
			else
				local flatland_tag
				if math.random() < 0.8 then
					flatland_tag = "hill"
				elseif math.random() < 0.5 then
					flatland_tag = "mountain"
				else
					flatland_tag = "flatland"
				end
				return function(i) return itile_tag_has_any(i,flatland_tag) and (tile_map[iindex(i, "soil_moisture")] >= level_moisture_desert_max) end
			end
		elseif type == "igloo" then
			if fallback then
				return function(i) return itile_tag_has_any(i,"snow","ice") and not itile_tag_has_any(i, "mountain") end
			else
				local snow_tag = math.random() < 0.9 and "snow" or "ice"
				return function(i) return itile_tag_has_any(i,snow_tag) and (tile_map[iindex(i, "soil_moisture")] >= level_moisture_desert_max) and not itile_tag_has_any(i, "mountain") end
			end
		elseif type == "hut" then
			if fallback then
				return function(i) return itile_tag_has_any(i,"flatland","hill") and tile_map[iindex(i, "soil_moisture")] >= level_moisture_desert_max end
			else
				local flatland_tag = math.random() < 0.8 and "flatland" or "hill"
				return function(i) return itile_tag_has_any(i,flatland_tag) and tile_map[iindex(i, "soil_moisture")] >= level_moisture_desert_max end
			end
		elseif type == "cabin" then
			if fallback then
				return function(i) return itile_tag_has_any(i,"flatland","hill") and tile_map[iindex(i, "soil_moisture")] >= level_moisture_desert_max end
			else
				local flatland_tag = math.random() < 0.6 and "flatland" or "hill"
				return function(i) return itile_tag_has_any(i,flatland_tag) and tile_map[iindex(i, "soil_moisture")] >= level_moisture_desert_max end
			end
		elseif type == "cottage" then
			if fallback then
				return function(i) return itile_tag_has_any(i,"flatland","hill") and tile_map[iindex(i, "soil_moisture")] >= level_moisture_desert_max end
			else
				local flatland_tag = math.random() < 0.9 and "flatland" or "hill"
				return function(i) return itile_tag_has_any(i,flatland_tag) and tile_map[iindex(i, "soil_moisture")] >= level_moisture_desert_max end
			end
		elseif type == "human" then
			if fallback then
				return function(i) return itile_tag_has_any(i,"flatland","hill") and tile_map[iindex(i, "soil_moisture")] >= level_moisture_desert_max end
			else
				local flatland_tag = math.random() < 0.95 and "flatland" or "hill"
				return function(i) return itile_tag_has_any(i,flatland_tag) and tile_map[iindex(i, "soil_moisture")] >= level_moisture_desert_max end
			end
		elseif type == "windmill" then
			if fallback then
				return function(i) return itile_tag_has_any(i,"flatland","hill") and tile_map[iindex(i, "soil_moisture")] >= level_moisture_desert_max end
			else
				local flatland_tag = math.random() < 0.2 and "flatland" or "hill"
				return function(i) return itile_tag_has_any(i,flatland_tag) and tile_map[iindex(i, "soil_moisture")] >= level_moisture_desert_max end
			end
		elseif type == "swamp" then
			if fallback then
				return function(i) return itile_tag_has_any(i,"water","swamp","ice") and tile_map[iindex(i, "water_height")] < level_water_deep_min end
			else
				if math.random() < 0.2 then
					return function(i)
						if itile_tag_has_any(i,"flatland","hill") then
							for unused,i2 in ipairs(iget_ring(i,1,1)) do
								if itile_tag_has_any(i2,"water","swamp","ice") then
									return true
								end
							end
						end
						return false
					end
				else
					local water_tag = math.random() < 0.2 and "water" or "swamp"
					return function(i)
						if itile_tag_has_any(i,"ice",water_tag) and tile_map[iindex(i, "water_height")] < level_water_deep_min then
							for unused,i2 in ipairs(iget_ring(i,1,1)) do
								if itile_tag_has_any(i2,"flatland","hill") then
									return true
								end
							end
						end
						return false
					end
				end
			end
		elseif type == "merfolk" then
			if fallback then
				return function(i) return itile_tag_has_any(i,"water","swamp","ice") end
			else
				local water_tag = math.random() < 0.7 and "water" or "swamp"
				return function(i) return itile_tag_has_any(i,"ice",water_tag) and tile_map[iindex(i, "water_height")] < level_water_deep_min end
			end
		else
			return function(i) return true end -- Return allways true function for unknown keys
		end
	end
	local c = village_placeable(type)
	for iter,i in ipairs(shuffle_array(tiles)) do
		if c(i) and not itile_tag_has_any(i,"block_change") and ( (itile_tag_has_any(i,"paving") and not itile_tag_has_any(i,"item","overlay")) or not itile_tag_has_any(i,"manmade")) and not (math.random() < village_repulsion and itile_tag_has_any(i,"village_adjacent")) then
			place_village(i,type,damaged,ruined,decorate)
			return i
		end
	end
	c = village_placeable(type,true)
	for iter,i in ipairs(shuffle_array(tiles)) do
		if c(i) and not itile_tag_has_any(i,"manmade","block_change") and not (math.random() < village_repulsion and itile_tag_has_any(i,"village_adjacent")) then
			place_village(i,type,damaged,ruined,decorate)
			return i
		end
	end
	return nil
end

local function table_with_greatest_value(table) --value is fist
	if #table == 0 then return {} end
	local best = table[1]
	local max = best[1]
	for i = 2, #table do
		if table[i][1] > max then
			best = table[i]
			max = table[i][1]
		end
	end

	return best
end

local villages_placed = 0
local team_1_candidates={}
local team_2_candidates={}

local function create_camps_and_move_players()
	--Finds good camp locations, creates a camp, teleports player/ai units to that camp

	--Vars
	manmade_stage=true --global var to trigge the manmade tag for future changes
	local best_locations_map={}
	for i = 1, all_tiles_count do
		best_locations_map[i]=0
	end

	do--Nuke values near the slit/middle of the map so that we dont get hostile players near each other
		for unused,i in ipairs(ihex_line(map_split_data[1],map_split_data[2])) do
			best_locations_map[i]=-9999
		end
		ismooth_map(best_locations_map, 5+math.floor(map_side_scale*1))
	end

	do--Populate best_locations_map, the value is how good the terrain is for base building
		for i = 1, all_tiles_count do
			if is_in_playable_area(i) then
				local tags = itile_tags(i)
				if tile_map[iindex(i, "temperature")] > freeze_point then
					if tile_steepness(i) < level_steepness_hills_min and tile_map[iindex(i, "water_height")] < level_water_mud_min then
						if tags.forest then
							best_locations_map[i]=best_locations_map[i]+10 --flat no trees
						else
							best_locations_map[i]=best_locations_map[i]+8 --flat trees
						end
					elseif tile_steepness(i) < level_steepness_mountains_min and tile_map[iindex(i, "water_height")] < level_water_ford_min then
						if not tags.forest then
							best_locations_map[i]=best_locations_map[i]+6 --uneven no trees
						else
							best_locations_map[i]=best_locations_map[i]+4 --uneven trees
						end
					end
				elseif tile_steepness(i) < level_steepness_hills_min and tile_map[iindex(i, "water_height")] < level_water_reed_min and not tags.forest then
					best_locations_map[i]=best_locations_map[i]+2 -- frozen flat terrain
				elseif tile_steepness(i) < level_steepness_mountains_min and tile_map[iindex(i, "water_height")] < level_water_ford_min then
					best_locations_map[i]=best_locations_map[i]+1 -- frozen rough terrain
				end
			end
		end
		ismooth_map(best_locations_map, 2)
	end

	do
		local start = map_split_data[1]
		local finish = map_split_data[2]
		if finish < start then
			start = finish
			finish = map_split_data[1]
		end
		local can1 = {}
		local can1_index = 1
		local can2 = {}
		local can2_index = 1
		local line = ihex_line(start,finish)
		--debug
		-- for u,i in ipairs(line) do
		-- 	local x,y = index_to_coords(i)
		-- 	wesnoth.map.add_label({x=x,y=y,text="line"})
		-- end
		local line_index = 1
		local i = 1
		local next_column = 1
		local column_change = 1
		local l = line[line_index]
		local skip_rest = false
		local backward = false
		if (start-1) % map_width2 > (map_width2 - 1) / 2 then --YES this line is correct
			next_column = map_width2
			i = next_column
			column_change = -1
			backward = true
		end
		while next_column - 1 ~= (start - 1) % map_width2 do
			while i <= all_tiles_count do
				-- print(i,l,next_column,(start - 1) % map_width2,"fist part")
				if is_in_playable_area(i) then --yes this could be made more eefective, but since it's part that is likely to get expansion for more teams, this is safer
					can1[can1_index] = {best_locations_map[i], i}
					can1_index = can1_index + 1
				end
				i = i + map_width2
			end
			next_column = next_column + column_change
			i = next_column
		end
		std_print(next_column)
		while not skip_rest do
			while i < l and i <= all_tiles_count do
				-- print(i,l,next_column,"lower than l")
				if is_in_playable_area(i) then
					can2[can2_index] = {best_locations_map[i], i}
					can2_index = can2_index + 1
				end
				i = i + map_width2
			end
			while i == l and i <= all_tiles_count do
				-- print(i,l,next_column,"equal to l")
				if l ~= finish then
					line_index = line_index + 1
					l = line[line_index]
				else
					skip_rest = true
				end
				i = i + map_width2
			end
			while i <= all_tiles_count do
				-- print(i,l,next_column,"higher than l")
				if is_in_playable_area(i) then
					can1[can1_index] = {best_locations_map[i], i}
					can1_index = can1_index + 1
				end
				i = i + map_width2
			end
			next_column = next_column + column_change
			i = next_column
		end
		std_print(next_column)
		while next_column ~= map_width2 + 1 and next_column ~= 0 do
			while i <= all_tiles_count do
				-- print(i,l,next_column,"rest")
				if is_in_playable_area(i) then --yes this could be made more eefective, but since it's part that is likely to get expansion for more teams, this is safer
					can2[can2_index] = {best_locations_map[i], i}
					can2_index = can2_index + 1
				end
				i = i + map_width2
			end
			next_column = next_column + column_change
			i = next_column
		end
		if math.random() < 0.5 then
			team_1_candidates = can1
			team_2_candidates = can2
		else
			team_1_candidates = can2
			team_2_candidates = can1
		end

		--debug
		-- for u,i in ipairs(team_1_candidates) do
		-- 	local x,y = index_to_coords(i[2])
		-- 	wesnoth.map.add_label({x=x,y=y,text="X",color="255,255,0"})
		-- end
		-- for u,i in ipairs(team_2_candidates) do
		-- 	local x,y = index_to_coords(i[2])
		-- 	wesnoth.map.add_label({x=x,y=y,text="X",color="255,0,255"})
		-- end

	end

	local function generate_keep(loc,size,damaged,type,keep_race) --"Orcish","Human","Sunken_Human","Elven","Dwarven","Dwarven_Underground","Encampment","Aquatic_Encampment","Aquatic_Castle","Desert","Troll"
		if not is_in_playable_area(loc) then
			std_print("ERROR: an attempt to generate a keep on the map edge was made")
			return false
		end

		local central_keep = loc

		local central_stone_type = stone(tile_map[iindex(loc, "stone")])

		damaged = damaged or 0.1 --add more logic, as some keep types should be more damaged and some keeps should be ruined too
		local start = loc
		local d,water,steepness,moisture,forest,snow
		local Orcish,Human,Sunken_Human,Elven,Dwarven,Dwarven_Underground,Encampment,Aquatic_Encampment,Aquatic_Castle,Desert,Troll = 0,0,0,0,0,0,0,0,0,0,0
		local max_dist = 3
		iset_tile_tag(loc,"camp",true)
		iset_tile_tag(loc,"keep",true)
		iset_tile_tag(loc,"camp_adjacent",true)

		for unused,i in ipairs(iget_ring(loc,0,max_dist)) do
			d = (max_dist + 1 -ihex_distance(loc,i))
			water = tile_map[iindex(i, "water_height")]
			steepness = tile_steepness(i)
			moisture = tile_map[iindex(i, "soil_moisture")]
			forest = tile_map[iindex(i, "overlay")] and itile_tag_has_any(i, "forest") or ""
			snow = tile_map[iindex(i, "temperature")] < freeze_point

			Orcish = Orcish + d * (2 * bool_to_int(forest ~= "") + 2 * bool_to_int(steepness >= level_steepness_hills_min and steepness < level_steepness_mountains_min))
			Human = Human + d * (bool_to_int(steepness < level_steepness_hills_min and moisture >= level_moisture_dry_grass_max))
			Sunken_Human = Sunken_Human + d * ( 3 * bool_to_int(water >= level_water_mud_min and water < level_water_shallow_min))
			Elven = Elven + d * (2.5 * bool_to_int(forest ~= ""))
			Dwarven = Dwarven + d * (3 * bool_to_int(steepness >= level_steepness_mountains_min) + 6 * bool_to_int(steepness >= level_steepness_impassable_mountains_min))
			Dwarven_Underground = 0
			Encampment = Encampment + d * (bool_to_int(steepness < level_steepness_hills_min and moisture < level_moisture_dry_grass_max))
			Aquatic_Encampment = Aquatic_Encampment + d * (3 * bool_to_int(water >= level_water_ford_min and water < level_water_deep_min))
			Aquatic_Castle = Aquatic_Castle + d * (3 * bool_to_int(water >= level_water_deep_min))
			Desert = Desert + d * (bool_to_int(moisture < level_moisture_desert_max and not snow))
			Troll = Troll + d * (3 * bool_to_int(steepness >= level_steepness_hills_min and steepness < level_steepness_mountains_min))
		end
		local wet_tiles_count = 0
		for unused,i in ipairs(iget_ring(loc,0,2)) do
			if itile_tag_has_any(i,"water","swamp","ice") then
				wet_tiles_count = wet_tiles_count + 1
			end
		end
		local castle_wet_tiles_count_minimum = 13 -- TODO defineat better spot, ig
		if wet_tiles_count < castle_wet_tiles_count_minimum then
			Aquatic_Encampment = -1
			Aquatic_Castle = -1
		end
		type = type or table_with_greatest_value({
			{Orcish, "Orcish"},
			{Human, "Human"},
			{Sunken_Human, "Sunken_Human"},
			{Elven, "Elven"},
			{Dwarven, "Dwarven"},
			{Dwarven_Underground, "Dwarven_Underground"},
			{Encampment, "Encampment"},
			{Aquatic_Encampment, "Aquatic_Encampment"},
			{Aquatic_Castle, "Aquatic_Castle"},
			{Desert, "Desert"},
			{Troll, "Troll"}
		})[2]

		function camp_tile(i,type,keep,damaged)
			local snow = tile_map[iindex(i, "temperature")] < freeze_point
			local water_level = tile_map[iindex(i, "water_height")]
			local water = water_level >= level_water_ford_min
			local swamp = (water_level >= level_water_mud_min) and not water
			local desert = tile_map[iindex(i, "soil_moisture")] < level_moisture_desert_max and not snow
			if type == "Human" or type == "Sunken_Human" then
				if keep then
					if snow then
						return "Kha"
					elseif water then
						return "Khw"
					elseif swamp then
						return "Khs"
					elseif damaged or type == "Sunken_Human" then
						return "Khr"
					else
						return "Kh"
					end
				else
					if snow then
						return "Cha"
					elseif water then
						return "Chw"
					elseif swamp then
						return "Chs"
					elseif damaged or type == "Sunken_Human" then
						return "Chr"
					else
						return "Ch"
					end
				end
			elseif type == "Orcish" then
				if keep then
					if snow then
						return "Koa"
					else
						return "Ko"
					end
				else
					if snow then
						return "Coa"
					else
						return "Co"
					end
				end
			elseif type == "Elven" then
				if keep then
					if snow then
						return "Kva"
					elseif damaged then
						return "Kvr"
					else
						return "Kv"
					end
				else
					if snow then
						return "Cva"
					elseif damaged then
						return "Cvr"
					else
						return "Cv"
					end
				end
			elseif type == "Dwarven" then
				if keep then
					if snow then
						return "Kfa"
					elseif damaged then
						return "Kfr"
					else
						return "Kf"
					end
				else
					if snow then
						return "Cfa"
					elseif damaged then
						return "Cfr"
					else
						return "Cf"
					end
				end
			elseif type == "Dwarven_Underground" then
				if keep then
					return "Kud"
				else
					return "Cud"
				end
			elseif type == "Encampment" then
				if keep then
					if snow then
						return "Kea"
					elseif damaged then
						return "Ker"
					elseif math.random() < 0.2 then
						return "Ket"
					else
						return "Ke"
					end
				else
					if snow then
						return "Cea"
					elseif damaged then
						return "Cer"
					else
						return "Ce"
					end
				end
			elseif type == "Aquatic_Encampment" then
				if keep then
					return "Kme"
				else
					return "Cme"
				end
			elseif type == "Aquatic_Castle" then
				if keep then
					return "Km"
				else
					return "Cm"
				end
			elseif type == "Desert" then
				if keep then
					if damaged then
						return "Kdr"
					else
						return "Kd"
					end
				else
					if snow then
						return "Cdr"
					else
						return "Cd"
					end
				end
			elseif type == "Troll" then
				if keep then
					return "Kte"
				else
					return "Cte"
				end
			end
		end

		local function get_castle_tile(type, keep, i, damaged_keep_chance)
			keep = keep > math.random()
			local snow = tile_map[iindex(i, "temperature")] < freeze_point
			local damaged = math.random() < damaged_keep_chance
			local water_level = tile_map[iindex(i, "water_height")]
			local water = water_level >= level_water_ford_min
			local swamp = (water_level >= level_water_mud_min) and not water
			local desert = tile_map[iindex(i, "soil_moisture")] < level_moisture_desert_max and not snow
			local forest = itile_tag_has_any(i, "forest")
			local mountain = tile_steepness(i) >= level_steepness_mountains_min
			local hill = tile_steepness(i) >= level_steepness_hills_min and not mountain

			if type == "Aquatic_Encampment" or type == "Aquatic_Castle" then
				if not water then
					if desert then
						type = "Desert"
					else
						type = "Encampment"
					end
				elseif not keep then
					if type == "Aquatic_Encampment" and (swamp or (water and water_level < level_water_deep_min and math.random() < 0.01)) then
						type = "Sunken_Human"
					elseif water_level >= level_water_deep_min and math.random() < 0.3 then
						type = "Aquatic_Castle"
					elseif water_level < level_water_deep_min and math.random() < 0.3 then
						type = "Aquatic_Encampment"
					end
				end
			elseif not keep and math.random() < 0.2 then
				if type == "Orcish" or type == "Troll" or type == "Encampment" then
					if math.random() < 0.5 then
						if hill or mountain then
							type = "Troll"
						elseif forest then
							type = "Orcish"
						else
							type = "Encampment"
						end
					else
						local r = math.random()
						if r < 0.3 then
							type = "Troll"
						elseif r < 0.6 then
							type = "Orcish"
						else
							type = "Encampment"
						end
					end
				elseif type == "Human" or type == "Elven" or type == "Desert" then
					if desert then
						type = "Desert"
					elseif forest then
						type = "Elven"
					elseif hill or mountain then
						type = "Encampment"
					else
						type = "Human"
					end
				elseif type == "Sunken_Human" then
					if not water then
						type = "Encampment"
					end
				elseif type == "Dwarven_Underground" or type == "Dwarven" then

				else
					--doesn't happen now
					if (swamp or (water and water_level < level_water_deep_min)) and math.random() < 0.5 then
						type = "Sunken_Human"
					elseif water then
						type = "Aquatic_Encampment"
					elseif math.random() < 0.2 or swamp then
						type = "Encampment"
					elseif desert then
						type = "Desert"
					else
						if math.random() < 0.2 then
							local r = math.random()
							if r < 0.2 then
								type = "Dwarven"
							elseif r < 0.4 then
								type = "Orcish"
							elseif r < 0.6 then
								type = "Troll"
							elseif r < 0.8 then
								type = "Elven"
							else
								type = "Human"
							end
						else
							if mountain then
								type = "Dwarven"
							elseif hill and forest then
								type = "Orcish"
							elseif hill then
								type = "Troll"
							elseif forest then
								type = "Elven"
							else
								type = "Human"
							end
						end
					end
				end
			end
			return camp_tile(i,type,keep,damaged),keep
		end

		local castle_tiles,keep_tiles = {},{}
		local t = get_castle_tile(type,1,loc,damaged)
		tile_map[iindex(loc, "terrain")] = t
		table.insert(keep_tiles,loc)
		iupdate_tile_tags(loc)
		candidates = {}

		local forest_factor = 2
		local hill_factor = 5
		local swamp_factor = 20
		local shallow_water_factor = 40
		local deep_water_factor = 1000
		if type == "Sunken_Human" then
			swamp_factor = 0
			shallow_water_factor = 0
		elseif type == "Encampment" and damaged >= 0.6 then
			swamp_factor = 0
			shallow_water_factor = 10
		elseif type == "Aquatic_Encampment" then
			swamp_factor = -10
			shallow_water_factor = -20
			deep_water_factor = -5
		elseif type == "Aquatic_Castle" then
			swamp_factor = -5
			shallow_water_factor = -10
			deep_water_factor = -20
		elseif type == "Dwarven" or type == "Dwarven_Underground" or type == "Troll" then
			hill_factor = 0
		elseif type == "Elven" then
			forest_factor = 0
		end

		local keep_chance = 0.08
		local k
		local iter = 0
		while iter <= size and ( iter == 0 or #candidates > 0) do
			if iter > 0 then
				table.sort(candidates,function(a, b) return a.value > b.value end)
				loc = table.remove(candidates).i
				t,k = get_castle_tile(type,keep_chance,loc,damaged)
				if k then
					table.insert(keep_tiles,loc)
				else
					table.insert(castle_tiles,loc)
				end
				tile_map[iindex(loc, "terrain")] = t
				iupdate_tile_tags(loc)
				-- wesnoth.wml_actions.terrain({x = loc.x, y = loc.y, terrain = t}) --for debugging
			end
			if is_in_playable_area(loc) then --we don't want the castle to grow on the edge
				for unused,i2 in ipairs(iget_ring(loc, 1, 1)) do
					if ( itile_tag_has_any(i2, "block_change") and not ( iter == 0 and itile_tag_has_any(i2, "castle_tmp_block_change") ) ) or itile_tag_has_any(i2, "camp_adjacent","village") then
						goto next_tile
					end
					--something weird with this happens (test on 10*10 map with 3 leaders on both sides)
					-- if iter == 0 and itile_tag_has_any(i2, "castle_tmp_block_change") then
					-- 	for u,i3 in ipairs(iget_ring(i2,1,1)) do
					-- 		if i3 ~= loc and itile_tag_has_any(i3,"keep") then
					-- 			goto next_tile
					-- 		end
					-- 	end
					-- end
					local water = tile_map[iindex(i2, "water_height")]
					local steepness = tile_steepness(i2)
					local value = (5*math.random()																			--Randomness
					+ forest_factor * bool_to_int(itile_tag_has_any(i2, "forest"))															--Forest
					+ swamp_factor * bool_to_int(water >= level_water_mud_min and water < level_water_ford_min)				--Swamp
					+ shallow_water_factor * bool_to_int(water >= level_water_ford_min and water < level_water_deep_min) 	--Shallow water
					+ deep_water_factor * bool_to_int(water >= level_water_deep_min)										--Deep Water
					+ hill_factor * bool_to_int(steepness >= level_steepness_hills_min and steepness < level_steepness_mountains_min)	--Hills
					+ 100 * bool_to_int(steepness >= level_steepness_mountains_min))										--Mountains
					local distance = 5 ^ ihex_distance(i2,central_keep)--THE HIGHER MULTIPLIER, more centralized castle
					if value >= 0 then
						value = value * distance
					else
						value = value / distance
					end
					table.insert(candidates,{i=i2,value=value})
					iset_tile_tag(i2,"camp_adjacent",true)
					iset_tile_tag(i2,"block_change",false)
					iset_tile_tag(i2,"castle_tmp_block_change",false)
					::next_tile::
				end
				iter = iter + 1
			end
		end

		--MERGE BLOCK AFTER THIS
		all_castle_tiles = {}
		all_castle_and_adjacent_tiles = {}
		all_castle_and_adjacent_tiles_in_range_2 = {}
		adjacent_tiles_in_range_2_3 = {}
		for unused, i in ipairs(castle_tiles) do
			table.insert(all_castle_tiles, i)
			table.insert(all_castle_and_adjacent_tiles, i)
			table.insert(all_castle_and_adjacent_tiles_in_range_2, i)
		end
		for unused, i in ipairs(keep_tiles) do
			table.insert(all_castle_tiles, i)
			table.insert(all_castle_and_adjacent_tiles, i)
			table.insert(all_castle_and_adjacent_tiles_in_range_2, i)
		end

		local seen = {}
		local adjacent_tiles = {}
		local adjacent_tiles_in_range_2 = {}
		local adjacent_tiles_in_range_3 = {}

		for unused, i in ipairs(all_castle_tiles) do
			seen[i] = true
		end

		for unused, i in ipairs(all_castle_tiles) do
			for unused, i2 in ipairs(iget_ring(i,1,1)) do
				iset_tile_tag(i2,"camp_adjacent",true)
				if not seen[i2] then
					seen[i2] = true
					table.insert(adjacent_tiles, i2)
					table.insert(all_castle_and_adjacent_tiles, i2)
					table.insert(all_castle_and_adjacent_tiles_in_range_2, i2)
					table.insert(adjacent_tiles_in_range_2, i2)
					table.insert(adjacent_tiles_in_range_3, i2)
				end
			end
		end
		local second_adjacent_tiles = {}
		for unused, i in ipairs(all_castle_tiles) do
			for unused, i2 in ipairs(iget_ring(i,2,2)) do
				if not seen[i2] then
					seen[i2] = true
					table.insert(second_adjacent_tiles, i2)
					table.insert(all_castle_and_adjacent_tiles_in_range_2, i2)
					table.insert(adjacent_tiles_in_range_2, i2)
					table.insert(adjacent_tiles_in_range_3, i2)
					table.insert(adjacent_tiles_in_range_2_3, i2)
				end
			end
		end
		for unused, i in ipairs(all_castle_tiles) do
			for unused, i2 in ipairs(iget_ring(i,3,3)) do
				if not seen[i2] then
					seen[i2] = true
					table.insert(adjacent_tiles_in_range_3, i2)
					table.insert(adjacent_tiles_in_range_2_3, i2)
				end
			end
		end


		--keep there from previous generation
		local trees = 0				--ON-OFF
		local trees_keep = 0		--ON-OFF
		local lilies = 0			--ON-OFF
		local lilies_keep = 0		--ON-OFF
		local desert_plants = 0		--ON-OFF
		local desert_plants_keep = 0--ON-OFF

		--one per castle
		local big_tree = 0			--ON-OFF
		local dead_tree = 0			--ON-OFF
		local big_tree_on_keep = 0	--ON-OFF
		local oasis = 0				--ON-OFF
		local oasis_on_keep = 0		--ON-OFF

		--rubble
		local rubble = 0.001		--ON-OFF
		local rubble_outside = 0.35	--CHANCE

		--remains --TODO
		local remains = 0.01		--ON-OFF
		local remains_inside = 1	--ON-OFF

		--outside castle
		local cut_trees = 0			--ON-OFF
		local wheat_farm = 0		--ON-OFF
		local mushroom_farm = 0		--ON-OFF
		local kelp_farm = 0			--ON-OFF
		local bridges = 0			--ON-OFF

		--villages
		local inside_villages = {}	--LIST
		local outside_villages = {}	--LIST
		local inside_villages_chance = 0.4--CHANCE
		local inside_villages_dry_fallback = "hut" --meh solution, but even for balance sake something should be there

		--camps
		local camp = 0.25
		local camp_size = math.random(2,4)

		--monoliths
		local monoliths = 0.1		--ON-OFF
		local monoliths_damaged = 0	--CHANCE --UNUSED
		local monoliths_max_amount = 3--AMOUNT
		local monoliths_outside = 0.2--CHANCE
		local monoliths_inside = 0.2--CHANCE

		--mine
		local mine = 0				--ON-OFF
		local mine_damaged = 0		--CHANCE

		--dwarven door
		local dwarven_door = 0		--ON-OFF
		local dwarven_door_damaged = 0--CHANCE

		--nests
		local nests = 0				--ON-OFF
		local nests_max_amount = 4	--AMOUNT
		local nest_hatched = 0.2	--CHANCE
		local nest_max_eggs	= 3		--AMOUNT
		local nests_on_keep = 0 	--ON-OFF

		--rocks
		local rocks = 0					--ON-OFF
		local rocks_max_amount = 6		--AMOUNT
		local rocks_on_keep = 0 		--ON-OFF

		--blacksmith
		local blacksmith = 0					--ON-OFF
		local blacksmith_gear = 0.3				--ON-OFF
		local blacksmith_armor = 0.3			--ON-OFF
		local blacksmith_armor_golden = 0.0001	--CHANCE
		local blacksmith_barrel = 0.15			--ON-OFF
		local blacksmith_barrel_max_amount = 2 	--AMOUNT
		local blacksmith_barrel_stack = 0.2		--CHANCE
		local blacksmith_box = 0.3				--ON-OFF
		local blacksmith_box_max_amount = 2 	--AMOUNT
		local blacksmith_box_stack = 0.3		--CHANCE


		--fires (outside and inside)
		local fire = 0				--ON-OFF
		local campfire = 0 			--ON-OFF 0 means allways brazier
		local burning = 0			--CHANCE

		--chest
		local chest = 0.05			--ON-OFF
		local chest_on_keep = 1		--ON-OFF
		local chest_plain = 0.8		--CHANCE
		local chest_open = 0.1		--CHANCE

		--altar
		local altar = 0				--ON-OFF
		local altar_dark = 1		--ON-OFF
		local altar_in_water = 0	--ON-OFF
		local altar_outside_castle = 1--ON-OFF

		--skulls
		local skulls = 0			--ON-OFF
		local skulls_amount = 2		--AMOUNT +/- 100%
		local skulls_on_keep = 0 	--ON-OFF

		local orcish_flags = 0		--ON-OFF
		local orcish_flags_amount = 1.5	--AMOUNT +/- 100%

		--inside castle
		local torches = 0			--ON-OFF	--TODO

		local lighthouse = 0 		--ON-OFF

		local cloak_green = 0		--ON-OFF

		--armor
		local armor = 0				--ON-OFF
		local armor_golden = 0.02	--ON-OFF

		--ruined tent
		local ruined_tent = 0			--ON-OFF
		local ruined_tent_max_amount = 2--AMOUNT

		--TODO
		--keeping prewiously generated
		local mushroom = 0			--CHANCE
		local kelp = 0				--CHANCE
		local seashells = 0			--CHANCE
		local stones = 0 			--CHANCE
		local small_mushrooms = 0	--CHANCE
		local flowers = 0			--CHANCE

		if type == "Human" then
			std_print("human keep")
			--events
			dead_tree = 0.2
			big_tree_on_keep = 0.01
			cut_trees = 0.9
			wheat_farm = 0.7
			bridges = 0.9
			--villages
			--adobe,tent,orcish,elven,cottage,human,windmill,stone,tropical,drake,cave,dwarven,hut,cabin,igloo,swamp,merfolk
			inside_villages = {"human"}
			outside_villages = {"cottage","human","windmill","stone","cabin","swamp"}
			inside_villages_chance = 0.5
			inside_villages_dry_fallback = "human"
			--monoliths
			monoliths_max_amount = 3
			monoliths_outside = 0.001
			monoliths_inside = 0.8
			--mine
			mine = 0.04
			mine_damaged = 0
			--blacksmith
			blacksmith = 0.1
			--fires
			fire = 0.3
			campfire = 0
			burning = 0.9
			--chest
			chest = 0.1
			chest_plain = 0.5
			--altar
			altar = 0.05
			altar_dark = 0
			altar_outside_castle = 0
			--lighthouse
			lighthouse = 0.15
			--armor
			armor = 0.1
		elseif type == "Sunken_Human" then
			std_print("sunken human keep")
			--events
			trees = 0.8
			lilies = 0.9
			desert_plants = 0.9
			desert_plants_keep = 0.5
			cut_trees = 0.05
			bridges = 0.4
			--villages
			--adobe,tent,orcish,elven,cottage,human,windmill,stone,tropical,drake,cave,dwarven,hut,cabin,igloo,swamp,merfolk
			inside_villages = {"human","swamp"}
			outside_villages = {"cottage","human","stone","tropical","swamp"}--TODO add broken windmill chance
			inside_villages_chance=0.5
			--monoliths
			monoliths_damaged = 0.2
			monoliths_max_amount = 3
			monoliths_outside = 0.01
			monoliths_inside = 0.8
			--mine
			mine = 0.04
			mine_damaged = 1
			--blacksmith
			-- blacksmith = 0.1 --TODO rn not good in sunken castle
			--fires
			fire = 0.1
			campfire = 0
			burning = 0
			--chest
			chest_plain = 0.999
			--altar
			altar = 0.01
			--skulls
			skulls = 0.05
			skulls_amount = 2
			--armor
			armor = 0.005
			armor_golden = 0.0001
		elseif type == "Orcish" then
			--events
			cut_trees = 0.5
			bridges = 0.6
			--villages
			--adobe,tent,orcish,elven,cottage,human,windmill,stone,tropical,drake,cave,dwarven,hut,cabin,igloo,swamp,merfolk
			inside_villages = {"orcish"}
			outside_villages = {"orcish"}
			inside_villages_chance = 0.2
			--monoliths
			monoliths = 0.005
			monoliths_damaged = 0.1
			monoliths_max_amount = 2
			monoliths_outside = 0.000001
			monoliths_inside = 0.3
			--mine
			mine = 0.02
			mine_damaged = 0.5
			--fires
			fire = 0.5
			campfire = 0.7
			burning = 0.6
			--chest
			chest = 0.01
			chest_plain = 0.999
			--skulls
			skulls = 0.2
			skulls_amount = 1.5
			--orcish flags
			orcish_flags = 0.3
			orcish_flags_amount = 2
		elseif type == "Elven" then
			--events
			trees = 0.5
			big_tree = 0.3
			dead_tree = 0.05
			cut_trees = 0.1
			wheat_farm = 0.1
			bridges = 0.8
			--villages
			--adobe,tent,orcish,elven,cottage,human,windmill,stone,tropical,drake,cave,dwarven,hut,cabin,igloo,swamp,merfolk
			inside_villages = {"elven"}
			outside_villages = {"elven"}
			inside_villages_chance = 0.2
			--monoliths
			monoliths = 0.15
			monoliths_max_amount = 5
			monoliths_outside = 0.1
			monoliths_inside = 0.1
			--mine
			mine = 0.01
			mine_damaged = 0
			--blacksmith
			blacksmith = 0.05
			blacksmith_armor_golden = 0.3
			--fires
			fire = 0.3
			campfire = 0
			burning = 0.9
			--chest
			chest_plain = 0.999
			--altar
			altar = 0.02
			altar_dark = 0
			altar_outside_castle = 0
			--lighthouse
			lighthouse = 0.1
			--cloak green
			cloak_green = 0.15
			--armor
			armor = 0.07
			armor_golden = 0.4
		elseif type == "Dwarven" then
			--events
			dead_tree = 0.3
			big_tree_on_keep = 0.1
			cut_trees = 0.95
			bridges = 0.7
			--villages
			--adobe,tent,orcish,elven,cottage,human,windmill,stone,tropical,drake,cave,dwarven,hut,cabin,igloo,swamp,merfolk
			inside_villages = {"dwarven"}
			outside_villages = {"dwarven"}
			inside_villages_chance = 0.8
			--monoliths
			monoliths = 0.2
			monoliths_max_amount = 6
			monoliths_outside = 0.8
			monoliths_inside = 0.99
			--mine
			mine = 0.2
			--dwarven door
			dwarven_door = 0.3
			--nests
			nests_on_keep = 0.9
			--rocks
			rocks_on_keep = 0.9
			--blacksmith
			blacksmith = 0.2
			--fires
			fire = 0.5
			campfire = 0
			burning = 0.5
			--chest
			chest = 0.1
			chest_on_keep = 0
			chest_plain = 0.8
			--lighthouse
			lighthouse = 0.05
			--altar
			altar = 0.05
			altar_outside_castle = 0
			--armor
			armor = 0.15
		elseif type == "Dwarven_Underground" then
			--events
			trees = 0
			lilies = 0
			desert_plants = 0
			big_tree = 0
			dead_tree = 0
			oasis = 0
			cut_trees = 0
			wheat_farm = 0
			mushroom_farm = 0
			kelp_farm = 0
			bridges = 0
			--villages
			--adobe,tent,orcish,elven,cottage,human,windmill,stone,tropical,drake,cave,dwarven,hut,cabin,igloo,swamp,merfolk
			inside_villages = {"dwarven"}
			outside_villages = {"dwarven"}
			inside_villages_chance = 0.6
			--monoliths
			monoliths = 0.1
			monoliths_max_amount = 3
			monoliths_outside	= 0.2
			monoliths_inside = 0.2
			--mine
			mine = 0.2
			mine_damaged = 0
			--dwarven door
			dwarven_door = 0.2
			dwarven_door_damaged = 0
			--nests
			nests_on_keep = 0.9
			--rocks
			rocks_on_keep = 0.9
			--blacksmith
			blacksmith = 0.2
			--fires
			fire = 0
			campfire = 0
			burning = 0
			--chest
			chest = 0.1
			chest_on_keep = 0
			chest_plain = 0.7
			--altar
			altar = 0.05
			altar_dark = 1
			altar_outside_castle = 0
			--armor
			armor = 0.15
		elseif type == "Encampment" then
			--events
			trees = 0.5
			cut_trees = 0.5
			wheat_farm = 0.5
			bridges = 0.3
			--villages
			--adobe,tent,orcish,elven,cottage,human,windmill,stone,tropical,drake,cave,dwarven,hut,cabin,igloo,swamp,merfolk
			inside_villages = {"tent"}
			outside_villages = {"cottage","tent","tropical","hut","cabin","swamp"}
			--monoliths
			monoliths = 0.00001
			monoliths_damaged = 0.5
			monoliths_max_amount = 1
			monoliths_outside	= 0.99
			--mine
			mine = 0.02
			mine_damaged = 0.7
			--blacksmith
			blacksmith = 0.05
			blacksmith_gear = 0.05
			blacksmith_armor = 0.2
			blacksmith_barrel = 0.1
			blacksmith_barrel_max_amount = 1
			blacksmith_barrel_stack = 0.1
			blacksmith_box = 0.2
			blacksmith_box_max_amount = 1
			blacksmith_box_stack = 0.2
			--fires
			fire = 0.8
			campfire = 0.7
			burning = 0.3
			--chest
			chest_on_keep = 0
			chest_plain = 0.9
			--altar
			if damaged >= 0.6 then
				altar = 0.2
			end
			--armor
			armor = 0.03
			armor_golden = 0.1
			--ruined tent
			if damaged >= 0.8 then
				ruined_tent = 0.3
			end
		elseif type == "Aquatic_Encampment" then
			--rubble
			rubble_outside = 0
			--events
			trees_keep = 0.01
			lilies = 0.9
			lilies_keep = 0.5
			cut_trees = 0.05
			kelp_farm = 0.4
			--villages
			--adobe,tent,orcish,elven,cottage,human,windmill,stone,tropical,drake,cave,dwarven,hut,cabin,igloo,swamp,merfolk
			inside_villages = {"merfolk"}
			outside_villages = {"merfolk","swamp"}
			inside_villages_chance = 0.3
			--monoliths
			monoliths = 0.09
			monoliths_damaged = 0
			monoliths_max_amount = 4
			monoliths_outside	= 0.1
			monoliths_inside = 0.6
			--nests
			nests_on_keep = 0.9
			--rocks
			rocks_on_keep = 0.9
			--chest
			chest = 0
			--armor
			armor = 0.005
			armor_golden = 0.9
		elseif type == "Aquatic_Castle" then
			--rubble
			rubble_outside = 0
			--events
			lilies = 0.5
			lilies_keep = 0.1
			cut_trees = 0.001
			kelp_farm = 0.8
			--villages
			--adobe,tent,orcish,elven,cottage,human,windmill,stone,tropical,drake,cave,dwarven,hut,cabin,igloo,swamp,merfolk
			inside_villages = {"merfolk"}
			outside_villages = {"merfolk"}
			inside_villages_chance = 0.4
			--monoliths
			monoliths = 0.15
			monoliths_max_amount = 4
			monoliths_outside = 0.05
			monoliths_inside = 0.9
			--nests
			nests_on_keep = 0.9
			--rocks
			rocks_on_keep = 0.9
			--chest
			chest = 0
			--altar
			altar = 0.03
			altar_dark = 0
			altar_in_water = 1
			altar_outside_castle = 0
			--armor
			armor = 0.01
			armor_golden = 0.99
		elseif type == "Desert" then
			--events
			trees = 0.5
			trees_keep = 0.1
			desert_plants = 0.85
			desert_plants_keep = 0.4
			oasis = 0.4
			oasis_on_keep = 0.25
			cut_trees = 0.5
			wheat_farm = 0.1
			bridges = 0.9
			--villages
			--adobe,tent,orcish,elven,cottage,human,windmill,stone,tropical,drake,cave,dwarven,hut,cabin,igloo,swamp,merfolk
			inside_villages = {"adobe"}
			outside_villages = {"adobe","tent"}
			--monoliths
			monoliths = 0.15
			monoliths_max_amount = 4
			--mine
			mine = 0.005
			--blacksmith
			blacksmith = 0.2
			blacksmith_armor_golden = 0.9
			--fires
			fire = 0.7
			campfire = 0.5
			burning = 0.9
			--chest
			chest = 0.5
			chest_plain = 0.5
			--skulls
			skulls = 0.06
			skulls_amount = 1
			--lighthouse
			lighthouse = 0.1
			--cloak green
			cloak_green = 0.01
			--armor
			armor = 0.15
			armor_golden = 0.99
			--ruined tent
			if damaged >= 0.8 then
				ruined_tent = 0.05
				ruined_tent_max_amount = 1
			end
		elseif type == "Troll" then
			--events
			trees = 0.3
			trees_keep = 0.03
			cut_trees = 0.3
			mushroom_farm = 0.7
			--villages
			--adobe,tent,orcish,elven,cottage,human,windmill,stone,tropical,drake,cave,dwarven,hut,cabin,igloo,swamp,merfolk
			inside_villages = {"cave"}
			outside_villages = {"cave"}
			inside_villages_chance = 0.2
			--monoliths
			monoliths = 0.001
			monoliths_damaged = 0.5
			monoliths_max_amount = 3
			monoliths_outside = 0.999
			--mine
			mine = 0.1
			mine_damaged = 1
			--dwarven door
			dwarven_door = 0.1
			dwarven_door_damaged = 1
			--nests
			nests_on_keep = 0.99
			--rocks
			rocks = 0.2
			rocks_on_keep = 0.99
			--fires
			fire = 0.5
			campfire = 0.9
			burning = 0.2
			--chest
			chest = 0.01
			chest_plain = 1
			--altar
			altar = 0.01
			--skulls
			skulls = 0.2
			skulls_amount = 1.5
			skulls_on_keep = 0.5
			--orcish flags
			orcish_flags = 0.05
			orcish_flags_amount = 1.4

		end

		if keep_race == "undead" then
			--altar
			altar = math.max(altar, 0.2)
			altar_dark = math.max(altar_dark, 0.9)
		end

		if keep_race == "orc" or keep_race == "troll" then
			--skulls
			skulls = math.max(skulls, 0.1)
			skulls_amount =  math.max(skulls_amount, 1.3)
			--orcish flags
			orcish_flags =  math.max(orcish_flags, 0.1)
			orcish_flags_amount =  math.max(orcish_flags_amount, 1.3)
		end

		if keep_race == "goblin" then
			--villages
			table.insert(outside_villages, "tropical")
		end

		if keep_race == "elf" then
			--cloak green
			cloak_green = math.max(cloak_green, 0.1)
			--armor
			armor = math.max(armor, 0.05)
			armor_golden = math.max(armor_golden, 0.2)
		end

		if keep_race == "loyalists" then
			--armor
			armor = math.max(armor, 0.09)
		end

		if keep_race == "dragon" or keep_race == "wyvern" then
			--nests
			nests = 0.7
			nests_max_amount = 1
			nest_hatched = 0.5
			nest_max_eggs = 1
			--rocks
			rocks = math.max(rocks, 0.5)
		end

		if keep_race == "drake" then
			--villages
			table.insert(inside_villages, "drake")
			table.insert(outside_villages, "drake")
		end

		if keep_race == "gryphon" or keep_race == "falcon" or keep_race == "roc" then
			--nests
			nests = 0.9
			nests_max_amount = 2
			nest_hatched = 0.3
			nest_max_eggs = 3
			rocks = math.max(rocks, 0.3)
		end
		if keep_race == "ant" or keep_race == "spider" or keep_race == "dragonfly" or keep_race == "scorpion" then
			--nests
			nests = 0.9
			nests_max_amount = 4
			nest_hatched = 0.2
			nest_max_eggs = 3
			--rocks
			rocks = math.max(rocks, 0.15)
		end

		altar_dark = math.max(altar_dark, damaged)
		chest_open = math.max(chest_open, damaged)
		if damaged >= 0.8 then
			rubble = math.max(rubble, 0.8)
		end

		if math.random() < rubble then
			rubble = true
			--fires
			burning = 0
			--chest
			chest_plain = 1
		else
			rubble = false
		end

		monoliths_damaged = monoliths_damaged + damaged

		cloak_green = cloak_green * ( 1 - damaged )

		rubble_outside = rubble_outside > math.random()

		--keep there from previous generation
		trees = trees > math.random()
		trees_keep = trees_keep > math.random()
		lilies = lilies > math.random()
		lilies_keep = lilies_keep > math.random()
		desert_plants = desert_plants > math.random()
		desert_plants_keep = desert_plants_keep > math.random()

		--one per castle
		big_tree = big_tree > math.random()
		dead_tree = dead_tree > math.random()
		big_tree_on_keep = big_tree_on_keep > math.random()
		oasis = oasis > math.random()
		oasis_on_keep = oasis_on_keep > math.random()

		--outside castle
		cut_trees = cut_trees > math.random()
		wheat_farm = wheat_farm > math.random()
		mushroom_farm = mushroom_farm > math.random()
		kelp_farm = kelp_farm > math.random()
		bridges = bridges > math.random()

		camp = camp > math.random()

		--monoliths
		monoliths = monoliths > math.random()
		monoliths_damaged = monoliths_damaged > math.random()
		monoliths_outside = monoliths_outside > math.random()
		monoliths_inside = monoliths_inside > math.random()

		--mine
		mine = mine > math.random()
		mine_damaged = math.max(mine_damaged, damaged)

		--dwarven door
		dwarven_door = dwarven_door > math.random()
		dwarven_door_damaged = math.max(dwarven_door_damaged, damaged)

		--nests
		nests = nests > math.random()
		nests_on_keep = nests_on_keep > math.random()

		--rocks
		rocks = rocks > math.random()
		rocks_on_keep = rocks_on_keep > math.random()

		--blacksmith
		blacksmith = blacksmith > math.random()
		blacksmith_gear = blacksmith_gear > math.random()
		blacksmith_armor = blacksmith_armor > math.random()
		blacksmith_barrel = blacksmith_barrel > math.random()
		blacksmith_box = blacksmith_box > math.random()

		--fires (outside and inside)
		fire = fire > math.random()
		campfire = campfire > math.random()

		--chest
		chest = chest > math.random()
		chest_on_keep = chest_on_keep > math.random()

		--altar
		altar = altar > math.random()
		altar_dark = altar_dark > math.random()
		altar_in_water = altar_in_water > math.random()
		altar_outside_castle = altar_outside_castle > math.random()

		--skulls
		skulls = skulls > math.random()
		skulls_amount = randomize_whole_number(skulls_amount,1)
		skulls_on_keep = skulls_on_keep > math.random()

		--orcish_flags
		orcish_flags = orcish_flags > math.random()
		orcish_flags_amount = randomize_whole_number(orcish_flags_amount,1)

		--lighthouse
		lighthouse = lighthouse > math.random()

		--cloak green
		cloak_green = cloak_green > math.random()

		--armor
		armor = armor > math.random()
		armor_golden = armor_golden > math.random()

		--ruined tent
		ruined_tent = ruined_tent > math.random()

		local o,x,y
		local free_keep_tiles,free_castle_tiles = {},{} -- TODO good idea if performance
		local function pop_random_table(...)
			local t = {...}
			local s = 0

			for _, t2 in ipairs(t) do
				s = s + #t2
			end

			if s == 0 then return nil end
			local i = math.random(s)

			for u, t2 in ipairs(t) do
				if i <= #t2 then
					local r = t2[i]
					t2[i] = t2[#t2]
					t2[#t2] = nil
					return r
				end
				i = i - #t2
			end
		end

		for unused, i in ipairs(keep_tiles) do
			o = tile_map[iindex(i, "overlay")]
			if not ((trees_keep and itile_tag_has_any(i, "forest")) or (lilies_keep and (o == "Ewl" or o == "Ewf") ) or (desert_plants_keep and (o == "Edp" or o == "Edpp"))) then
				tile_map[iindex(i, "overlay")] = ""
				table.insert(free_keep_tiles,i)
			end
			tile_map[iindex(i, "item")] = ""
			iupdate_tile_tags(i)
		end

		for unused, i in ipairs(castle_tiles) do
			o = tile_map[iindex(i, "overlay")]
			if not ((trees and itile_tag_has_any(i, "forest")) or (lilies and (o == "Ewl" or o == "Ewf") ) or (desert_plants and (o == "Edp" or o == "Edpp"))) then
				tile_map[iindex(i, "overlay")] = ""
				table.insert(free_castle_tiles,i)
			end
			tile_map[iindex(i, "item")] = ""
			iupdate_tile_tags(i)
		end
		function remove_random_index(t)
			-- Get a random index
			local r = math.random(#t)
			local v = t[r]

			-- Shift all elements after the removed one
			for i = r, #t - 1 do
				t[i] = t[i + 1]
			end
			t[#t] = nil
			return v
		end
		local i
		if big_tree then
			i = pop_random_table(free_castle_tiles, (big_tree_on_keep and free_keep_tiles or nil))
			if i then
				if tile_map[iindex(i, "temperature")] > freeze_point-1 then
					tile_map[iindex(i, "overlay")] = "Fet"
				else
					tile_map[iindex(i, "overlay")] = "Feta"
				end
				iupdate_tile_tags(i)
			end
		end
		if dead_tree then
			i = pop_random_table(free_castle_tiles, (big_tree_on_keep and free_keep_tiles or nil))
			if i then
				if math.random() > 0.8 then
					tile_map[iindex(i, "overlay")] = "Fetd"
				else
					tile_map[iindex(i, "overlay")] = "Feth"
				end
				iupdate_tile_tags(i)
			end
		end
		if oasis then
			i = pop_random_table(free_castle_tiles, (oasis_on_keep and free_keep_tiles or nil))
			if i then
				place_oasis(i)--can be placed close to existing oasis ... TODO we could also place the oasis outside of the castle, next to it
			end
		end

		if rubble then
			for unused, i in ipairs(all_castle_tiles) do
				if tile_map[iindex(i, "overlay")] == "" and tile_map[iindex(i, "item")] == "" and (itile_tag_has_any(i, "camp") or tile_steepness(i) < level_steepness_mountains_min) then
					rubble_tile(i,1)
					iupdate_tile_tags(i)
				end
			end
			if rubble_outside then
				for unused, i in ipairs(adjacent_tiles) do
					if tile_map[iindex(i, "overlay")] == "" and tile_map[iindex(i, "item")] == "" and (itile_tag_has_any(i, "camp") or tile_steepness(i) < level_steepness_mountains_min) then
						rubble_tile(i,1.2)
						iupdate_tile_tags(i)
					end
				end
			end
			--TODO don't ovewrite, under but place on top!

		end

		local function is_flat(i)
			return not itile_tag_has_any(i, "overlay","item","manmade") and itile_tag_has_any(i, "flatland")
		end
		local function is_flat_or_hill(i)
			return not itile_tag_has_any(i, "overlay","item","manmade") and itile_tag_has_any(i, "hill","flatland")
		end
		local function is_water(i) --exluding ice and swamp because doesn't grow in swamps and when water freezes, kelp is underneath
			return not itile_tag_has_any(i, "overlay","item","manmade") and itile_tag_has_any(i, "water")
		end

		--cut trees
		if cut_trees then
			for unused, i in pairs(all_castle_tiles) do
				for unused, i2 in pairs(iget_ring(i,0,math.random(0,2))) do
					if not itile_tag_has_any(i2, "manmade") and itile_tag_has_any(i2, "forest") then
						tile_map[iindex(i2, "overlay")] = ""
						if rubble and rubble_outside then
							rubble_tile(i2,1.2)
						end
						place_tree_stumps(i2)
					end
				end
			end
		end

		local c = 0
		if wheat_farm then --UPDATING TAGS
			local max_c = math.random(1,3)
			local tiles
			if math.random() < 0.5 then
				tiles = shuffle_array(castle_tiles)
			else
				tiles = shuffle_array(keep_tiles)
			end
			for unused, i in ipairs(tiles) do
				if c >= max_c then break end
				for unused, i2 in ipairs(shuffle_array(iget_ring(i,1,1))) do
					if is_flat(i2) and tile_map[iindex(i2, "temperature")] > freeze_point then
						place_grain_farm(i2)
						for unused, i3 in ipairs(iget_ring(i2,1,1)) do
							if math.random() < 0.7 and is_flat(i3) and tile_map[iindex(i3, "temperature")] > freeze_point then
								place_grain_farm(i3)
							end
						end
						c = c + 1
						break --does iterate around different tile instead
					end
				end
			end
		end
		if mushroom_farm then --UPDATING TAGS
			c = 0
			local max_c = math.random(1,4)
			local tiles
			if math.random() < 0.8 then
				tiles = shuffle_array(castle_tiles)
			else
				tiles = shuffle_array(keep_tiles)
			end
			for unused, i in pairs(tiles) do
				if c >= max_c then break end
				for unused, i2 in pairs(shuffle_array(iget_ring(i,1,1))) do
					if is_flat_or_hill(i2) then
						place_mushroom_farm(i2)
						c = c + 1
						break --does iterate around different tile instead
					end
				end
			end
		end
		if kelp_farm then
			c = 0
			local max_c = math.random(1,3)
			local tiles
			if math.random() < 0.6 then
				tiles = shuffle_array(castle_tiles)
			else
				tiles = shuffle_array(keep_tiles)
			end
			for unused, i in pairs(tiles) do
				if c >= max_c then break end
				for unused, i2 in pairs(shuffle_array(iget_ring(i,1,1))) do
					if is_water(i2) then
						place_kelp_farm(i2)
						for unused, i3 in pairs(iget_ring(i2,1,1)) do
							if math.random() < 0.5 and is_water(i3) then
								place_kelp_farm(i3)
							end
						end
						c = c + 1
						break --does iterate around different tile instead
					end
				end
			end
		end
		if bridges then
			c = 0
			local max_c = math.random(1,2)
			local tiles
			if math.random() < 0.5 then
				tiles = shuffle_array(castle_tiles)
			else
				tiles = shuffle_array(keep_tiles)
			end
			for unused, i in pairs(tiles) do
				if c >= max_c then break end
				for unused, i2 in pairs(shuffle_array(iget_ring(i,1,1))) do
					if itile_tag_has_any(i2,"water","swamp","ice") and not itile_tag_has_any(i2, "block_change","manmade")then
						place_bridge(i2,get_dir(i,i2),math.random() < 0.5 and "wood" or "plank", math.random() < damaged,true)
						c = c + 1
						break --does iterate around different tile instead
					end
				end
			end
		end

		--inside_villages_chance = 0
		--TODO villages, do at the absolute beggining of before rubble and things
		local max_c = math.random(0, max_castle_villages)
		local c = 0
		local full_inside, full_outside = inside_villages_chance <= 0, inside_villages_chance >= 1
		::next::
		while c < max_c and not (full_inside and full_outside) do
			if not full_inside and (math.random() < inside_villages_chance or full_outside) then
				for unused, i in ipairs(shuffle_array(all_castle_tiles)) do
					if not itile_tag_has_any(i,"overlay","item","keep","village_adjacent") then
						local type = inside_villages[math.random(1,#inside_villages)]
						local terrain = tile_map[iindex(i, "terrain")]
						if ( terrain ~= "Chs" and terrain ~= "Chw" and terrain ~= "Cm" and terrain ~= "Cme" ) and ( type == "swamp" or type == "merfolk" ) then
							type = inside_villages_dry_fallback
						end
						place_village(i, type, math.random() < damaged,false, false)
						if is_in_playable_area(i) then
							villages_placed = villages_placed + 1
							--TODO add the village distance to castles, for balance (idk how to do it now)
							--TODO if opton is turned on, set this village to this player (so it's already captured)
						end
						c = c + 1
						goto next
					end
				end
				full_inside = true
			else
				if not place_village_by_type(adjacent_tiles_in_range_2,outside_villages[math.random(1,#outside_villages)],math.random() < damaged,false,true,1) then --TODO, iupdate tile tags, when placed outside of map...
					full_outside = true
				else
					c = c + 1
				end
			end
		end

		if camp then
			local castle_condition
			if type == "Aquatic_Encampment" or type == "Aquatic_Castle" then --aquatic castle, if we'd use, not sure whether we want to place them even into swamps
				castle_condition = function(i) return itile_tag_has_any(i,"water","swamp","ice") end
			elseif type == "Sunken_Human" then
				castle_condition = function(i) return itile_tag_has_any(i,"flatland","hill","water","swamp","ice") and tile_map[iindex(i,"water_height")] < level_water_deep_min end
			else
				castle_condition = function(i) return itile_tag_has_any(i,"flatland","hill") end
			end
			local castle_tiles = {}
			local c = 0
			for unused,i2 in ipairs(shuffle_array(adjacent_tiles_in_range_2)) do
				if math.random() < (c+0.8)/camp_size and castle_condition(i2) and ((itile_tag_has_any(i2,"paving") and not itile_tag_has_any(i2,"item","overlay","block_change","camp_adjacent")) or not itile_tag_has_any(i2,"manmade","block_change","camp_adjacent")) then
					if c == camp_size then
						goto finished
					end
					tile_map[iindex(i2,"terrain")] = camp_tile(i2,type,false,math.random() < damaged)
					tile_map[iindex(i2,"item")] = ""
					tile_map[iindex(i2,"overlay")] = ""
					iupdate_tile_tags(i2)
					table.insert(castle_tiles,i2)
					c = c + 1
				end
			end
			for unused,i2 in ipairs(shuffle_array(adjacent_tiles_in_range_3)) do
				if math.random() < c/camp_size and castle_condition(i2) and ((itile_tag_has_any(i2,"paving") and not itile_tag_has_any(i2,"item","overlay","block_change","camp_adjacent")) or not itile_tag_has_any(i2,"manmade","block_change","camp_adjacent")) then
					if c == camp_size then
						goto finished
					end
					tile_map[iindex(i2,"terrain")] = camp_tile(i2,type,false,math.random() < damaged)
					tile_map[iindex(i2,"item")] = ""
					tile_map[iindex(i2,"overlay")] = ""
					iupdate_tile_tags(i2)
					table.insert(castle_tiles,i2)
					c = c + 1
				end
			end
			::finished::
			for unused, i2 in ipairs(castle_tiles) do
				for unused, i3 in ipairs(iget_ring(i2,1,1)) do
					iset_tile_tag(i3,"camp_adjacent",true)
				end
			end
		end

		if monoliths then
			local c = 0
			local max_c = math.random(1, monoliths_max_amount)
			local tiles, seen = {}, {}
			if monoliths_outside then
				tiles = adjacent_tiles_in_range_3
			elseif monoliths_inside then
				tiles = all_castle_tiles
			else
				tiles = all_castle_and_adjacent_tiles
			end
			for unused, i in ipairs(shuffle_array(tiles)) do
				if seen[i] == nil and not itile_tag_has_any(i,"overlay","item","keep","manmade") and tile_map[iindex(i, "water_height")] < level_water_deep_min then
					--TODO addd manmade filter everywhere --not needed,
					for unused, i2 in ipairs(iget_ring(i,1,1)) do
						seen[i2] = true
					end
					place_monolith(i,central_stone_type)
					c = c + 1
					if c == max_c then
						goto finished
					end
				end
			end
			::finished::
		end

		if mine then
			local best
			local max = -1
			for unused,i in ipairs(iget_ring(central_keep,1,3)) do
				if not itile_tag_has_any(i, "overlay","item","manmade","block_change") and tile_map[iindex(i, "water_height")] < level_water_regular_dirt_min and itile_tag_has_any(i,"hill","mountain") then
					if tile_steepness(i) > max then
						max = tile_steepness(i)
						best = i
					end
				end
			end
			if best ~= nil then
				place_dwarven_building(best,"mine",mine_damaged)
			end
		end

		if dwarven_door then
			local best
			local max = -1
			for unused,i in ipairs(iget_ring(central_keep,1,3)) do
				if not itile_tag_has_any(i, "overlay","item","manmade","block_change") and tile_map[iindex(i, "water_height")] < level_water_regular_dirt_min and itile_tag_has_any(i,"hill","mountain") then
					if tile_steepness(i) > max then
						max = tile_steepness(i)
						best = i
					end
				end
			end
			if best ~= nil then
				place_dwarven_building(best,"door",dwarven_door_damaged)
			end
		end

		--nests
		if nests and nests_max_amount > 0 then
			local c = 0
			local max_c = math.random(1, nests_max_amount)
			for unused, i in ipairs(shuffle_array(all_castle_and_adjacent_tiles)) do
				if tile_map[iindex(i, "overlay")] == "" and tile_map[iindex(i, "item")] == "" and not (itile_tag_has_any(i, "keep") and not nests_on_keep) and not itile_tag_has_any(i,"water","swamp","ice") then
					--TODO or can be placed over the tile, don't overwrite
					local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
					if nest_hatched > math.random() then
						tile_map[iindex(i, "item")] = "scenery/nest-hatched-1.png"..flip
					else
						tile_map[iindex(i, "item")] = "scenery/nest-"..math.random(0, nest_max_eggs)..".png"..flip
					end
					iupdate_tile_tags(i)
					c = c + 1
					if c == max_c then
						goto finished
					end
				end
			end
			::finished::
		end

		--rocks
		if rocks and rocks_max_amount > 0 then
			local c = 0
			local max_c = math.random(1, rocks_max_amount)
			for unused,i in ipairs(shuffle_array(all_castle_and_adjacent_tiles_in_range_2)) do
				if tile_map[iindex(i, "overlay")] == "" and tile_map[iindex(i, "item")] == "" and not (itile_tag_has_any(i, "keep") and not rocks_on_keep) and not itile_tag_has_any(i,"mountain") then
					--TODO or can be placed over the tile, don't overwrite
					place_rock(i,central_stone_type)
					iset_tile_tag(i,"manmade",true)
					c = c + 1
					if c == max_c then
						goto finished
					end
				end
			end
			::finished::
		end

		if blacksmith then
			for unused,i in ipairs(shuffle_array(all_castle_and_adjacent_tiles)) do
				local center = i
				if tile_map[iindex(i, "overlay")] == "" and tile_map[iindex(i, "item")] == "" and (itile_tag_has_any(i, "castle") or not itile_tag_has_any(i, "manmade","water","swamp","ice","mountain")) and not itile_tag_has_any(i, "keep") then
					--TODO or can be placed over the tile, don't overwrite
					place_blacksmith_gear(i,blacksmith_gear)

					local candidates = {}
					for unused, i2 in ipairs(iget_ring(i,1,1)) do
						if not itile_tag_has_any(i2, "overlay","item","manmade","water","swamp","ice","mountain") then
							table.insert(candidates,i2)
						end
					end
					for unused, i2 in ipairs(castle_tiles) do
						if not itile_tag_has_any(i2, "overlay","item") and ihex_distance(i,i2) <= 2 then
							table.insert(candidates,i2)
						end
					end
					shuffle_array(candidates)
					local c = 0
					local max_c = #candidates
					if c == max_c then goto found else c = c + 1 end

					if blacksmith_armor then
						place_armor(candidates[c], blacksmith_armor_golden > math.random())
						if c == max_c then goto found else c = c + 1 end
					end
					if blacksmith_barrel then
						for iter = 1,math.random(1, blacksmith_barrel_max_amount) do
							place_barrel(candidates[c],blacksmith_barrel_stack > math.random())
							if c == max_c then goto found else c = c + 1 end
						end
					end
					if blacksmith_box then
						for iter = 1,math.random(1, blacksmith_box_max_amount) do
							place_box(candidates[c],blacksmith_box_stack > math.random())
							if c == max_c then goto found else c = c + 1 end
						end
					end
					goto found
				end
			end
			::found::
		end

		if fire then
			c = 0
			local max_c = 1
			if not campfire then
				max_c = math.random(1,2)
			end
			local tiles
			if math.random() < 0.85 then
				tiles = shuffle_array(castle_tiles)
			else
				tiles = shuffle_array(keep_tiles)
			end
			for unused,i in pairs(tiles) do
				if c >= max_c then break end
				for unused,i2 in pairs(shuffle_array(iget_ring(i,1,1))) do
					if not itile_tag_has_any(i2, "item","overlay","keep","water","swamp","ice","mountain") then --TODO fire on camp keep
						c = c + 1
						if campfire then
							place_campfire(i2,burning > math.random())
						else
							place_brazier(i2,burning > math.random())
							if c < max_c then
								--TODO PLACE ONLY IN THE SAME LEVEL(all braziers either iside or outside of castle)... not big issue tho
							end
						end

						break --does iterate around different tile instead
					end
				end
			end
		end

		if chest then
			c = 0
			local max_c = 1
			local tiles
			if math.random() < 0.1 then
				tiles = shuffle_array(castle_tiles)
			else
				tiles = shuffle_array(keep_tiles)
			end
			for unused,i in pairs(tiles) do
				if c >= max_c then break end
				for unused,i2 in pairs(shuffle_array(iget_ring(i,1,1))) do
					if (not itile_tag_has_any(i2, "keep") or chest_on_keep) and not itile_tag_has_any(i2, "overlay","item","water","swamp","ice","mountain") then
						c = c + 1
						local p = chest_plain > math.random()
						local plain = p and "-plain" or ""
						local open = chest_open > math.random() and "-open" or (p and "-closed" or "") --plain chest are named as -closed, regular is just chest
						local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
						tile_map[iindex(i2, "item")] = "items/chest"..plain..open..".png"..flip
						iupdate_tile_tags(i2)
						iset_tile_tag(i2,"manmade",true)
						break --does iterate around different tile instead
					end
				end
			end
		end

		if altar then
			local tiles
			if math.random() < 0.5 then
				tiles = shuffle_array(castle_tiles)
			else
				tiles = shuffle_array(keep_tiles)
			end
			for unused,i in pairs(tiles) do
				for unused,i2 in pairs(shuffle_array(iget_ring(i,1,1))) do
					if not itile_tag_has_any(i2, "keep") and (itile_tag_has_any(i2, "camp") or altar_outside_castle) and not itile_tag_has_any(i2, "overlay","item","water","swamp","ice","mountain") then
						place_altar(i2,altar_dark)
						goto found
					end
				end
			end
			::found::
		end

		if skulls and skulls_amount > 0 then
			local max_c = skulls_amount
			local c = 0
			local seen = {}
			for unused,i in ipairs(shuffle_array(all_castle_and_adjacent_tiles_in_range_2)) do
				if seen[i] == nil and (not itile_tag_has_any(i, "keep") or skulls_on_keep) and not itile_tag_has_any(i, "overlay","item","water","swamp","ice","mountain") then
					place_skulls(i)
					--TODO submerge (in water castle) and place on top
					c = c + 1
					seen[i] = true
					for unused,i2 in ipairs(iget_ring(i,1,1)) do
						seen[i2] = true
					end
					if c >= max_c then goto found end
				end
			end
			::found::
		end

		if orcish_flags then
			local max_c = orcish_flags_amount
			local c = 0
			local seen = {}
			for unused,i in ipairs(shuffle_array(all_castle_and_adjacent_tiles_in_range_2)) do
				if seen[i] == nil and not itile_tag_has_any(i, "overlay","item","water","swamp","ice","mountain") then
					place_orcish_flag(i)
					--TODO submerge (in water castle) and place on top
					c = c + 1
					seen[i] = true
					for unused,i2 in ipairs(iget_ring(i,1,1)) do
						seen[i2] = true
					end
					if c >= max_c then goto found end
				end
			end
			::found::
		end

		if lighthouse then
			for unused,i in ipairs(shuffle_array(castle_tiles)) do
				if not itile_tag_has_any(i, "overlay","item","lighthouse_close") then	--TODO check just for free castle tiles (even with rubble)
					for unused, i2 in ipairs(shuffle_array(iget_ring(i,1,1))) do
						if itile_tag_has_any(i2, "water","ice") then
							place_lighthouse(i)
							goto found
						end
					end
				end
			end
			::found::
		end

		if cloak_green then
			for unused,i in ipairs(shuffle_array(keep_tiles)) do
				for unused,i2 in ipairs(shuffle_array(iget_ring(i,1,1))) do
					if not itile_tag_has_any(i2, "overlay","item","keep") and itile_tag_has_any(i2, "camp") then	--TODO check just for free castle tiles (even with rubble)
						local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
						tile_map[iindex(i2, "item")] = "items/cloak-green.png"..flip -- TODO don't overwrite
						iupdate_tile_tags(i2)
						iset_tile_tag(i2,"manmade",true)
						goto found
					end
				end
			end
			::found::
		end

		--armor
		if armor then
			for unused,i in ipairs(shuffle_array(keep_tiles)) do
				for unused,i2 in ipairs(shuffle_array(iget_ring(i,1,1))) do
					if not itile_tag_has_any(i2, "overlay","item","keep") and itile_tag_has_any(i2, "camp") then	--TODO check just for free castle tiles (even with rubble)
						local image = armor_golden and "items/armor-golden.png" or "items/armor.png"
						local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
						tile_map[iindex(i2, "item")] = image..flip -- TODO don't overwrite
						iupdate_tile_tags(i2)
						iset_tile_tag(i2,"manmade",true)
						goto found
					end
				end
			end
			::found::
		end

		--ruined tent
		if ruined_tent and ruined_tent_max_amount then
			--TODO in adjacent tiles also, not on water/swamp
		end

		-- free_tiles = {}
		-- for i,l in pairs(castle) do
		-- 	x,y = l.x,l.y
		-- 	o = overlay_map[x][y]
		-- 	i = item_map[x][y]
		-- 	if not ((trees and forest_map[x][y] ~= "") or (lilies and (o == "Ewl" or o == "Ewf") ) or (desert_plants and (o == "Edp" or o == "Edpp"))) then
		-- 		overlay_map[x][y] = ""
		-- 		table.insert(free_tiles,l)
		-- 	end
		-- 	item_map[x][y] = ""
		-- end

		--keep trees
		--remove trees around castle
		--place farms around castle, on flatland (kelp, mushrooms big and farms, fields)
		--place little bridges
		--keep oasis,desert plants,desert plants with bones, lilies and kelp

		--generate big tree, oasis
		--generate campfires, brazier and torches
		--place rubble
		--place items
		--place small embelishments (seashells, stones, sandrifts,small mushrooms,flowers)

	end

	local function reduce_candidate_values_near(i,candidate_list) --INDEX!
		--We dont want team members to be too near each other, but we do want some closeness
		local d=0
		for i2,candidate in pairs(candidate_list) do
			d=ihex_distance(i, candidate[2])
			if d<8*map_side_scale then --Very close, stay away!
				candidate_list[i2][1]=candidate_list[i2][1]-(100-(d/map_side_scale)*10)
			elseif d<16*map_side_scale then --Somewhat too close
				candidate_list[i2][1]=candidate_list[i2][1]-(3-(d/map_side_scale)/8)
			else --Come a bit closer please
				candidate_list[i2][1]=candidate_list[i2][1]+2/(d/map_side_scale)
			end
		end
		return candidate_list
	end

	do --pick locations for bases --INDEX!
		for iter=1,#team_1_data do
			table.sort(team_1_candidates, function(a, b) return a[1]>b[1] end)
			local i = team_1_candidates[1][2]
			local x,y = index_to_coords(i) --TODO remove this one once roads are also index-based
			team_1_data[iter]["camp_location"]={x=x,y=y,i=i} --TODO remove this one once roads are also index-based
			for unused,i2 in ipairs(iget_ring(i,0,1)) do
				if not itile_tag_has_any(i2,"block_change") then
					iset_tile_tag(i2,"block_change",true) --temporal block change, will be lifter later, yes this is bit hacky
					iset_tile_tag(i2,"castle_tmp_block_change",true)
				end
			end
			side[team_1_data[iter].side_number].keep ={x=x,y=y,i=i} --TODO remove this one once roads are also index-based
			reduce_candidate_values_near(team_1_candidates[1][2],team_1_candidates)
		end

		for iter=1,#team_2_data do
			table.sort(team_2_candidates, function(a, b) return a[1]>b[1] end)
			local i = team_2_candidates[1][2]
			local x,y = index_to_coords(i) --TODO remove this one once roads are also index-based
			team_2_data[iter]["camp_location"]={x=x,y=y,i=i}
			for unused,i2 in ipairs(iget_ring(i,0,1)) do
				if not itile_tag_has_any(i2,"block_change") then
					iset_tile_tag(i2,"block_change",true)--temporal block change, will be lifter later, yes this is bit hacky
					iset_tile_tag(i2,"castle_tmp_block_change",true)
				end
			end
			side[team_2_data[iter].side_number].keep = {x=x,y=y,i=i}
			reduce_candidate_values_near(team_2_candidates[1][2],team_2_candidates)
		end

		for iter=1,number_of_sides do
			generate_keep(side[iter].keep.i,CASTLE_SIZE)
		end
	end
end

local function create_roads()
	roads_multiplier=math.floor(roads_multiplier)
	if roads_multiplier==0 then
		return
	end

	--vars
	local road_cost_map={}
	local road_distort_cost_map={}
	local cost=0
	local list_of_friendly_roads={}
	local list_of_hostile_roads={}
	local distance=0
	local path={}
	local road_count=0
	local distorted_locations={}

	local function increase_if_no_land_adjacant(x,y)
		local land_distance_factor=100
		for i,adj_tile in ipairs(get_ring({x=x,y=y},1,1)) do
			if tile_map[index(adj_tile.x, adj_tile.y, "water_height")] < level_water_mud_min then
				land_distance_factor=1
				break
			end
		end
		if land_distance_factor==100 then
			for i,adj_tile in ipairs(get_ring({x=x,y=y},2,2)) do
				if tile_map[index(adj_tile.x, adj_tile.y, "water_height")] < level_water_mud_min then
					land_distance_factor=3
					break
				end
			end
		end
		if land_distance_factor==100 then
			for i,adj_tile in ipairs(get_ring({x=x,y=y},3,3)) do
				if tile_map[index(adj_tile.x, adj_tile.y, "water_height")] < level_water_mud_min then
					land_distance_factor=10
					break
				end
			end
		end
		if land_distance_factor==100 then
			for i,adj_tile in ipairs(get_ring({x=x,y=y},4,4)) do
				if tile_map[index(adj_tile.x, adj_tile.y, "water_height")] < level_water_mud_min then
					land_distance_factor=30
					break
				end
			end
		end

		return land_distance_factor
	end

	do --populate road_cost_map
		for x = 0, map_width + 1 do
			road_cost_map[x]={}
			road_distort_cost_map[x]={}
			for y = 0, map_height + 1 do
				local tags=tile_tags(x,y)
				road_distort_cost_map[x][y]=1
				if tags.camp or tags.road or tags.bridge then
					cost=1
				elseif tags.block_change then
					cost=99
				elseif tile_map[index(x, y, "overlay")]=="Xm" then --impassable
					cost=30
				elseif tile_map[index(x, y, "water_height")] >= level_water_deep_min then
					cost=22*increase_if_no_land_adjacant(x,y)
				elseif tags.mountain then
					cost=20
				elseif tags.water or tags.ice then
					cost=18*increase_if_no_land_adjacant(x,y)
				elseif tags.swamp then
					cost=14*increase_if_no_land_adjacant(x,y)
				elseif tags.hill then
					cost=7
				elseif tags.beach or tags.desert then
					cost=5
				elseif tags.snow then
					cost=3.5
				else
					cost=3
				end
				if tags.forest then
					cost=cost+2
				end

				do--more cost if near map edge
					local min_distance = math.min(x, map_width+1-x, y, map_height+1-y)
					if min_distance < 4 then
						cost = cost * (4 - min_distance)
					end
				end

				road_cost_map[x][y]=cost
			end
		end
	end

	do--Place some primer natural roads that goes from map edge to map edge
		local path={}
		local cost={}

		local function get_road_path_from_edge_to_edge(side)

			--Vars
			local goal_reached_tile={}
			local cheapest_road_map={}
			local final_road_path={}
			local changed_tiles={}
			local new_changed_tiles={}
			local lowest_goal_value_found=math.huge
			for x=0,map_width+1,1 do
				cheapest_road_map[x]={}
			end
			local total_cost=0

			local function update_adjacant(x,y)
				local own_cost=cheapest_road_map[x][y]
				local other_old_cost=0
				local other_added_cost=0
				for i,adj_tile in ipairs(get_ring({x=x,y=y},1,1)) do
					other_old_cost=cheapest_road_map[adj_tile.x][adj_tile.y] or math.huge
					if own_cost<other_old_cost then
						local tags=tile_tags(adj_tile.x,adj_tile.y)
						other_added_cost=road_cost_map[adj_tile.x][adj_tile.y]
						if (other_added_cost+own_cost)<other_old_cost then
							cheapest_road_map[adj_tile.x][adj_tile.y]=(other_added_cost+own_cost)
							table.insert(new_changed_tiles,{x=adj_tile.x,y=adj_tile.y})
							if adj_tile.x==goal.x and adj_tile.y==goal.y and cheapest_road_map[adj_tile.x][adj_tile.y]<lowest_goal_value_found then
								lowest_goal_value_found=cheapest_road_map[adj_tile.x][adj_tile.y]
							end
						end
					end
				end
			end

			local function get_cost(x,y)
				local cost=road_cost_map[x][y]
				local tags=tile_tags(x,y)
				if tags.camp then
					cost=99 --Avoid castles for these roads
				end
				return cost
			end

			do --iterate to fill out and update cheapest_road_map until goal is reached
				local queue=create_priority_queue()
				if side==1 then --fill out starting tiles, side 1 is the top side
					for i=0,map_width+1 do
						cheapest_road_map[i][0]=get_cost(i,0)
						queue.insert({x=i,y=0},cheapest_road_map[i][0])
					end
				elseif side==2 then -- side 1 is the left side
					for i=0,map_height+1 do
						cheapest_road_map[0][i]=get_cost(0,i)
						queue.insert({x=0,y=i},cheapest_road_map[0][i])
					end
				end

				while not queue.empty() do
					local tile,cost=queue.pop()
					if side==1 and tile.y==map_height+1 then
						goal_reached_tile={x=tile.x,y=tile.y}
						total_cost=cheapest_road_map[tile.x][tile.y]
						break -- goal reached
					elseif side==2 and tile.x==map_width+1 then
						goal_reached_tile={x=tile.x,y=tile.y}
						total_cost=cheapest_road_map[tile.x][tile.y]
						break -- goal reached
					end
					for _, adj_tile in ipairs(get_ring(tile, 1, 1)) do
						local ax,ay=adj_tile.x,adj_tile.y
						local new_cost=cost+get_cost(ax,ay)
						if new_cost < (cheapest_road_map[ax][ay] or math.huge) then
							cheapest_road_map[ax][ay] = new_cost
							queue.insert({x = ax, y = ay}, new_cost)
						end
					end
				end

			end

			do--Build final road path
				local tile=goal_reached_tile
				local lowest_val=0
				table.insert(final_road_path,tile)
				road_cost_map[tile.x][tile.y]=1 --New cost for placing new roads/bridges here.
				while true do
					lowest_val=math.huge
					for i,adj_tile in ipairs(get_ring({x=tile.x,y=tile.y},1,1)) do
						if cheapest_road_map[adj_tile.x][adj_tile.y] and cheapest_road_map[adj_tile.x][adj_tile.y]<=lowest_val then
							if cheapest_road_map[adj_tile.x][adj_tile.y]<lowest_val or math.random()>0.5 then --Randomly pick between options if they have the same cost
								lowest_val=cheapest_road_map[adj_tile.x][adj_tile.y]
								tile={x=adj_tile.x,y=adj_tile.y}
							end
						end
					end
					table.insert(final_road_path,tile)
					road_cost_map[tile.x][tile.y]=1 --New cost for placing new roads/bridges here.
					if side==1 and tile.y==0 then
						goal_reached_tile={x=tile.x,y=tile.y}
						return final_road_path, total_cost
					elseif side==2 and tile.x==0 then
						goal_reached_tile={x=tile.x,y=tile.y}
						return final_road_path, total_cost
					end
				end
			end
		end

		if roads_multiplier>0 and math.random()>1/(roads_multiplier+1) then
			local sidefirst=math.random(1,2)
			local sidesecond=3-sidefirst
			path,cost=get_road_path_from_edge_to_edge(sidefirst)
			if (sidefirst==1 and cost<15*map_height) or (sidefirst==2 and cost<15*map_width) then
				road_count=road_count+1
				road_data[road_count]={alignment="neutral"}
				place_road_and_update(path,road_count,0.99)
			end
			path,cost=get_road_path_from_edge_to_edge(sidesecond)
			if (sidesecond==1 and cost<13*map_height) or (sidesecond==2 and cost<13*map_width) then
				road_count=road_count+1
				road_data[road_count]={alignment="neutral"}
				place_road_and_update(path,road_count,0.99)
			end
		end
	end

	local function update_distort_map(reset)
		if reset then
			for x = 0, map_width + 1 do
				for y = 0, map_height + 1 do
					road_distort_cost_map[x2][y2]=1
				end
			end
			return
		end

		--vars
		local distance=0
		local radius=0
		local x=0
		local y=0

		--Apply cost distortion
		for i, road in ipairs(road_data) do
			for j=1,3 do
				if math.random()>0.3 then
					if j==1 then
						x=road.middle_location.x
						y=road.middle_location.y
						radius=math.min(10 * map_side_scale, road.length / 3)
						radius=math.floor(radius/(roads_multiplier/2-0.5))
					elseif j==2 then
						x=road.near_start_location.x
						y=road.near_start_location.y
						radius=math.min(15 * map_side_scale, road.length / 2)
						radius=math.floor(radius/(roads_multiplier/2-0.5))
					else
						x=road.near_end_location.x
						y=road.near_end_location.y
						radius=math.min(10 * map_side_scale, road.length / 3)
						radius=math.floor(radius/(roads_multiplier/2-0.5))
					end
					if not distorted_locations[x..","..y] then
						distorted_locations[x..","..y]=true
						for x2 = 0, map_width + 1 do
							for y2 = 0, map_height + 1 do
								distance=math.sqrt(((x-x2)*0.95)^2 + ((y-y2))^2)
								if distance<radius then
									road_distort_cost_map[x2][y2]=road_distort_cost_map[x2][y2]+((radius-distance)^(roads_multiplier+2))/(radius^(roads_multiplier))
								end
							end
						end
					end
				end
			end
		end

	end

	do--Get a list of road connections to make between hostiles
		local distance=0
		for i,side_1 in ipairs(team_1_data) do
			for j,side_2 in ipairs(team_2_data) do
				distance=hex_distance(side_1.camp_location, side_2.camp_location)
				table.insert(list_of_hostile_roads, {distance=distance, location_1=side_1.camp_location, location_2=side_2.camp_location})
			end
		end
		table.sort(list_of_hostile_roads, function(a, b) return a.distance>b.distance end)
	end

	do--Get a list of road connections to make between friendlies
		local list_of_friendly_roads={}
		local distance=0
		for i,side_1 in ipairs(team_1_data) do
			for j,side_2 in ipairs(team_1_data) do
				if i<j then --prevent same path from being added more than once
					distance=hex_distance(side_1.camp_location, side_2.camp_location)
					table.insert(list_of_friendly_roads, {distance=distance, location_1=side_1.camp_location, location_2=side_2.camp_location})
				end
			end
		end
		for i,side_1 in ipairs(team_2_data) do
			for j,side_2 in ipairs(team_2_data) do
				if i<j then --prevent same path from being added more than once
					distance=hex_distance(side_1.camp_location, side_2.camp_location)
					table.insert(list_of_friendly_roads, {distance=distance, location_1=side_1.camp_location, location_2=side_2.camp_location})
				end
			end
		end
		table.sort(list_of_hostile_roads, function(a, b) return a.distance>b.distance end)
	end

	for i=1,roads_multiplier do --get path, place roads, distort cost map
		local push_good_road=0.8
		if i>1 then
			push_good_road=0.2
		end
		if i>1 then
			update_distort_map()
		end

		--Create road between hostiles, longest first
		for j=1,#list_of_hostile_roads do
			road_count=road_count+1
			road_data[road_count]={alignment="hostile"}
			distance=hex_distance(list_of_hostile_roads[j].location_1, list_of_hostile_roads[j].location_2)
			path=get_road_path(list_of_hostile_roads[j].location_1, list_of_hostile_roads[j].location_2, road_cost_map, road_distort_cost_map, true)
			place_road_and_update(path,road_count,push_good_road)
		end

		--Create road between friendlies, longest first
		for j=1,#list_of_friendly_roads do
			road_count=road_count+1
			road_data[road_count]={alignment="friendly"}
			distance=hex_distance(list_of_friendly_roads[j].location_1, list_of_friendly_roads[j].location_2)
			path=get_road_path(list_of_friendly_roads[j].location_1, list_of_friendly_roads[j].location_2, road_cost_map, road_distort_cost_map, true)
			place_road_and_update(path,road_count,push_good_road/2)
		end
	end
end

local village_ruined_factor = { --TODO when graphics are added, remove
	tent = 		0,--2.0,
	hut = 		0,--2.0,
	igloo = 	0,--2.0,
	swamp = 	0,--2.0,
	adobe = 	0,--1.8,
	tropical = 	1.6,
	cabin = 	0,--1.5,
	orcish = 	1.4,
	cottage = 	1.2,
	human = 	0,--1.0,
	windmill = 	0,--0.9,
	drake = 	0,--0.8,
	stone = 	0.7,
	elven = 	0,--0.7,
	dwarven = 	0,--0.7,
	merfolk = 	0.7,
	cave = 		0--0.7
}

local village_damaged_factor = {
	tent = 		2.0,
	hut = 		2.0,
	swamp = 	2.0,
	tropical = 	2.0,
	adobe = 	2.0,
	igloo = 	2.0,
	cabin = 	1.8,
	windmill = 	1.6,
	orcish = 	1.4,
	cottage = 	1.2,
	human = 	1.0,
	drake = 	0.9,
	stone = 	0.8,
	cave = 		0.8,
	merfolk = 	0.7,
	elven = 	0.7,
	dwarven = 	0.7
}

local function place_villages()
	local max_c = 30
	if villages_count == max_c then goto finished end

	local orc_troll_share = 0.35
	local orc_goblin_share = 0.2

	local human_town_share = 0.3
	local human_windmill_share = 0.2

	local race,race_index
	local damaged
	local ruined

	local races = {"human", "drake", "orc", "elf", "dwarf"}
	local races_number = #races
	local races_length = 3
	local races_weights = {} 	-- default
	-- races_weights = {0,0,0,0,1}	--debug
	local races_ruined = {0.01,0.01,0.01,0.01,0.01}		-- default --TODO maybe increase it?
	local races_damaged = {0.05,0.05,0.05,0.05,0.05}	-- default
	local races_tile_length = races_length * races_number

	--comment to debug a certain race
	do--set race quanity
		local avaible_races = {}
		for iter = 1,races_number do
			avaible_races[iter] = iter
		end
		local function get_random_race()
			local l = #avaible_races
			local i = math.random(1,#avaible_races)
			local race = avaible_races[i]
			avaible_races[i] = avaible_races[l]
			avaible_races[l] = nil
			return race
		end

		local main_race = get_random_race()

		--ONE RACE
		if math.random() < 0.3 then
			if math.random() < 0.5 then
				for race = 1, races_number do
					if race == main_race then
						races_weights[race] = 1
					else
						races_weights[race] = 0
					end
				end
			else
				local main_raceq = math.random()/5 + 0.8
				local second_race = get_random_race()
				for race = 1, races_number do
					if race == main_race then
						races_weights[race] = main_raceq
					elseif race == second_race then
						races_weights[race] = 1 - main_raceq
						races_ruined[race] = 1
					else
						races_weights[race] = 0
					end
				end
			end
		else
			local main_raceq = math.random()* 0.4 + 0.4
			local second_race = get_random_race()
			local second_raceq = math.min(1 - main_raceq, math.random()*0.25 + 0.2)
			local third_race = get_random_race()
			local third_raceq = 1 - main_raceq - second_raceq
			local third_race_ruined = false
			if math.random() < 0.8 then
				third_race_ruined = true
			end
			for race = 1, races_number do
				if race == main_race then
					races_weights[race] = main_raceq
				elseif race == second_race then
					races_weights[race] = second_raceq
				elseif race == third_race then
					races_weights[race] = third_raceq
					if third_race_ruined then
						races_ruined[race] = 1
					end
				else
					races_weights[race] = 0
				end
			end
		end
	end

	for i = 1, #races_weights do
		std_print("race "..races[i].." has weigth: "..races_weights[i])
	end
	local race_map = {}
	local i = 1
	for iter = 1, all_tiles_count do
		for iter2, unused in ipairs(races) do
			race_map[i] = races_weights[iter2]
			i = i + 1
			race_map[i] = races_ruined[iter2]
			i = i + 1
			race_map[i] = races_damaged[iter2]
			i = i + 1
		end
	end
	local race_condition = {
		-- human
		function(i) return true end,
		-- drake
		function(i)
			if itile_tag_has_any(i,"mountain","hill","desert") then
				return true
			elseif itile_tag_has_any(i,"water") and math.random() < 0.9 or itile_tag_has_any(i,"swamp","ice") and math.random() < 0.5 then
				return false
			end
			return math.random() < 0.7
		end,
		-- orc
		function(i)
			if itile_tag_has_any(i,"mountain") and math.random() < 0.1 or itile_tag_has_any(i,"water") and math.random() < 0.85 or itile_tag_has_any(i,"desert") and math.random() < 0.3 then --less mountain and water villages -> naga is in swamps
				return false
			end
			return true
		 end,
		-- elf
		function(i)
			if itile_tag_has_any(i,"mountain") then
				return false
			end
			if itile_tag_has_any(i,"water","swamp","ice") then
				return tile_map[iindex(i, "water_height")] >= level_water_shallow_min or math.random() < 0.2
			end
			local c = 0
			for unused,i2 in ipairs(iget_ring(i,0,2)) do
				if itile_tag_has_any(i2,"forest") or itile_tag_has_any(i2,"water") and tile_map[iindex(i2, "water_height")] >= level_water_shallow_min then
					c = c + 1
				end
			end
			return math.random() < 0.05 + c/12
		end,
		--dwarf
		function(i)
			if itile_tag_has_any(i,"mountain","hill") then
				return true
			end
			if itile_tag_has_any(i,"water","swamp","ice") and math.random() > 0.02 or itile_tag_has_any(i,"desert") and math.random() > 0.1 then
				return false
			end
			return math.random() < 0.1
		end
	}

	local function race_map_weight_add(i,race,add)
		local first = (i - 1) * races_tile_length + 1
		local j = first
		local edited = first + (race - 1) * races_length
		local old = race_map[edited]
		local new = math.min(old + add,1) --negative values don't make sence
		race_map[edited] = new
		if old == 1 then
			local change = (1 - new)/(races_number - 1)
			for race2 = 1,races_number do
				if race ~= race2 then
					race_map[j] = race_map[j] + change
				end
				j = j + races_length
			end
		else
			local change = (1 - new) / (1 - old)
			for race2 = 1,races_number do
				if race ~= race2 then
					race_map[j] = race_map[j] * change
				end
				j = j + races_length
			end
		end
	end

	for unused, i in ipairs(shuffle_array(all_tiles)) do
		if not itile_tag_has_any(i, "block_change","manmade","village_adjacent","camp_adjacent") then
			local r = math.random()
			local race_map_index = (i - 1) * races_tile_length + 1
			local iter = 0
			::next_race::
			r = r - race_map[race_map_index]
			-- std_print(r,race_map[race_map_index])
			iter = iter + 1
			if r <= 0 then
				race_index = iter
				race = races[race_index]
			else
				race_map_index = race_map_index + races_length
				goto next_race
			end
			-- std_print("choosen: "..races[race_index])
			if not race_condition[race_index](i) then
				goto next_tile
			end

			local flat,hill,mountain,forest,water,swamp,snow,desert = 0,0,0,0,0,0,0,0
			local d
			local center_dry,center_snow,center_desert = true,false,false
			local max_dist = 3
			local terrain = ""

			if itile_tag_has_any(i,"mountain") then
				terrain = "mountain"
			elseif itile_tag_has_any(i,"hill") then
				terrain = "hill"
			else
				local water_height = tile_map[iindex(i, "water_height")]
				if water_height >= level_water_mud_min and itile_tag_has_any(i,"water","ice","swamp") then
					center_dry = false
				elseif water_height >= level_water_deep_min then
					terrain = "deep_water"
				end
			end
			if itile_tag_has_any(i,"snow","ice") then
				center_snow = true
			end
			if itile_tag_has_any(i,"desert") then
				center_desert = true
			end

			for iter,i2 in ipairs(iget_ring(i,0,max_dist)) do
				d = (max_dist + 1 -ihex_distance(i,i2))

				local water_height = tile_map[iindex(i2, "water_height")]
				if water_height < level_water_mud_min then
					if itile_tag_has_any(i2, "flatland") then
						flat = flat	+ d
					elseif itile_tag_has_any(i2, "hill") then
						hill = hill + d
					elseif itile_tag_has_any(i2, "mountain") then
						mountain = mountain + d
					end
					if itile_tag_has_any(i2, "forest") then
						forest = forest + d
					end
				elseif water_height < level_water_ford_min then
					swamp = swamp + d
				else
					water = water + d
				end
				if itile_tag_has_any(i2,"snow","ice") then
					snow = snow + d
				end
				if tile_map[iindex(i2, "soil_moisture")] < level_moisture_desert_max then
					desert = desert + d
				end
			end
			local type
			if not center_dry then
				if terrain == "deep_water" or water > swamp then
					type = "merfolk"
				else
					type = "swamp"
				end
			else
				if race == "human" then
					if desert * 2 > flat then
						type = "adobe"
					else
						if terrain == "mountain" then
							type = "stone"
						elseif forest * 3 > flat then
							type = "cabin"
						elseif hill * 3 + mountain * 3 > flat then
							if hill < mountain * 2 then
								type = "stone"
							else
								type = "hut"
							end
						elseif human_town_share > math.random() then
							type = "human"
						elseif human_windmill_share > math.random() then
							type = "windmill"
						else
							type = "cottage"
						end
					end
				elseif race == "elf" then
					if desert * 2 > flat + forest then
						type = "adobe"
					else
						type = "elven"
					end
				elseif race == "orc" then
					if terrain == "mountain" or terrain == "hill" and orc_troll_share > math.random() or orc_troll_share * 0.15 > math.random() then
						type = "cave"
					elseif orc_goblin_share > math.random() then
						type = "tropical"
					else
						type = "orcish"
					end
				elseif race == "drake" then
					type = "drake"
				elseif race == "dwarf" then
					type = "dwarven"
				end
			end

			ruined = math.random() < village_ruined_factor[type] * race_map[race_map_index + 1]
			damaged = ruined or math.random() < village_damaged_factor[type] * race_map[race_map_index + 2]
			place_village(i,type,damaged,ruined,true)
			local influence_distance = 5
			local influence_factor = 0.7
			for iter = 1, influence_distance do
				local add = influence_factor * (influence_distance - iter + 1)/influence_distance
				for unused, i2 in ipairs(iget_ring(i,iter,iter)) do
					race_map_weight_add(i2,race_index,add)
				end
			end
			if villages_count >= max_c then
				std_print("total tiles: ".. all_tiles_count.."   Villages tiles iterated: "..unused)
				goto finished
			end
		end
		::next_tile::
	end
	std_print("WARNING!!! total tiles: ".. all_tiles_count.."   Villages tiles iterated: ".."ALL")
	::finished::
end

local function generate_manmade_scenery()--fully converted to i

	--TODO highest category: volcano/impassable_mountain/oasis -> no items on top of them

	--Lighthouse
	local max_c = randomize_whole_number(seawater_terrain_goal/300,1)	--TODO change the factor
	if max_c > 0 then
		local c = 0
		local score_map = {}
		for i = 1, all_tiles_count do
			score_map[i] = tile_map[iindex(i, "height")] < level_sea_surface and tile_map[iindex(i, "water_height")] or -10
		end
		ismooth_map(score_map,3)--TODO tweak, look into it
		local candidate_list = {}
		for i = 1, all_tiles_count do
			if not itile_tag_has_any(i, "water","swamp","ice","manmade","lighthouse_close","block_change","oasis") then
				table.insert(candidate_list, {i=i, value=score_map[i]})
			end
		end
		table.sort(candidate_list, function(a, b) return a.value > b.value end)
		for unused,candidate in pairs(candidate_list) do
			local i = candidate.i
			if c >= max_c then break end
			place_lighthouse(i,true)--could keep something on ground...
			c = c + 1
		end
	end

	--Monolith circles --TODO remove the amount of monoliths that's off map!!! (so we place less monoliths on the map, so the circle isn't full of monoliths)
	local max_c = randomize_whole_number(map_area_scale/5,1)
	if max_c > 0 then
		local c = 0
		local radiuses = {1,1,2,2,2,2,2,2,2,3,3,4}
		local radius, monoliths
		local function randomize_monoliths()
			radius = radiuses[math.random(1,#radiuses)]
			monoliths = math.random(3,6)
		end
		randomize_monoliths()

		local avoid_map = {}
		for i = 1, all_tiles_count do
			if itile_tag_has_any(i, "mountain","manmade","overlay","item") or tile_map[iindex(i, "water_height")] >= level_water_deep_min then--TODO ONLY non-minor items/overlays
				avoid_map[i] = true
			end
		end

		free_decoration_tiles:shuffle()
		local tiles, count = free_decoration_tiles:iterate() for iter = count, 1, -1 do local i = tiles[iter]
			local stone_type = stone(tile_map[iindex(i, "stone")])--TODO problem with i being boolean
			ring = iget_ring(i,radius,radius)

			local sum = 0
			for unused,i2 in pairs(ring) do
				if avoid_map[i2] then
					sum = sum + 1
				end
			end
			-- local tiles_outside = radius*6 - #ring
			--sum = sum * radius * 6 / #ring + tiles_outside * 0.15 or radius * 6	--to repel stones from the borders a bit

			if #ring > 0 and sum * radius * 6 / #ring < radius + 1 then
				monoliths = randomize_whole_number(monoliths * #ring / (radius * 6))
				local m = 0
				for unused,i2 in pairs(shuffle_array(ring)) do
					-- Convert 1-based index back to 0-based x,y coordinates
					if not avoid_map[i2] then
						place_monolith(i2,stone_type)
						free_decoration_tiles:remove(i2)
						iupdate_tile_tags(i2)
						for i,i2 in ipairs(iget_ring(i2,0,1)) do
							avoid_map[i2] = true
						end
						m = m + 1
						if m == monoliths then
							goto finished_circle
						end
					end
				end
				::finished_circle::
				randomize_monoliths()
				c = c + 1
				if c == max_c then
					goto finished
				end
			end
		end
		::finished::
	end

	--Rocks
	local max_c = randomize_whole_number(all_tiles_count*0.001*(swamp_terrain_factor + 4 * flatland_terrain_factor + 5 * mountain_terrain_factor),1)--todo * flatland  + desert + mountain_terrain_factor
	if max_c > 0 then
		local condition--TODO should depend on the terrain factors
		local function randomize_condition()
			local r = math.random()
			if r < 0.5 then
				condition = function(i)
					return itile_tag_has_any(i, "hill")
				end
			elseif r < 0.9 then
				condition = function(i)
					return itile_tag_has_any(i, "flatland")
				end
			elseif r < 0.99 then
				condition = function(i)
					return itile_tag_has_any(i, "swamp")
				end
			else
				condition = function(i)
					return itile_tag_has_any(i, "water","ice")
				end
			end
		end

		local c = 0
		randomize_condition()
		free_decoration_tiles:shuffle()
		local tiles, count = free_decoration_tiles:iterate() for iter = count, 1, -1 do local i = tiles[iter]
			if condition(i) and not itile_tag_has_any(i, "item","overlay","manmade") then
				for unused,i2 in ipairs(adjacent_locations[i]) do
					if itile_tag_has_any(i2, "manmade","block_change") then
						goto next
					end
				end
				place_rock(i)
				free_decoration_tiles:remove(i)
				iupdate_tile_tags(i)
				c = c + 1
				if c == max_c then
					goto finished
				end
				randomize_condition()
			end
			::next::
		end
		::finished::
	end

	--Dug out buried treasure
	local max_c = randomize_whole_number(map_area_scale/5,1) -- one in 5 regular sized maps (really small amount of them)
	local c = 0
	free_decoration_tiles:shuffle()
	local tiles, count = free_decoration_tiles:iterate() for iter = count, 1, -1 do local i = tiles[iter]
		if c >= max_c then
			break
		end
		if not itile_tag_has_any(i, "overlay","item","manmade","water","swamp","ice","hill","mountain") then
			local f = false
			for unused,i2 in pairs(shuffle_array(adjacent_locations[i])) do
				if not itile_tag_has_any(i2, "overlay","item","manmade","water","swamp","ice","hill","mountain") then
					local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
					if math.random() < 0.1 then
						tile_map[iindex(i2, "item")] = "items/chest-open.png"..flip
					else
						tile_map[iindex(i2, "item")] = "items/chest-plain-open.png"..flip
					end
					free_decoration_tiles:remove(i2)
					iupdate_tile_tags(i2)
					f = true
					break
				end
			end
			if f then
				tile_map[iindex(i, "overlay")] = "Dc" --Crater
				free_decoration_tiles:remove(i)
				iupdate_tile_tags(i)
				c = c + 1
			end
		end
	end

	--Shipwrecks
	do
		local max_c = randomize_whole_number(seawater_terrain_goal / 300 + freshwater_terrain_goal / 200, 1) -- adjust
		local c = 0
		local function ocean(i)
			return tile_map[iindex(i, "height")] + level_water_deep_min < level_sea_surface
		end
		local function sea_shore(i)
			if not itile_tag_has_any(i, "water","swamp","ice") then
				for unused,i2 in pairs(adjacent_locations[i]) do
					if tile_map[iindex(i2, "height")] < level_sea_surface and itile_tag_has_any(i2, "water","ice") then
						return true
					end
				end
			end
			return false
		end
		local function water(i)
			if itile_tag_has_any(i, "water","swamp","ice") then
				for unused,i2 in pairs(adjacent_locations[i]) do
					if not itile_tag_has_any(i2, "water","swamp","ice") then
						return true
					end
				end
			end
			return false
		end

		local condition
		local function randomize_condition()
			local r = math.random()
			if r < 0.3 then
				condition = sea_shore
			elseif r < 0.6 then
				condition = ocean
			else
				condition = water
			end
		end
		randomize_condition()
		free_decoration_tiles:shuffle()
		local tiles, count = free_decoration_tiles:iterate() for iter = count, 1, -1 do local i = tiles[iter]
			if c >= max_c then
				break
			end
			if not itile_tag_has_any(i, "overlay","item","manmade") and condition(i) then --TODO or just stones/kelp/lilies... on the tile
				place_shipwreck(i)
				c = c + 1
				randomize_condition()
			end
		end
	end

	--abandoned mines and doors
	do
		local condition
		local function randomize_condition()
			local r = math.random()
			if r < 0.9 then
				condition = function(i)
					return itile_tag_has_any(i, "mountain")
				end
			elseif r < 0.999 then
				condition = function(i)
					return itile_tag_has_any(i, "hill")
				end
			else
				condition = function(i)
					return itile_tag_has_any(i, "flatland")
				end
			end
		end
		local max_c = randomize_whole_number(mountain_terrain_goal / 500, 1) --adjust
		local c = 0
		if c == max_c then
			goto finished
		end
		randomize_condition()
		free_decoration_tiles:shuffle()
		local tiles, count = free_decoration_tiles:iterate() for iter = count, 1, -1 do local i = tiles[iter]
			if condition(i) and not itile_tag_has_any(i, "item","overlay","manmade","water","swamp","ice","block_change") and tile_map[iindex(i, "water_height")] < level_water_regular_dirt_min then
				if math.random() < 0.9 then
					place_dwarven_building(i,"mine",1)
				else
					place_dwarven_building(i,"door",1)
				end
				free_decoration_tiles:remove(i)
				c = c + 1
				if c == max_c then
					goto finished
				end
				randomize_condition()
			end
		end
		::finished::
	end

	--nests --TODO not really sure why nests are here (tho they are animal-made) and some animals are treated like humans...
	local max_c = randomize_whole_number(mountain_terrain_goal / 300, 1)
	if max_c > 0 then
		local condition
		local function randomize_condition()
			if math.random() < 0.7 then
				condition = function(i)
					return itile_tag_has_any(i, "mountain")
				end
			else
				condition = function(i)
					return itile_tag_has_any(i, "hill")
				end
			end
		end

		local c = 0
		if c == max_c then
			goto finished
		end
		randomize_condition()
		free_decoration_tiles:shuffle()
		local tiles, count = free_decoration_tiles:iterate() for iter = count, 1, -1 do local i = tiles[iter]
			if condition(i) and not itile_tag_has_any(i, "item","overlay","manmade","water","swamp","ice","block_change") then
				for unused,i2 in ipairs(adjacent_locations[i]) do
					if itile_tag_has_any(i2, "manmade","block_change") then
						goto next
					end
				end
				local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
				if 0.3 > math.random() then
					tile_map[iindex(i, "item")] = "scenery/nest-hatched-1.png"..flip
				else
					tile_map[iindex(i, "item")] = "scenery/nest-"..math.random(0,3)..".png"..flip
				end
				free_decoration_tiles:remove(i)
				iupdate_tile_tags(i)
				c = c + 1
				if c == max_c then
					goto finished
				end
				randomize_condition()
			end
			::next::
		end
		::finished::
	end

end

local terrain_tile = {} --caches terrain when generating map, so not needded when placing units

local function redraw_map()

	-- for unused,i in ipairs(ihex_line(2,24)) do
	-- 	tile_map[iindex(i,"terrain")] = "Mv"
	-- end
	-- for unused,i in ipairs(ihex_line(700,720)) do
	-- 	tile_map[iindex(i,"terrain")] = "Mv"
	-- end
	-- for unused,i in ipairs(get_flat_rhombus(508+5*32,1,4)) do
	-- 	tile_map[iindex(i,"terrain")] = "Mv"
	-- end
	-- for unused,i in ipairs(get_flat_rhombus(31+32-1,3,3)) do
	-- 	tile_map[iindex(i,"terrain")] = "Mv"
	-- end
	-- for unused,i in ipairs(pair_adjacent(1,2)) do
	-- 	tile_map[iindex(i,"terrain")] = "Mv"
	-- 	tile_map[iindex(i,"overlay")] = ""
	-- end
	-- for unused,i in ipairs(pair_adjacent(45,87)) do
	-- 	tile_map[iindex(i,"terrain")] = "Mv"
	-- 	tile_map[iindex(i,"overlay")] = ""
	-- end
	-- for unused,i in ipairs(pair_adjacent(200,242)) do
	-- 	tile_map[iindex(i,"terrain")] = "Mv"
	-- 	tile_map[iindex(i,"overlay")] = ""
	-- end
	for i =1, all_tiles_count do
		--if river_tiles[i] then
		--
		-- if river_tiles[i] then
		-- 	local x,y = index_to_coords(i)
		-- 	wesnoth.map.add_label({x=x,y=y,text = "R",color = "35,255,74"})
		-- end
		-- if tile_map[iindex(i,"water_flow")] > 0.1 then
		-- 	local x,y = index_to_coords(i)
		-- 	wesnoth.map.add_label({x=x,y=y,text = "R",color = "35,50,74"})
		-- end


		-- if tile_map[iindex(i,"water_height")] > 0.5 then
		-- 	local x,y = index_to_coords(i)
		-- 	wesnoth.map.add_label({x=x,y=y,text = "V",color = "35,24,255"})
		-- end
		-- if tile_map[iindex(i,"water_flow")] > 0.125 then
		-- 	local x,y = index_to_coords(i)
		-- 	wesnoth.map.add_label({x=x,y=y,text = "R",color = "35,50,74"})
		-- end
		-- if tile_map[iindex(i,"water_flow")] > 0.25 then
		-- 	local x,y = index_to_coords(i)
		-- 	wesnoth.map.add_label({x=x,y=y,text = "R",color = "35,100,74"})
		-- end
		-- if tile_map[iindex(i,"water_flow")] > 0.5 then
		-- 	local x,y = index_to_coords(i)
		-- 	wesnoth.map.add_label({x=x,y=y,text = "R",color = "35,150,74"})
		-- end
		-- if tile_map[iindex(i,"water_flow")] > 1 then
		-- 	local x,y = index_to_coords(i)
		-- 	wesnoth.map.add_label({x=x,y=y,text = "R",color = "35,200,74"})
		-- end
		-- if tile_map[iindex(i,"water_flow")] > 2 then
		-- 	local x,y = index_to_coords(i)
		-- 	wesnoth.map.add_label({x=x,y=y,text = "R",color = "35,255,74"})
		-- end

	end

	wesnoth.wml_actions.remove_item({})
	local new_map=""
	local row = ""
	local string
	local i = 1
	for y = 0, map_height+1 do
		row = ""
		for x = 0, map_width+1 do
			string = tile_map[iindex(i, "terrain")].. ((tile_map[iindex(i, "overlay")] ~= "") and "^"..tile_map[iindex(i, "overlay")] or "")
			row = row .. string
			terrain_tile[i] = string
			if x ~= map_width+1 then
				row = row .. ", "
			end
			if tile_map[iindex(i, "item")]~="" and tile_map[iindex(i, "item")] ~= "minor" then --TODO the minor stuff has to be reviewed, it isn't a great approach probably, and code is very inconsistent about it
				wesnoth.wml_actions.item({x=x,y=y,image=tile_map[iindex(i, "item")]})
			end


			-- local value = tile_tag_has_any(x,y,"camp_adjacent") and "true" or ""
			local value = math.floor(tile_map[index(x,y,"height")])
			if value > 0 and not wesnoth.map.get_label({x,y}) and y < 8 then
				-- wesnoth.map.add_label({x=x,y=y,text = value,color = "35,255,74"})
			end
			i = i + 1
		end
		new_map=new_map..row.."\n"
	end

	_G.map = new_map --debug
	wesnoth.wml_actions.replace_map { map_data = new_map, expand = true, shrink = true }

	-- local terrain_test = {
	-- 	[1] = "Gg",
	-- 	[2] = "Mm",
	-- 	[3] = "Ss",
	-- 	[4] = "Ce",
	-- 	[5] = "Ww",
	-- 	[6] = "Ds",
	-- 	[7] = "Co",
	-- 	[8] = "Ha",
	-- 	[9] = "Rrc",
	-- 	[10] = "Hh",
	-- 	[11] = "Sm",
	-- 	[12] = "Mdd"
	-- }

	-- for y = 0, map_height+1 do
	-- 	for x = 0, map_width+1 do
	-- 		wesnoth.wml_actions.terrain({x=x,y=y,terrain=terrain_test[tile_map[index(x, y, "stone")]]})
	-- 		wesnoth.map.add_label({x=x,y=y,text=tile_map[index(x, y, "stone")]})
	-- 	end
	-- end

	--submerge tile string testing, ready for Durzi to aproove/ adjust
	-- wesnoth.wml_actions.terrain({terrain="Sm",x="10-13",y="10-13"})
	-- wesnoth.wml_actions.terrain({terrain="Ss",x="15-18",y="10-13"})
	-- wesnoth.wml_actions.terrain({terrain="Wwf",x="20-23",y="10-13"})
	-- wesnoth.wml_actions.terrain({terrain="Ww",x="25-28",y="10-13"})
	-- wesnoth.wml_actions.terrain({terrain="Wo",x="30-33",y="10-13"})
	-- wesnoth.wml_actions.terrain({terrain="Ai",x="35-38",y="10-13"})
	-- test={{11,12},{16,12},{21,12},{26,12},{31,12},{12,13},{17,13},{22,13},{27,13},{32,13},{35,12},{37,13}}
	-- for i,l in ipairs(test) do
	-- 	local x,y = l[1],l[2]
	-- 	wesnoth.wml_actions.item({x=x,y=y,image="scenery/monolith"..math.random(1,4)..".png"..submerge_tile_string(x,y,true, -2.5, math.random(-5,5))})
	-- end
	wesnoth.wml_actions.redraw({})
end

local function store_units()
	for iter = 1, number_of_sides do
		leader_units[iter] = {}
		units[iter] = {}
	end
	for iter,u in ipairs(wesnoth.units.find_on_map()) do
		u:extract()
		if u.canrecruit then
			table.insert(leader_units[u.side],u)
		else
			table.insert(units[u.side],u)
		end
	end
end

local function place_units()
	local max_unit_keep_distance = map_width2 + map_height2 --TODO to be set ... but maybe that is not right actually - problem is that sole water units get sometimes too far from castle
	local taken = {}
	for n=1,number_of_sides do
		if #leader_units[n] == 0 and #units[n] == 0 then
			goto next_side
		end
		local keep = side[n].keep
		local d = 0
		local iter = 0
		local current_units = leader_units[n]
		local rest = {}
		local switched_to_units = false
		::increase_distance1::
		for unused,l in ipairs(shuffle_array(get_ring(keep,d,d))) do
			local i = l.x+1+l.y*map_width2
			if is_on_map(l,true) and not taken[i] then
				::next_unit1::
				if not switched_to_units and iter == #leader_units[n] then
					current_units = units[n]
					iter = 0
					switched_to_units = true
				end
				if switched_to_units and iter == #units[n] then
					goto place_rest
				end
				iter = iter + 1
				if current_units[iter]:movement_on(terrain_tile[i]) == 99 then
					table.insert(rest,current_units[iter])
					goto next_unit1
				else
					current_units[iter]:to_map(l)
					taken[i] = true
				end
			end
		end
		d = d + 1
		if switched_to_units and iter == #units[n] then
			goto place_rest
		elseif d <= max_unit_keep_distance then
			goto increase_distance1
		else
			wesnoth.interface.add_chat_message("!!! No space left, we couldn't place all units of the side "..n.." !!!")
			goto next_side
		end
		::place_rest::
		for unused, u in ipairs(rest) do
			local d2 = d --don't check tiles which are fully taken
			local fallback,fallback_i
			::increase_distance2::
			for unused,l in ipairs(shuffle_array(get_ring(keep,d2,d2))) do
				local i = l.x+1+l.y*map_width2
				if is_on_map(l,true) and not taken[i] then
					if u:movement_on(terrain_tile[i]) ~= 99 then
						u:to_map(l)
						taken[i] = true
						goto next_unit2
					elseif not fallback then
						fallback = l
						fallback_i = i
					end
				end
			end
			d2 = d2 + 1
			if d2 <= max_unit_keep_distance then
				goto increase_distance2
			else
				if fallback then
					u:to_map(fallback)
					taken[fallback_i] = true
					goto next_unit2
				else
					wesnoth.interface.add_chat_message("!!! No space left, we couldn't place all units of the side "..n.." !!!")
					goto next_side
				end
			end
			::next_unit2::
		end
		::next_side::
	end
end

if not pcall(function() return balance_test end) then
	balance_test = {deviation = 0,maps=0}
end

function map_balance_2()
	local queue1,queue2=create_priority_queue(),create_priority_queue()
	local function BFS_movement(cost_map,queue,type)
		local u = wesnoth.units.create({type=type})
		while not queue.empty() do
			local i,cost=queue.pop()
			for unused, i2 in ipairs(iget_ring(i,1,1)) do
				if not cost_map[i2] then
					local terrain = tile_map[iindex(i2,"terrain")]
					local overlay = tile_map[iindex(i2,"overlay")]
					if overlay ~= "" then
						terrain = terrain .. "^" ..overlay
					end
					local new_cost = u:movement_on(terrain)
					if new_cost == 99 or not is_in_playable_area(i2) then
						cost_map[i2] = math.huge
					else
						cost_map[i2] = cost + new_cost
						queue.insert(i2, cost + new_cost)
					end
				end
			end
		end
	end
	local cost_map11,cost_map12 = {},{}
	for iter=1,#team_1_data do
		local i = team_1_data[iter]["camp_location"].i
		queue1.insert(i, 0)
		queue2.insert(i, 0)
		cost_map11[i] = 0
		cost_map12[i] = 0
	end
	BFS_movement(cost_map11,queue1,"Spearman")
	BFS_movement(cost_map12,queue2,"Merman Fighter")

	local cost_map21,cost_map22 = {},{}
	for iter=1,#team_2_data do
		local i = team_2_data[iter]["camp_location"].i
		queue1.insert(i, 0)
		queue2.insert(i, 0)
		cost_map21[i] = 0
		cost_map22[i] = 0
	end
	BFS_movement(cost_map21,queue1,"Spearman")
	BFS_movement(cost_map22,queue2,"Merman Fighter")

	local team_1_villages,team_2_villages = 0,0
	local team_1_tiles,team_2_tiles = 0, 0
	local team_1_villages2, team_2_villages2 = 0,0
	for i = 1, all_tiles_count do

		local cost1 = math.min(cost_map11[i] or math.huge, cost_map12[i] or math.huge)
		local cost2 = math.min(cost_map21[i] or math.huge, cost_map22[i] or math.huge)
		local cost = cost1  - cost2
		local color = "35,30,100"
		if cost > 0 then
			team_1_tiles = team_1_tiles + 1
			if itile_tag_has_any(i,"village") then
				team_1_villages = team_1_villages + 1
				if cost > 3 then
					team_1_villages2 = team_1_villages2 + 1
				end
			end
			color = "30,200,30"

		elseif cost < 0 then
			team_2_tiles = team_2_tiles + 1
			if itile_tag_has_any(i,"village") then
				team_2_villages = team_2_villages + 1
				if cost < -3 then
					team_2_villages2 = team_2_villages2 + 1
				end
			end
			color = "200,30,30"

		end
		-- wesnoth.map.add_label({x=(i-1)%map_width2, y =math.floor((i-1)/map_width2),text = cost,color = color}) -- debug
	end
	local tiles_diff = team_1_tiles - team_2_tiles
	if tiles_diff > 0 then
		print("side 1 has "..tiles_diff.." more territory","territory factor: "..team_1_tiles/team_2_tiles)
	elseif tiles_diff < 0 then
		print("side 2 has "..-tiles_diff.." more territory","territory factor: "..team_2_tiles/team_1_tiles)
	else
		print("neither side has territory advantage","territory factor: 1")
	end
	local villages_diff = team_1_villages - team_2_villages
	if villages_diff > 0 then
		print("side 1 has "..villages_diff.." more villages","village factor: "..team_1_villages/team_2_villages,"side 1 villages: "..team_1_villages,"side 2 villages: "..team_2_villages)
	elseif villages_diff < 0 then
		print("side 2 has "..-villages_diff.." more villages","village factor: "..team_2_villages/team_1_villages,"side 1 villages: "..team_1_villages,"side 2 villages: "..team_2_villages)
	else
		print("neither side has village advantage","village factor: 1")
	end
	balance_test.deviation = balance_test.deviation + math.abs(team_1_villages2 - team_2_villages2)
	balance_test.maps = balance_test.maps + 1
	print("current average balance deviation (in total number of villages): ",balance_test.deviation/balance_test.maps)
end

local function main()
	fulltime=os.clock()

	local a

	time = os.clock()
	initialize_variables_1() --USING INDEXES
	a = os.clock()-time
	std_print(a,"initialize_variables_1")
	time = os.clock()

	randomize_input() --USING INDEXES
	a = os.clock()-time
	std_print(a,"randomize_input")
	time = os.clock()

	initialize_variables_2() --USING INDEXES
	a = os.clock()-time
	std_print(a,"initialize_variables_2")
	time = os.clock()

	tilt_height_map() --makes the map slope --MOSTLY! USING INDEXES MOSTLY!
	a = os.clock()-time
	std_print(a,"tilt_height_map")
	time = os.clock()

	create_heights() --mountains and the like --USING INDEXES
	a = os.clock()-time
	std_print(a,"create_heights")
	time = os.clock()


	fill_lakes_and_ocean()--USING INDEXES
	a = os.clock()-time
	std_print(a,"fill_lakes_and_ocean")
	time = os.clock()

	-- LOOKING GOOD
	create_temperature_map()--USING INDEXES
	a = os.clock()-time
	std_print(a,"create_temperature_map")
	time = os.clock()

	-- LOOKING GOOD
	create_rain_map() --MOSTLY USING INDEXES, needs angle rework, once a standart is made
	a = os.clock()-time
	std_print(a,"create_rain_map")
	time = os.clock()

	update_temperature_map() --USING INDEXES
	a = os.clock()-time
	std_print(a,"update_temperature_map")
	time = os.clock()

	simulate_moving_water() --includes erosion, sediment, rain and evaporation  --USING INDEXES
	a = os.clock()-time
	std_print(a,"simulate_moving_water")
	time = os.clock()

	recalculate_water_thresholds() --USING INDEXES
	a = os.clock()-time
	std_print(a,"recalculate_water_thresholds")
	time = os.clock()

	--LOOKING GOOD
	recalculate_mountain_thresholds() --USING INDEXES
	a = os.clock()-time
	std_print(a,"recalculate_mountain_thresholds")
	time = os.clock()

	recalculate_wetland_thresholds() --USING INDEXES
	a = os.clock()-time
	std_print(a,"recalculate_wetland_thresholds")
	time = os.clock()

	generate_soil_moisture() --USING INDEXES
	a = os.clock()-time
	std_print(a,"generate_soil_moisture")
	time = os.clock()

	recalculate_dryland_thresholds() --USING INDEXES
	a = os.clock()-time
	std_print(a,"recalculate_dryland_thresholds")
	time = os.clock()

	create_forests() --USING INDEXES
	a = os.clock()-time
	std_print(a,"create_forests")
	time = os.clock()

	for i = 1, all_tiles_count do
		assign_standard_terrain(i) --USING INDEXES
	end
	a = os.clock()-time
	std_print(a,"assign_standard_terrain ###")
	time = os.clock()

	place_volcanos()

	populate_overlay_map()	--MERGE --USING INDEXES
	a = os.clock()-time
	std_print(a,"populate_overlay_map")
	time = os.clock()

	math.randomseed(os.time())
	split_map_in_two_teams() --USING INDEXES
	-- a = os.clock()-time
	-- std_print(a,"split_map_in_two_teams")
	-- time = os.clock()

	create_camps_and_move_players() --USING INDEXES
	-- a = os.clock()-time
	-- std_print(a,"create_camps_and_move_players")
	-- time = os.clock()

	second_seed = math.random(0,999999) * os.time()
	wesnoth.interface.add_chat_message("Second seed: "..second_seed)
	math.randomseed(second_seed)
	place_villages()--USING INDEXES
	-- a = os.clock()-time
	-- std_print(a,"place_villages")
	-- time = os.clock()

	create_roads()
	-- -- a = os.clock()-time
	-- -- std_print(a,"create_roads")
	-- -- time = os.clock()

	-- -- place_villages_2() -- for map balance, use team_1 and 2 candidates to balance the map
	-- --use map_balance code to truly identify the team which stands better


	generate_manmade_scenery()	--USING INDEXES
	-- a = os.clock()-time
	-- std_print(a,"generate_manmade_scenery")
	-- time = os.clock()

	store_units()

	redraw_map() --USING INDEXES
	a = os.clock()-time
	std_print(a,"redraw_map")
	time = os.clock()

	place_units() --USING INDEXES

	wesnoth.interface.add_chat_message("Map generation time: " .. os.clock()-fulltime ..  " ms. Seed number: " .. map_seed )

	-- map_balance_2() --USING INDEXES

	-- for i,i2 in ipairs(iget_ring(304,2,2)) do
	-- 	wesnoth.wml_actions.label({x=(i2-1)%map_width2,y=math.floor((i2-1)/map_width2),text=i2})
	-- 	wesnoth.wml_actions.terrain({x=(i2-1)%map_width2,y=math.floor((i2-1)/map_width2),terrain="Mv"})
	-- end
	-- for i,i2 in ipairs(iget_ring(705,3,3)) do
	-- 	wesnoth.wml_actions.label({x=(i2-1)%map_width2,y=math.floor((i2-1)/map_width2),text=i2})
	-- 	wesnoth.wml_actions.terrain({x=(i2-1)%map_width2,y=math.floor((i2-1)/map_width2),terrain="Mv"})
	-- end

	local steepness_sum = 0
	local flow_sum = 0
	for i = 1, all_tiles_count do
		steepness_sum = steepness_sum + tile_map[iindex(i,"steepness")] -- before the water_flow substraction, that happens in tile_steepness(i)
		flow_sum = flow_sum + tile_map[iindex(i,"water_flow")]
	end
	print(steepness_sum,flow_sum)
end

main()
std_print("goal  "..reef_goal.."   real:"..reef_total_count.."   difference  "..reef_goal - reef_total_count)
--check how desert dunes/ mountains interact with terrain limits

--TODO pro velke mapy pouzit fraktalni skladani sumu

--TODO review - rainmap creation

--TODO temperature freeze_point threshold inclusive/exclusive

--TODO freezing points AND level_sea_surface - name more descriptively and unite the usage - either (< and >=) or (<= and >)

--LOGIC issue when placing water tileas and we run out of water and no swamp is to be placed

--TODO sea sometimes steals all shallow and deep water from the map - none left for the rivers, the sea water shouldn't add too much fords

--Sea does have weird water formation on the edge of the map which shoud have no water - forming like ponds, throught the map doesn't have freshwater

-- swamp & sand still interfere and it looks weird on the middle-pond maps

-- perhaps too much sand on big maps - we should add a sand factor/ take sand as an input

--vulcanos in swamps

--change chances for tilts

--enable re-generating maps for MP

--lots of swamps, change the max noise and max tilt, to make more ponds
--maybe change the var. name

--mountain placement, too much on borders

--swamp - score on water_flow

--more smoothening factor

--sand % sea/ lake/river

--cratesr appear really often

--TODO when placing lighthouses, take in account lighthouses placed as parts of the keeps


--Proper big tree handling on keeps (oak/ pine, only one algorithm)


--TODO anvils in swamps

--TODO make sure it's not placed in sunken parts of human castle/ sink items?

--TODO add windmills to castle field generation

--TODO how to handle wrecks on ice?

--TODO place singposts :D

--Bluffs wait, maybe add waterfall?

--Can make rice field with crop overlay + ford? -- maybe?

--Todo make new bridge terrain: crop of som stilts form the plank bridge and add more corss sections for normal/decrepid bridges.

--todo allow for more compac camp placement if many sides on small map or is lack of land.. sea maps getting camps in ocean

--TODO
-- river freezing point
-- more map splits, map shapes
-- Stone bridges and rubble
-- (would be good to place villages on small islands, into lakes)

--Torches next to high quality roads entering a castle
--Trash, and Remains

--TODO 2
--make roads go around farms

--TODO distance factor for keeps

--Todo make it easy to move images etc from save file into scenario file for UCM

--Todo beautify the ford lines that comes from natural roads

--Todo add custom natural road for snow/ice.. perhaps make it an overlay and make it connect a path like bridges would .. only do it if it can change the movement cost

--todo store adjacant tiles in global table, replace most uses of get_ring

--todo fix an issue with a new bridge merging with and old straight, stone  bridge..You would have to build a function that propagates over the old bridge and replaces it with a wood bridge

--TODO boolean is_beach ,is beach smoothening

--TODO recalculate threshold doesn't work


-- 20250921 21:05:15 error scripting/lua: ~add-ons/map_generator/code/map_gen.lua:2239: attempt to perform bitwise operation on a nil value (local 'mask')
-- stack traceback:
--         ~add-ons/map_generator/code/map_gen.lua:2239: in function '.itile_tag_has_any'
--         ~add-ons/map_generator/code/map_gen.lua:10246: in upvalue 'place_village'
--         ~add-ons/map_generator/code/map_gen.lua:13660: in upvalue 'place_villages'
--         ~add-ons/map_generator/code/map_gen.lua:14450: in local 'main'
--         ~add-ons/map_generator/code/map_gen.lua:14489: in main chunk
