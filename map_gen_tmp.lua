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
local map_seed = math.random(0,999999)
--map_seed=105890
wesnoth.interface.add_chat_message("Map generation random seed nr: " .. map_seed )
math.randomseed(map_seed)
local map_width=50	--20 50 135
local map_height=30	--20 30 65
local map_width2=map_width + 2
local map_height2=map_height + 2
all_tiles_count = map_width2 * map_height2
local randomize_factor=0.2 --0; 0.1; 0.5
local roads_multiplier=3 --0 means no roads, 1 will make sure there is 1 road between each side/player, any more will just increase the amount
local villages_multiplier=5 --roughly the number of villages per side on the map
local camp_size=4
local do_manmade_terrain=true
local fully_randomize=false
local mountain_terrain_portion=70
local desert_terrain_portion=200
local forest_terrain_portion=140	--doesn't battle with rest
local seawater_terrain_portion=70
local freshwater_terrain_portion=100
local snow_terrain_portion=0		--doesn't battle with rest
local swamp_terrain_portion=100
local flatland_terrain_portion=200

--Tile information
local terrain_type_sets={} --Auto adjusted
local all_tiles={} --Auto adjusted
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
	water_height_change=7,
	water_flow=8,
	water_sediment=9,
	water_sediment_change=10,
	temperature=11,
	temperature_air=12,
	rain=13,
	soil_moisture=14,
	steepness=15,
	slope_direction=16,
	is_beach=17,
	rubble=18,
	stone=19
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
	ice=1<<8,
	snow=1<<9,
	mountain=1<<10,
	hill=1<<11,
	flatland=1<<12,
	forest=1<<13,
	beach=1<<14,

	--manmade terrain
	camp=1<<15, --includes keeps
	keep=1<<16,
	road=1<<17,
	bridge=1<<18,
	village=1<<19,
	camp_adjacent=1<<20
}

--General vars
local time=wesnoth.ms_since_init()
local map_playable_tile_count=(map_height)*(map_width)
local map_side_scale=math.max(map_width,map_height)/50
local map_area_scale=all_tiles_count/1664

--Flatland vars

--Mountain ranges vars
local desert_mountains_chosen=false --Auto adjusted
local level_steepness_hills_min=0 --Auto adjusted
local level_steepness_mountains_min=0 --Auto adjusted
local level_steepness_impassable_mountains_min=0 --Auto adjusted

--Base height vars
local map_smoothing_factor=0.5	--0.35; 0.55; 0.99
local map_max_noise_height=500+50*map_side_scale --10; 800; 1600 Mountains ranges and hills. Creates a more jagged map at high values
local map_max_tilt_height=1000+100*map_side_scale --level_base_land_max-(map_max_noise_height/2)--1275 + 125*map_side_scale --1000; 1275; 1500
local map_tilt_angle=0 --Auto adjusted
local map_shape_factor_normal_slope=0.2
local map_shape_factor_side_hill_isle=0.1
local map_shape_factor_side_crater_lake=0.1
local map_shape_factor_middle_hill_isle=0.1
local map_shape_factor_middle_crater_lake=0.1
local map_shape_factor_ridge=0.2
local map_shape_factor_valley_river=0.2

--Water vars
local level_water_shallow_min=15 --Auto adjusted
local level_water_deep_min=60 --Auto adjusted
local level_water_ford_min=1.5 --Auto adjusted
local level_sea_surface=0  --Auto adjusted
local pour_over_edge = 0.7 --How quickly the water will fall of the edge of map, 0=quickest, 1=never
local sediment_carry_factor = 0.5 --0.1 0.5 0.99
local river_extra_sediment_carry_factor=20
local water_erosion_factor=0.5   --0.01; 0.5; 0.99
local water_erosion_adjacent_factor=0.2 --not used atm
local water_simulation_iterations = 20+80*map_side_scale
local deep_water_freeze_point=-5
local shallow_water_freeze_point=-1.5
local ford_freeze_point=-0.5
local water_type=""
local reef_factor=0.5
local reef_placement_chance=0 --Auto adjusted

--Weather vars
local wind_angle=0 --Auto adjusted
local max_temperature=50 --Auto adjusted, if snow is wanted
local average_rain=0.035/map_side_scale --0.005; 0.02; 0.1
local incoming_air_temp_offset=0 --Auto adjusted

--Dryland vars
local level_moisture_desert_max=0 --Auto adjusted
local level_moisture_dry_dirt_max=0 --Auto adjusted
local level_moisture_dry_grass_max=0 --Auto adjusted
local level_moisture_semi_dry_grass_max=0 --Auto adjusted
local dry_terrain_factor=0 --Auto adjusted
local level_beach_value_min=0 --Auto adjusted

--Wetland vars
local swamp_sea_height_dif=50
local level_water_reed_min=1 --Auto adjusted
local level_water_mud_min=0.5 --Auto adjusted
local level_water_dark_dirt_min=0.8 --Auto adjusted
local level_water_regular_dirt_min=0.4 --Auto adjusted

--Forest vars
local is_hot_climate=false --Auto adjusted
local is_autumn=false --Auto adjusted
local forest_avoid_sea_factor=1

--Detailed terrain vars
local water_lilies_factor=0.5
local flowers_factor=0.5
local mushroom_factor=0.5

--Terrain multipliers
local mountain_terrain_goal=0 --Auto adjusted
local desert_terrain_goal=0 --Auto adjusted
local forest_terrain_goal=0 --Auto adjusted
local seawater_terrain_goal=0 --Auto adjusted
local freshwater_terrain_goal=0 --Auto adjusted
local snow_terrain_goal=0 --Auto adjusted
local swamp_terrain_goal=0 --Auto adjusted
local flatland_terrain_goal=0 --Auto adjusted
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
local team_1_data={} --Auto adjusted
local team_2_data={} --Auto adjusted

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

local function iis_on_map(i)
	return i > 0 and i <= all_tiles_count
end

local adjacent_locations = {}
local function initialize_variables_1()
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
		terrain_type_sets[14]={["Ce"]=true, ["Cer"]=true, ["Cea"]=true, ["Co"]=true, ["Coa"]=true, ["Ch"]=true, ["Cha"]=true, ["Cv"]=true, ["Cvr"]=true, ["Cva"]=true, ["Cud"]=true, ["Cf"]=true, ["Cfr"]=true, ["Cfa"]=true, ["Chr"]=true, ["Chw"]=true, ["Chs"]=true, ["Cd"]=true, ["Cdr"]=true, ["Cte"]=true, ["Cme"]=true, ["Cm"]=true} --camp
		terrain_type_sets[15]={["Rr"]=true, ["Rrc"]=true, ["Rrd"]=true, ["Rp"]=true, ["Rra"]=true} --road
		terrain_type_sets[16]={["Wwf"]=true, ["Rb"]=true, ["Re"]=true, ["Rd"]=true} --natural_road
		terrain_type_sets[17]={["Vda"]=true, ["Vdr"]=true, ["Vdt"]=true, ["Vct"]=true, ["Vo"]=true, ["Voa"]=true, ["Vea"]=true, ["Ve"]=true, ["Vh"]=true, ["Vha"]=true, ["Vhr"]=true, ["Vhc"]=true, ["Vwm"]=true, ["Vhca"]=true, ["Vhcr"]=true, ["Vhh"]=true, ["Vhha"]=true, ["Vhhr"]=true, ["Vht"]=true, ["Vd"]=true, ["Vka"]=true, ["Vu"]=true, ["Vud"]=true, ["Vc"]=true, ["Vca"]=true, ["Vl"]=true, ["Vla"]=true, ["Vaa"]=true, ["Vhs"]=true, ["Vm"]=true, ["Vov"]=true} --village
	end
	 --precalculate adjacency map up to 5 radius range

	for y = 0, map_height+1 do	--TODO keep for debug, but shouldn't be in final version
		local y_part=y*(map_width+2) + 1
		for x = 0, map_width+1 do
			local index=y_part+x--good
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
				for dy = math.max(-5, -dx-5), math.min(5, -dx+5) do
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

	--TODO for distance 1 maybe use different algorythm? Not a big deal I guess

	-- Main adjacency building loop
	--Could be further micro optimalized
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

local function get_all_directions(index)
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
        local d_float = d

		for iter = start1, iter1 do
			if change_y then
				i=i+map_width2
				change_y = false
			else
				change_y = true
			end
			i=i-1
			local temp = 0.5 - iter * d_inv
			distance = d_float * sqrt(temp * temp + three_fourths)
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

local function randomize_whole_number(number, factor)
	factor = factor or 0
	return math.floor(number * (1 + (math.random() * 2 - 1) * factor) + math.random())
end

local function random_bell_curve(strength) --strength=0 is normal randomness, strength=10 will return numbers very close to 0.5
--TODO from -0.5 to 1.5, maybe further, very dangerous
    local sum=0
	local iterations=1+math.floor(strength)
	local remainder=strength-iterations
	if iterations>0 then
		for i=1,iterations do
			sum=sum+math.random()
		end
	end
	if remainder~=0 then
		sum=sum+(math.random()*remainder)
	end
    return sum/strength
end

local function bounded_bell_curve(strength) --strength=0 is normal randomness, strength=10 will return numbers very close to 0.5
		local sum=0
		local iterations=1+strength
		for i=1,iterations do
			sum=sum+math.random()
		end
		return sum/(strength + 1)
	end

local function bool_to_int(value)
	return value and 1 or 0
end

local function create_priority_queue() --used to sort quicker than lua sorting can--TODO make it propper object maybe?
    local heap = {}

    -- Internal helper: swap elements
    local function swap(i, j)
        heap[i], heap[j] = heap[j], heap[i]
    end

    -- Insert a tile with cost
    local function insert(tile, cost)
        table.insert(heap, {tile = tile, cost = cost})
        local i = #heap
        while i > 1 do
            local parent = math.floor(i / 2)
            if heap[parent].cost <= heap[i].cost then break end
            swap(i, parent)
            i = parent
        end
    end

    -- Pop the lowest-cost tile
    local function pop()
        if #heap == 0 then return nil end
        local top = heap[1]
        heap[1] = heap[#heap]
        table.remove(heap)

        local i = 1
        while true do
            local left = 2 * i
            local right = 2 * i + 1
            local smallest = i

            if left <= #heap and heap[left].cost < heap[smallest].cost then
                smallest = left
            end
            if right <= #heap and heap[right].cost < heap[smallest].cost then
                smallest = right
            end

            if smallest == i then break end
            swap(i, smallest)
            i = smallest
        end

        return top.tile, top.cost
    end

    -- Check if the queue is empty
    local function is_empty()
        return #heap == 0
    end

    return {
        insert = insert,
        pop = pop,
        is_empty = is_empty,
    }
end

local function hex_line(start, finish, include_outside_map)
	-- Convert Wesnoth coordinates to cube coordinates
	-- Get cube coordinates for start and end points
	local cube1 = to_cubic(start)
	local cube2 = to_cubic(finish)
	local locations = {}
	local tile={}

	-- Calculate the number of steps
	local N = math.max(
		math.abs(cube2.q - cube1.q),
		math.abs(cube2.s - cube1.s),
		math.abs(cube2.r - cube1.r)
	)

	for i = 0, N do
		-- Lerp between start and end
		local t = i / N

		tile=from_cubic(cubic_round({
			q = cube1.q + (cube2.q - cube1.q) * t,
			r = cube1.r + (cube2.r - cube1.r) * t,
			s = cube1.s + (cube2.s - cube1.s) * t
		}))
		if include_outside_map or is_on_map(tile) then
			table.insert(locations, tile)
		end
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

	for radius=min+1,math.min(5,max)+1 do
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

	for radius=min,math.min(5,max) do
		local index = (i-1)*6+radius+1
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
	local tile_index=tile.y*(map_width+2)+tile.x+1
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
local function ihex_distance(index1, index2) -- Calculate hexagonal grid distance for flat-topped hexagons
    -- Convert indexes to x,y coordinates
    local x1 = (index1 - 1) % 100 + 1
    local y1 = (index1 - 1) // 100 + 1

    local x2 = (index2 - 1) % 100 + 1
    local y2 = (index2 - 1) // 100 + 1

    -- Convert from offset coordinates to cube coordinates
    local q1 = x1
    local r1 = y1 - (x1 + (x1&1)) / 2
    local s1 = -q1 - r1

    local q2 = x2
    local r2 = y2 - (x2 + (x2&1)) / 2
    local s2 = -q2 - r2

    -- Calculate Manhattan distance in cube coordinates
    return math.max(math.abs(q1 - q2), math.abs(r1 - r2), math.abs(s1 - s2))
end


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

local function index_to_coords(i)
	return {x=(i-1) % map_width2, y=math.floor((i-1)/2)}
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

local function smooth_tile_map(tag, iterations, strength, min_dif, max_dif) --TODO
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
			local index = i - 1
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
		tile_map[i * index_tag_count + TAG] = current_array[i + 1]
	end
end

local function mode_smooth_tile_map(tag, iterations,radius)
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
			local neighbors = adjacent_locations[i]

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

	-- Copy final values back to tile_map
	for i = 1, all_tiles_count do
		tile_map[i * index_tag_count + TAG] = current_array[i + 1]
	end
end

local function ismooth_map(score_map, iterations, strength, min_dif, max_dif) --TODO I believe it can be simplified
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
		max_dif=0 -- A maximum value for how rapidly a value will aproach the nearby avarage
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
		max_dif=0 -- A maximum value for how rapidly a value will aproach the nearby avarage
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

local function itile_tag_has_any(i, ...)
	local mask = tile_map[iindex(i)+1] --terrain_tag_bitmask is the first one
	for i = 1, select("#", ...) do
		local tag = select(i, ...)
		local bit = tile_terrain_tag_bits[tag]
		if bit and (mask & bit) ~= 0 then return true end
	end
	return false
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

local function iset_tile_tag(i,tag_name,value) --remove_all as tag_name will set all to false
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
	elseif water_height>level_water_deep_min then
		water_height="0.8"
		red,green,blue = -100,-100,-90
		fade_speed = 2.0
		fade_offset = 0.4
		total_submerge_opacity = 10
	elseif water_height>level_water_shallow_min then
		water_height="0.4"
		red,green,blue = -100,-100,-90
		fade_speed = 2.0
		fade_offset = 0.4
		total_submerge_opacity = 25
	elseif water_height>level_water_ford_min then
		shallow_water()
	elseif water_height>level_water_reed_min then
		reed()
	elseif water_height>level_water_mud_min then
		water_height="0.2"
		red,green,blue = 50,25,0
		fade_speed = 5.0
		fade_offset = 0.4
		total_submerge_opacity = 25
	else
		return ""
	end

	red,green,blue = red/255.0,green/255.0,blue/255.0

	-- wesnoth.wml_actions.inspect({})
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

local function isubmerge_tile_string(i,do_partial_submerge, x_offset, y_offset) --the offset will adjust the water line --TODO shift the values for different water types
	local x_offset=x_offset or 0
	local y_offset=y_offset or 0
	local water_height=tile_map[iindex(i, "water_height")]
	local terrain = tile_map[iindex(i, "terrain")]
	local tags=itile_tags(i)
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
	elseif water_height>level_water_deep_min then
		water_height="0.8"
		red,green,blue = -100,-100,-90
		fade_speed = 2.0
		fade_offset = 0.4
		total_submerge_opacity = 10
	elseif water_height>level_water_shallow_min then
		water_height="0.4"
		red,green,blue = -100,-100,-90
		fade_speed = 2.0
		fade_offset = 0.4
		total_submerge_opacity = 25
	elseif water_height>level_water_ford_min then
		shallow_water()
	elseif water_height>level_water_reed_min then
		reed()
	elseif water_height>level_water_mud_min then
		water_height="0.2"
		red,green,blue = 50,25,0
		fade_speed = 5.0
		fade_offset = 0.4
		total_submerge_opacity = 25
	else
		return ""
	end

	red,green,blue = red/255.0,green/255.0,blue/255.0

	-- wesnoth.wml_actions.inspect({})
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

local function place_dwarven_buildng(loc,type,damaged) --MERGE update map writing
	local x,y = loc.x,loc.y
	local biome
	local sand,snow = false,false
	local moisture = tile_map[index(x, y, "soil_moisture")]
	if tile_map[index(x, y, "temperature")] < 0 then
		biome = "snow"
		snow = math.random() < 0.5 + damaged / 2

	elseif tile_map[index(x, y, "steepness")] >= level_steepness_mountains_min then--TODO remove once we change generation of desert/regular mountains
		if desert_mountains_chosen then
			biome = "desert"
			sand = math.random() < 0.5 + damaged / 2
		elseif moisture <= level_moisture_semi_dry_grass_max then
			biome = "dry"
		else
			biome = "regular"
		end

	elseif moisture <= level_moisture_desert_max or tile_tag_has_any(x, y, "beach") then
		-- std_print(moisture,level_moisture_desert_max)
		biome = "desert"
		sand = math.random() < 0.5 + damaged / 2
	elseif moisture <= level_moisture_semi_dry_grass_max then
		biome = "dry"
	else
		biome = "regular"
	end
	local moss = math.random() < damaged * 2
	if (snow or sand) and math.random() < 0.5 then
		moss = false
	end
	local lamp = math.random() > damaged * 2

	tile_map[index(x, y, "item")] = dwarven_building(biome,type,lamp,moss,sand,snow)
end

local function iplace_dwarven_buildng(i,type,damaged) --MERGE update map writing
	local biome
	local sand,snow = false,false
	local moisture = tile_map[iindex(i, "soil_moisture")]
	if tile_map[iindex(i, "temperature")] < 0 then
		biome = "snow"
		snow = math.random() < 0.5 + damaged / 2

	elseif tile_map[iindex(i, "steepness")] >= level_steepness_mountains_min then--TODO remove once we change generation of desert/regular mountains
		if desert_mountains_chosen then
			biome = "desert"
			sand = math.random() < 0.5 + damaged / 2
		elseif moisture <= level_moisture_semi_dry_grass_max then
			biome = "dry"
		else
			biome = "regular"
		end

	elseif moisture <= level_moisture_desert_max or itile_tag_has_any(i, "beach") then
		-- std_print(moisture,level_moisture_desert_max)
		biome = "desert"
		sand = math.random() < 0.5 + damaged / 2
	elseif moisture <= level_moisture_semi_dry_grass_max then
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
		local snow = tile_map[iindex(i, "temperature")] < 0
		local water_height = tile_map[iindex(i, "water_height")]
		local moisture = tile_map[iindex(i, "soil_moisture")]
		local terrain = tile_map[iindex(i, "terrain")]
		if snow then
			biome = "snow"
		elseif terrain == "Chw" or terrain == "Cm" or terrain == "Km" or terrain == "Cme" or terrain == "Kme" then
			biome = "shallow_water"
		elseif terrain == "Chs" then
			biome = "reed"
		elseif water_height>level_water_deep_min and tags.water then
			biome = "deep_water"
		elseif water_height>level_water_shallow_min and tags.water then
			biome = "shallow_water"
		elseif water_height>level_water_ford_min and tags.water then
			biome = "ford"
		elseif water_height>level_water_reed_min  and tags.swamp then
			biome = "reed"
		elseif water_height>level_water_mud_min and tags.swamp then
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
		local snow = tile_map[index(x, y, "temperature")] < 0
		local water_height = tile_map[index(x, y, "water_height")]
		local moisture = tile_map[index(x, y, "soil_moisture")]
		local terrain = tile_map[index(x, y, "terrain")]
		if snow then
			biome = "snow"
		elseif terrain == "Chw" or terrain == "Cm" or terrain == "Km" or terrain == "Cme" or terrain == "Kme" then
			biome = "shallow_water"
		elseif terrain == "Chs" then
			biome = "reed"
		elseif water_height>level_water_deep_min and tags.water then
			biome = "deep_water"
		elseif water_height>level_water_shallow_min and tags.water then
			biome = "shallow_water"
		elseif water_height>level_water_ford_min and tags.water then
			biome = "ford"
		elseif water_height>level_water_reed_min  and tags.swamp then
			biome = "reed"
		elseif water_height>level_water_mud_min and tags.swamp then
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

local function monolith(loc,stone_type)
	local x,y = loc.x, loc.y
	stone_type = stone_type or stone(tile_map[index(x, y, "stone")])
	local monolith = "scenery/monolith"..math.random(1,4)..".png"
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	return monolith..generate_stone_color(stone_type,loc)..flip..submerge_tile_string(x,y,true, -2.5, math.random(-5,5))
	--local condition = "red > 60 and green > 60 and blue > 60"
	--"~CHAN(if("..condition..", red*1.5, red+30), if("..condition..", green*1.5, green+30), if("..condition..", blue*1.5, blue+30))"
end

local function place_monolith(loc,stone_type)
	local x,y = loc.x,loc.y
	tile_map[index(x, y, "item")] = monolith(loc,stone_type)
	-- wesnoth.map.add_label({x=x,y=y,text=stone_type}) --for debuging --TODO Durzi, you can find the rock types, that you dislike with this... I'm not 100% sure with all of them either... but I was on this for 2 weeks ( x.x ) so I cannot really tell now
end

local function imonolith(i,stone_type)
	stone_type = stone_type or stone(tile_map[iindex(i, "stone")])
	local monolith = "scenery/monolith"..math.random(1,4)..".png"
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	return monolith..igenerate_stone_color(stone_type,i)..flip..isubmerge_tile_string(i,true, -2.5, math.random(-5,5))
	--local condition = "red > 60 and green > 60 and blue > 60"
	--"~CHAN(if("..condition..", red*1.5, red+30), if("..condition..", green*1.5, green+30), if("..condition..", blue*1.5, blue+30))"
end

local function iplace_monolith(i,stone_type)
	tile_map[iindex(i, "item")] = imonolith(i,stone_type)
	-- wesnoth.map.add_label({x=x,y=y,text=stone_type}) --for debuging --TODO Durzi, you can find the rock types, that you dislike with this... I'm not 100% sure with all of them either... but I was on this for 2 weeks ( x.x ) so I cannot really tell now
end

local function rock(loc,stone_type)
	local x,y = loc.x, loc.y
	stone_type = stone_type or stone(tile_map[index(x, y, "stone")])
	local rock = "scenery/rock"..math.random(1,4)..".png"
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	return rock..generate_stone_color(stone_type,loc)..flip..submerge_tile_string(x,y,true, -2.5, math.random(-5,5))
end

local function place_rock(loc,stone_type)
	local x,y = loc.x,loc.y
	tile_map[index(x, y, "item")] = rock(loc,stone_type)
	-- wesnoth.map.add_label({x=x,y=y,text=stone_type}) --for debuging --TODO Durzi, you can find the rock types, that you dislike with this... I'm not 100% sure with all of them either... but I was on this for 2 weeks ( x.x ) so I cannot really tell now
end

local function irock(i,stone_type)
	stone_type = stone_type or stone(tile_map[iindex(i, "stone")])
	local rock = "scenery/rock"..math.random(1,4)..".png"
	local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
	return rock..igenerate_stone_color(stone_type,i)..flip..isubmerge_tile_string(i,true, -2.5, math.random(-5,5))
end

local function iplace_rock(i,stone_type)
	tile_map[iindex(i, "item")] = irock(i,stone_type)
end

local function village(t,snow,desert,damaged)
	--adobe,tent,orcish,elven,cottage,human,windmill,stone,tropical,drake,cave,dwarven,hut,cabin,igloo,swamp,merfolk
	local v = ""
	if not t then
		--TODO
	end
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

local function iupdate_tile_tags(i,clear_all)
	local index_2=iindex(i)+1 --terrain_tag_bitmask is the first one
	if clear_all then
		tile_map[index_2]=0
	end
    local mask=tile_map[index_2]
	local is_type=false
	local is_flatland=true
	local is_keep=false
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
		is_keep=is_type
		set_bit()

		bit=tile_terrain_tag_bits["camp"]
		is_type=is_keep or terrain_type_sets[14][str_terrain]
		set_bit()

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
	local is_keep=false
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
		is_keep=is_type
		set_bit()

		bit=tile_terrain_tag_bits["camp"]
		is_type=is_keep or terrain_type_sets[14][str_terrain]
		set_bit()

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
	end

	tile_map[index_2]=mask --update the terrain_tag_bitmask
end


local function generate_water_and_sediment_flow(adj_map, offset)
	local TAG_HEIGHT = tile_tags_indices["height"]
	local TAG_WH = tile_tags_indices["water_height"]
	local TAG_WHCHANGE = tile_tags_indices["water_height_change"]
	local TAG_SEDIMENT = tile_tags_indices["water_sediment"]
	local TAG_SDCHANGE = tile_tags_indices["water_sediment_change"]
	local TAG_FLOW = tile_tags_indices["water_flow"]

	local shuffled_indices = {}--TODO this approach is kinda weird... maybe overcomplicating it
	for i=1,all_tiles_count do
		shuffled_indices[i]=i
	end
	shuffle_array(shuffled_indices)

	for j = 1, #shuffled_indices do
		local idx = shuffled_indices[((j + offset - 1) % #shuffled_indices) + 1]
		local base = iindex(idx)

		local height = tile_map[base + TAG_HEIGHT]
		local water_height = tile_map[base + TAG_WH] or 0
		if water_height <= 0 then goto continue end

		local own_height = height + water_height
		local adj_list = adj_map[idx]
		local num_edges = 6 - #adj_list
		local height_fall_sum = 0
		local adjacent_falls = {}
		local sediment = tile_map[base + TAG_SEDIMENT] or 0

		if num_edges > 0 then
			local edge_loss = pour_over_edge * num_edges * (own_height - math.max(height, level_sea_surface))
			height_fall_sum = math.max(0, height_fall_sum + edge_loss)
		end

		for unused, i in ipairs(adj_list) do
			local ab = iindex(i)
			local adj_height = tile_map[ab + TAG_HEIGHT]
			local adj_wh = tile_map[ab + TAG_WH]
			local adj_whc = tile_map[ab + TAG_WHCHANGE]
			local fall = own_height - (adj_height + adj_wh + adj_whc)

			if fall > 0 then
				height_fall_sum = height_fall_sum + fall
				adjacent_falls[#adjacent_falls + 1] = {i = ab, h = fall}
			end
		end

		if height_fall_sum > 0 then
			local flow = math.min(water_height, height_fall_sum / 2)
			local sediment_to_move = sediment * (flow / water_height)

			tile_map[base + TAG_SDCHANGE] = tile_map[base + TAG_SDCHANGE] - sediment_to_move
			tile_map[base + TAG_WHCHANGE] = tile_map[base + TAG_WHCHANGE] - flow
			tile_map[base + TAG_FLOW] = flow

			for _, f in ipairs(adjacent_falls) do
				local share = f.h / height_fall_sum
				tile_map[f.i + TAG_WHCHANGE] = tile_map[f.i + TAG_WHCHANGE] + flow * share
				tile_map[f.i + TAG_SDCHANGE] = tile_map[f.i + TAG_SDCHANGE] + sediment_to_move * share
			end
		end

		::continue::
	end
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
		while not queue.is_empty() do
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
				else
					direction=direction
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

				if not on_bridge and do_ford_passage and (new_water_height>level_water_deep_min or new_tags.ice or new_tags.bridge) then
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
			elseif tile_map[index(tile.x, tile.y, "water_height")]>level_water_regular_dirt_min or tags.forest then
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
	water_erosion_factor=math.min(1,water_erosion_factor+(water_erosion_factor*math.random()*randomize_factor))
	water_erosion_adjacent_factor=math.min(1,water_erosion_adjacent_factor+(water_erosion_adjacent_factor*math.random()*randomize_factor))
	pour_over_edge=math.min(1,pour_over_edge+(pour_over_edge*math.random()*randomize_factor))
	forest_avoid_sea_factor=forest_avoid_sea_factor+(forest_avoid_sea_factor*math.random()*randomize_factor)
	sediment_carry_factor=math.min(1,sediment_carry_factor+(sediment_carry_factor*math.random()*randomize_factor))
	river_extra_sediment_carry_factor=math.min(1,river_extra_sediment_carry_factor+(river_extra_sediment_carry_factor*math.random()*randomize_factor))
	map_smoothing_factor=math.min(1,map_smoothing_factor+(map_smoothing_factor*math.random()*randomize_factor))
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
			end
		end

		for key,index in pairs(tile_tags_indices) do
			tile_tags_numbered[index]=key
		end
		index_tag_count=#tile_tags_numbered

		smooth_tile_map("rubble", 1)
		mode_smooth_tile_map("stone",30,5)--bigger numbers, bigger areas with same rock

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
		map_smoothing_factor=random_bell_curve(8)
		roads_multiplier=math.floor(random_bell_curve(5)*5.5)
		flatland_terrain_portion=random_bell_curve(8)*100
		local max_forest_count=flatland_terrain_portion
		local snow_percentage=0
		if math.random()>0.1 then
			mountain_terrain_portion=random_bell_curve(5)*50
			max_forest_count=max_forest_count+mountain_terrain_portion//2
		end
		if math.random()>0.5 then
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
		if math.random()>0.1 then
			forest_terrain_portion=random_bell_curve(5)*random_bell_curve(5)*max_forest_count
		end
		if math.random()>0.3 then
			seawater_terrain_portion=random_bell_curve(5)*40
		end
		if math.random()>0.1 then
			freshwater_terrain_portion=random_bell_curve(5)*30
		end
		if math.random()>0.1 then
			swamp_terrain_portion=random_bell_curve(5)*30
		end
	end
	if fully_randomize == "old" then --sorry Durzi, keep it for mine testing for now (I know it's ugly)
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
	mountain_terrain_goal=math.floor(mountain_terrain_factor*map_playable_tile_count+0.5)
	desert_terrain_goal=math.floor(desert_terrain_factor*map_playable_tile_count+0.5)
	forest_terrain_goal=math.floor(forest_terrain_factor*map_playable_tile_count+0.5)
	seawater_terrain_goal=math.floor(seawater_terrain_factor*map_playable_tile_count+0.5)
	freshwater_terrain_goal=math.floor(freshwater_terrain_factor*map_playable_tile_count+0.5)
	snow_terrain_goal=math.floor(math.min(1,snow_terrain_factor)*map_playable_tile_count+0.5)
	swamp_terrain_goal=math.floor(swamp_terrain_factor*map_playable_tile_count+0.5)
	flatland_terrain_goal=math.floor(flatland_terrain_factor*map_playable_tile_count+0.5)

	do --Get player/ai data
		local unnamed_team_count=1
		local team_1_count=1
		local team_2_count=1
		local team_1_name=""
		local team_2_name=""
		for i, side in ipairs(wesnoth.sides) do
			do --check team
				local team_name=side.team_name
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
		local x,y = temp_i % 100 + 1, temp_i // 100 + 1
		if lowest_point_data[3]>=highest_point_data[3] then --get the longest path we got
			local i2 = lowest_point_data[2]
			local temp_i2 = i2 - 1--to x,y conversion
			local x2,y2 = temp_i2 % 100 + 1, temp_i2 // 100 + 1
			angle=math.atan(y-y2, x-x2)
		else
			local i2 = highest_point_data[2]
			local temp_i2 = i2 - 1--to x,y conversion
			local x2,y2 = temp_i2 % 100 + 1, temp_i2 // 100 + 1
			angle=math.atan(y-y2, x-x2)+math.pi
		end
		angle=angle%(2*math.pi)
		tile_map[iindex(i, "slope_direction")]=angle
	end
end

local function tilt_height_map()
	local maps={}
	local tilt_height_map={}
	for i = 1, all_tiles_count do
		tilt_height_map[i]={}
	end

	local function normalize_map(map, max_height, set_tilt_angle)--Why normalizing so many times? Why the tilt and angle matters here?
		local lowest_point=0
		local highest_point=0
		local offset=0
		local normalization_factor=0
		local lowest_point_i=0
		local highest_point_i=0

		--Get min and max values
		for i = 1, all_tiles_count do
			if i == 1 then--TODO why this???
				lowest_point=map[i]
				highest_point=map[i]
			end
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
			local lowest_point_x, lowest_point_y = temp_index % 100 + 1, temp_index // 100 + 1
			temp_index = highest_point_i - 1 --to x,y conversion
			local highest_point_x, highest_point_y = temp_index % 100 + 1, temp_index // 100 + 1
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
		if highest_point~=max_height then
			normalization_factor=max_height/highest_point
			for i = 1, all_tiles_count do
				map[i]=map[i]*normalization_factor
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

	function tilt_hill_or_basin_at_edge(doHill)
		local tilt=-1 --Hill
		if not doHill then
			tilt=1 --Basin
		end

		--Decide on the start point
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

	function tilt_hill_or_basin_in_middle(doHill)
		local x=math.floor(bounded_bell_curve(5)*(map_width+1)+0.5)
		local y=math.floor(bounded_bell_curve(5)*(map_height+1)+0.5)
		local tilt=-1 --Hill
		if not doHill then
			tilt=1 --Basin
		end
		local i = y*map_width2+x+1

		return multiplied_distance_map(i,tilt)

	end

	function tilt_ridge_or_valley(doRidge)--clamped the sides to map borders... ading the old wave function and less precise random path algorythm may be better sollution... idk if it's issue now tho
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
				start_y=math.floor(bounded_bell_curve(0.5)*(map_height+1)+0.5)
			elseif side==2 then
				start_x=math.floor(bounded_bell_curve(0.5)*(map_width+1)+0.5)
				start_y=0
			elseif side==3 then
				start_x=map_width+1
				start_y=math.floor(bounded_bell_curve(0.5)*(map_height+1)+0.5)
			else
				start_x=math.floor(bounded_bell_curve(0.5)*(map_width+1)+0.5)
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
				end_y=math.floor(bounded_bell_curve(0.5)*(map_height+1)+0.5)
			elseif side==2 then
				end_x=math.floor(bounded_bell_curve(0.5)*(map_width+1)+0.5)
				end_y=0
			elseif side==3 then
				end_x=map_width+1
				end_y=math.floor(bounded_bell_curve(0.5)*(map_height+1)+0.5)
			else
				end_x=math.floor(bounded_bell_curve(0.5)*(map_width+1)+0.5)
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

	local function apply_to_base_height_map(map)
		for i = 1, all_tiles_count do
			tile_map[iindex(i, "height")]=tile_map[iindex(i, "height")]+map[i]
		end
	end

	--Vars
	local tilt_option_count=4
	local max_count=math.random(1,tilt_option_count)
	local map_count=0
	local tilt_strength=0
	local sum_check=map_shape_factor_normal_slope+map_shape_factor_side_hill_isle+map_shape_factor_side_crater_lake+map_shape_factor_middle_hill_isle+map_shape_factor_middle_crater_lake+map_shape_factor_ridge+map_shape_factor_valley_river
	if sum_check==0 then
		map_shape_factor_normal_slope=1
	end

	--pick what tilt types to do
	while map_count==0 do

		--Chance to do a hill/ilse at map edge
		if math.random()<map_shape_factor_side_hill_isle*2 then
			map_count=map_count+1
			maps[map_count]=tilt_hill_or_basin_at_edge(true)
			tilt_strength=map_shape_factor_side_hill_isle+math.random()*(1-map_shape_factor_side_hill_isle)
			test = maps[map_count]
			maps[map_count]=normalize_map(maps[map_count],tilt_strength)
		end
		tilt_option_count=tilt_option_count-1

		--Chance to do a crater/lake at map edge
		if math.random()<map_shape_factor_side_crater_lake*2 then
			map_count=map_count+1
			maps[map_count]=tilt_hill_or_basin_at_edge(false)
			tilt_strength=map_shape_factor_side_crater_lake+math.random()*(1-map_shape_factor_side_crater_lake)
			maps[map_count]=normalize_map(maps[map_count],tilt_strength)
		end
		tilt_option_count=tilt_option_count-1

		--Chance to do tilt_by_gradiant tilt
		if math.random()<map_shape_factor_normal_slope*2 then
			map_count=map_count+1
			maps[map_count]=tilt_by_gradiant()
			tilt_strength=map_shape_factor_normal_slope+math.random()*(1-map_shape_factor_normal_slope)
			maps[map_count]=normalize_map(maps[map_count],tilt_strength)
		end
		tilt_option_count=tilt_option_count-1

		--Chance to do a hill/ilse in the middle of map
		if math.random()<map_shape_factor_middle_hill_isle*2 then
			map_count=map_count+1
			maps[map_count]=tilt_hill_or_basin_in_middle(true)
			tilt_strength=map_shape_factor_middle_hill_isle+math.random()*(1-map_shape_factor_middle_hill_isle)
			maps[map_count]=normalize_map(maps[map_count],tilt_strength)
		end
		tilt_option_count=tilt_option_count-1

		--Chance to do a crater/lake in the middle of map
		if math.random()<map_shape_factor_middle_crater_lake*2 then
			map_count=map_count+1
			maps[map_count]=tilt_hill_or_basin_in_middle(false)
			tilt_strength=map_shape_factor_middle_crater_lake+math.random()*(1-map_shape_factor_middle_crater_lake)
			maps[map_count]=normalize_map(maps[map_count],tilt_strength)
		end
		tilt_option_count=tilt_option_count-1

		--Chance to do ridge
		if math.random()<map_shape_factor_ridge*2 then
			map_count=map_count+1
			maps[map_count]=tilt_ridge_or_valley(true)
			tilt_strength=map_shape_factor_ridge+math.random()*(1-map_shape_factor_ridge)
			maps[map_count]=normalize_map(maps[map_count],tilt_strength)
		end
		tilt_option_count=tilt_option_count-1

		--Chance to do valley/river
		if math.random()<map_shape_factor_valley_river*2 then
			map_count=map_count+1
			maps[map_count]=tilt_ridge_or_valley(false)
			tilt_strength=map_shape_factor_valley_river+math.random()*(1-map_shape_factor_valley_river)
			maps[map_count]=normalize_map(maps[map_count],tilt_strength)
		end
		tilt_option_count=tilt_option_count-1
	end

	--Merge maps to 1 tilt_height_map and apply it to base_height_map
	tilt_height_map=merge_maps(maps)
	tilt_height_map=normalize_map(tilt_height_map,map_max_tilt_height,true)
	apply_to_base_height_map(tilt_height_map)
end

local function create_heights()
	local mountain_system = 0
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
				finish = 1 + math.floor(temp_index % 100 + 1 + math.cos(angle) * section_length) + math.floor(temp_index // 100 + 1 + math.sin(angle) * section_length) * map_width2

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
						distance = ihex_distance(location, tile)	--TODO,the cauculation of distance is redundant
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
	smooth_tile_map("height", map_smoothing_factor*25, map_smoothing_factor, 15 - (map_smoothing_factor * 15))

	-- Fill out steepness map
	local adjacent_height_sum = 0
	local adjacent_count = 0
	for i = 1, all_tiles_count do
		adjacent_count = 0
		adjacent_height_sum = 0
		for _, i2 in ipairs(iget_ring(i, 1, 1)) do
			adjacent_count = adjacent_count + 1
			adjacent_height_sum = adjacent_height_sum + tile_map[iindex(i2, "height")]
		end
		tile_map[iindex(i, "steepness")] = math.max(0, tile_map[iindex(i, "height")] - (adjacent_height_sum / adjacent_count))
	end

	if desert_mountains_chosen then
		smooth_tile_map("steepness", math.random(2, 6))
	else
		smooth_tile_map("steepness", math.random(5, 15))
	end
end

local function fill_lakes_and_ocean()
	local lowest_flow_map={}
	local change_found=false

	--Shift level_sea_surface so that we reach the targeted sea tiles
	if seawater_terrain_goal>0 then
		local candidate_list={}
		for i = 1, all_tiles_count do
			candidate_list[i]={tile_map[iindex(i, "height")],i}
		end

		--Sort
		table.sort(candidate_list, function(a, b) return a[1] < b[1] end)

		--Set level_sea_surface
		for i,t in ipairs(candidate_list) do
			if i>=seawater_terrain_goal or i==all_tiles_count then
				level_sea_surface=t[1]
				break
			end
		end
	end

	--fill out lowest_flow_map at start to highest possible height
	for i = 1, all_tiles_count do
		lowest_flow_map[i]=map_max_tilt_height+map_max_noise_height
	end

	local function get_lowest_flow_adjacent(i) --Gets the lowest nearby height that a water can flow off the map at (builds a path of least resistance)
		local adjacents=iget_ring(i, 1, 1)--MERGE
		local lowest_point=-1
		local point=0

		if #adjacents~=6 then
			lowest_point=0 --At the edge
		else
			for _, i2 in ipairs(adjacents) do
				point=math.max(tile_map[iindex(i2, "height")], lowest_flow_map[i2])
				if lowest_point==-1 or (point < lowest_point) then
					lowest_point=point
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
		for i = all_tiles_count, 1 do
			lowest_flow_map[i]=get_lowest_flow_adjacent(i)
		end

		if not change_found then
			break
		end
	end

	--fill out water map
	for i = 1, all_tiles_count do
		tile_map[iindex(i, "water_height")]=math.max(0, math.max(lowest_flow_map[i], level_sea_surface) - tile_map[iindex(i, "height")])
	end
end

local function create_temperature_map()
	for i = 1, all_tiles_count do
		if tile_map[iindex(i, "height")] then
			tile_map[iindex(i, "temperature")]=max_temperature - (tile_map[iindex(i, "height")]+tile_map[iindex(i, "water_height")])/(map_max_noise_height+map_max_tilt_height)*30
		end
	end
end

local function create_rain_map() --could be redone simpler by making 2 weighted winds/weathers in 2 hex directions, then combining the values at the end.

	--Vars
	local random_angle_offset=(math.pi*2*(random_bell_curve(1)-0.5))
	wind_angle=(map_tilt_angle+random_angle_offset) % (2 * math.pi) --360 degree arc (0-2*pi) normalized towards map_tilt_angle
	local map_stripes={}
	local air_moisture_map={}
	local air_temperature_map={}
	local rain_sum=0
	local average_steepness=0
	local steepness_scaler=0
	local direction_1,direction_2=0,0
	local weight_1,weight_2=0,0

	do --get steepness data
		local sum=0
		local val=0
		local val_max=0
		local steepness_offset=iindex(1, "steepness")
		local water_offset=iindex(1, "water_height")
		local index_multiplier=#tile_tags_numbered
		for i=1,all_tiles_count do
			if tile_map[(i-1)*index_multiplier+water_offset]<1 then
				val=tile_map[(i-1)*index_multiplier+steepness_offset]
				sum=sum+val
				if val>val_max then
					val_max=val
				end
			end
		end
		average_steepness=sum/all_tiles_count
		steepness_scaler=5/(val_max-average_steepness)
	end

	do --Get two direction indices (1–6) and weights based on wind angle
		local reduction_count=0
		local reduced_angle=wind_angle+math.pi
		while true do
			local nr=math.pi/3
			if reduced_angle>nr/2 then
				reduced_angle=reduced_angle-nr
				reduction_count=reduction_count+1
			else
				break
			end
		end
		local dot_x=math.cos(reduced_angle)
		local dot_y=math.sin(reduced_angle)
		local distance_1=math.sqrt((dot_x-0.866)^2+(dot_y+0.5)^2)
		local distance_2=math.sqrt((dot_x-0.866)^2+(dot_y-0.5)^2)
		weight_1=distance_2/(distance_1+distance_2)
		weight_2=distance_1/(distance_1+distance_2)
		direction_1=(1+reduction_count)%6+1
		direction_2=(2+reduction_count)%6+1
	end

	do --get weather front stripes (line s perpendicular to the wind on order of wind direction)
	--TODO convert to indexes, if possible...
		local wind_dx = math.cos(wind_angle)
		local wind_dy = math.sin(wind_angle)
		local perp_dx = math.cos(wind_angle + math.pi / 2)*1.8 --adjust due to hex grid distortion
		local perp_dy = math.sin(wind_angle + math.pi / 2)
		local center_x = (map_width + 1) // 2
		local center_y = (map_height + 1) // 2
		local taken = {}
		for x = 0, map_width + 1 do
			air_moisture_map[x]={}
			air_temperature_map[x]={}
			taken[x] = {}
		end
		local side_length = math.max(map_width,map_height)+1
		local stripe_count = 1

		local function round_point(x, y)
			return {x = math.floor(x + 0.5), y = math.floor(y + 0.5)}
		end

		local function offset_hex(x, y, dx, dy)
			local new_x = x + dx
			local parity = new_x % 2
			local new_y = y + dy
			if dx % 2 ~= 0 then
				if parity == 0 then
					new_y = new_y - 1
				end
			end
			return math.floor(new_x + 0.5), math.floor(new_y + 0.5)
		end

		local base_start = round_point(center_x - side_length * perp_dx, center_y - side_length * perp_dy)
		local base_end   = round_point(center_x + side_length * perp_dx, center_y + side_length * perp_dy)
		local base_line = hex_line(base_start, base_end, true)

		--create lines/stripes
		for i = -side_length, side_length do
			local stripe = {}
			local offset_x = math.floor(i * wind_dx+0.5)
			local offset_y = math.floor(i * wind_dy+0.5)
			for _, tile in ipairs(base_line) do
				local x, y = offset_hex(tile.x, tile.y, offset_x, offset_y)
				if is_on_map({x = x, y = y}) and not taken[x][y] then
					table.insert(stripe, {x = x, y = y})
					taken[x][y] = stripe_count

					do --backfill (the distance between stripes is sometimes 2 tiles thick)
						local tile_1,tile_2=get_adjacant_in_direction({x = x, y = y}, direction_1),get_adjacant_in_direction({x = x, y = y}, direction_2)
						if is_on_map(tile_1) and not taken[tile_1.x][tile_1.y] then
							table.insert(stripe, {x = tile_1.x, y = tile_1.y})
							taken[tile_1.x][tile_1.y] = stripe_count
						end
						if is_on_map(tile_2) and not taken[tile_2.x][tile_2.y] then
							table.insert(stripe, {x = tile_2.x, y = tile_2.y})
							taken[tile_2.x][tile_2.y] = stripe_count
						end
					end
				end
			end
			if #stripe ~= 0 then
				map_stripes[stripe_count] = stripe
				stripe_count = stripe_count + 1
			end
		end

		--fill out missing tiles
		for x=0,map_width+1 do
			for y=0,map_height+1 do
				if not taken[x][y] then
					local total=0
					local count=0
					for i,tile in pairs(get_ring({x=x,y=y}, 1, 1)) do
						if taken[tile.x][tile.y] then
							total=total+taken[tile.x][tile.y]
							count=count+1
						end
					end
					taken[x][y]=math.ceil(total/count)
					table.insert(map_stripes[taken[x][y]], {x = x, y = y})
				end
			end
		end

		-- do--debug
			-- for i, stripe in pairs(map_stripes) do
				-- for _, tile in ipairs(stripe) do
					-- wesnoth.map.add_label({x = tile.x, y = tile.y, text = tostring(i)})
				-- end
			-- end

			-- -- Add wind direction line "A"
			-- local wind_end = round_point(center_x + wind_dx * 30, center_y + wind_dy * 30)
			-- local wind_line = hex_line({x = center_x, y = center_y}, wind_end)
			-- for _, tile in ipairs(wind_line) do
				-- wesnoth.map.add_label({x = tile.x, y = tile.y, text = "A"})
			-- end
		-- end
	end

	--Handle wind by iterating over wind stripes
	do
		local function get_values_from_outside_map(tile)
			local temp=tile_map[index(tile.x, tile.y, "temperature")]
			local steepness=tile_map[index(tile.x, tile.y, "steepness")]
			local moisture=0
			local elevated_tile=1
			if steepness>average_steepness then
				elevated_tile=1+(steepness-average_steepness)*steepness_scaler
			end
			temp=temp-10+incoming_air_temp_offset
			moisture=((temp+50)*(0.4+0.6/elevated_tile))*(math.random()/10+0.45)
			return {temp,moisture}
		end

		local function get_values_from_adjacent_tile(tile)
			if is_on_map(tile) and air_moisture_map[tile.x][tile.y] then
				return {air_temperature_map[tile.x][tile.y], air_moisture_map[tile.x][tile.y]}
			else
				return false
			end
		end

		local function process_tile(tile) -- get incoming air from 2 adjacent tiles. Combine them and alter a bit depending on terrain. Set the data in local maps
			local tile_1,tile_2=get_adjacant_in_direction(tile, direction_1),get_adjacant_in_direction(tile, direction_2)
			local values_1,values_2=get_values_from_adjacent_tile(tile_1),get_values_from_adjacent_tile(tile_2)
			if (is_on_map(tile_1) and not values_1) or (is_on_map(tile_2) and not values_2) then
				return false -- one of the tiles before this one has not yet been processed
			end
			if not values_1 then
				values_1=get_values_from_outside_map(tile)
			end
			if not values_2 then
				values_2=get_values_from_outside_map(tile)
			end

			--merge values
			local temp=values_1[1]*weight_1+values_2[1]*weight_2
			local moisture=values_1[2]*weight_1+values_2[2]*weight_2
			air_temperature_map[tile.x][tile.y]=temp
			air_moisture_map[tile.x][tile.y]=moisture

			return true
		end

		local function smooth_stripe(stripe)
			local updated_array = {}
			for x = 0, map_width + 1 do
				updated_array[x]={}
			end

			-- Smoothing iterations
			for _,tile in pairs(stripe) do
				local current_temp=air_temperature_map[tile.x][tile.y]
				local current_moisture=air_moisture_map[tile.x][tile.y]
				local temp_sum=current_temp
				local moisture_sum=current_moisture
				local adj_count=1
				for i,adj_tile in ipairs(get_ring(tile,1,1)) do
					if air_moisture_map[adj_tile.x][adj_tile.y] then
						temp_sum=temp_sum+air_temperature_map[adj_tile.x][adj_tile.y]
						moisture_sum=moisture_sum+air_moisture_map[adj_tile.x][adj_tile.y]
						adj_count=adj_count+1
					end
				end
				local avg_temp = temp_sum / adj_count
				local avg_moisture = moisture_sum / adj_count
				local altered_temp=current_temp+(avg_temp-current_temp)/4
				local altered_moisture=current_moisture+(avg_moisture-current_moisture)/4
				updated_array[tile.x][tile.y]={altered_temp, altered_moisture}
			end

			-- Copy final values to maps
			for y = 0, map_height + 1 do
				for x = 0, map_width + 1 do
					if updated_array[x][y] then
						air_temperature_map[x][y]=updated_array[x][y][1]
						air_moisture_map[x][y]=updated_array[x][y][2]
					end
				end
			end
		end

		local function terrain_based_adjustments(stripe)
			for _,tile in pairs(stripe) do
				local temp=air_temperature_map[tile.x][tile.y]
				local moisture=air_moisture_map[tile.x][tile.y]
				local steepness=tile_map[index(tile.x, tile.y, "steepness")]
				local water_height=tile_map[index(tile.x, tile.y, "water_height")]
				local evaporation_factor=(temp+50)/50
				local moisture_max=0
				local moisture_perc=0
				local rain_amount=0
				local evaporation=0
				local elevated_tile=1
				if steepness>average_steepness then
					elevated_tile=1+(steepness-average_steepness)*steepness_scaler
				end
				temp=temp-2+(tile_map[index(tile.x, tile.y, "temperature")]-temp)/10 --adjust based on ground temp
				moisture_max=(temp+50)*(0.4+0.6/elevated_tile)
				moisture_perc=moisture/moisture_max
				rain_amount=0.5*math.min(1,moisture_perc^6)
				if moisture_perc>1 then --add rain if air_moisture_max exceeded
					rain_amount=math.max(rain_amount,(moisture_perc-1)*moisture_max)
				end
				if moisture_perc<1 then
					if water_height>1 then --lakes and sea
						evaporation=(evaporation_factor*0.3*(1-moisture_perc)^6)
					else
						evaporation=(evaporation_factor*0.1*(1-moisture_perc)^6)
					end
				end
				rain_amount=rain_amount-evaporation
				rain_sum=rain_sum+rain_amount
				air_moisture_map[tile.x][tile.y]=math.max(0,moisture-rain_amount)
				tile_map[index(tile.x, tile.y, "rain")]=rain_amount --set to rain map
				tile_map[index(tile.x, tile.y, "temperature_air")]=temp --set to temperature_air map
			end
		end

		local function normalize_rain()
			local rain_adjust=(average_rain-rain_sum/all_tiles_count)
			for x = 0, map_width+1 do
				for y = 0, map_height+1 do
					local rain=tile_map[index(x, y, "rain")]
					tile_map[index(x, y, "rain")]=rain+rain_adjust
				end
			end
		end

		for i,stripe in ipairs(map_stripes) do
			local count=0
			while count<#stripe do
				for i=1,#stripe do
					if not air_moisture_map[stripe[i].x][stripe[i].y] then
						if process_tile(stripe[i]) then --merge values from adjacent tiles
							count=count+1
						end
					end
				end
			end
			smooth_stripe(stripe)
			terrain_based_adjustments(stripe) -- alters values based on terrain and set rain and air temp to tile_map
		end
		normalize_rain() --normalizes rain amount so it matches the average rain input
	end

end

local function simulate_moving_water() --MERGE may be simplified in the future
	local TAG_HEIGHT = tile_tags_indices["height"]
	local TAG_WH = tile_tags_indices["water_height"]
	local TAG_WHCHANGE = tile_tags_indices["water_height_change"]
	local TAG_SEDIMENT = tile_tags_indices["water_sediment"]
	local TAG_SDCHANGE = tile_tags_indices["water_sediment_change"]
	local TAG_FLOW = tile_tags_indices["water_flow"]
	local TAG_RAIN = tile_tags_indices["rain"]

	-- Precompute adjacency and shuffled tile list
	local adj_map = {}

	for i = 1, all_tiles_count do
		adj_map[i]=adjacent_locations[i]--TODO if the creation of adj_map increases perforance, we should make one at variable inicialization, and then use it later for adjacent tiles too
	end

	--local river_extra_depth = level_water_deep_min - (level_water_deep_min - level_water_shallow_min) / 2
	local old_max_flow, new_max_flow_found = 0, 0
	local river_tiles = {}
	local river_water_height_sum, river_count = 0, 0
	local river_depth_max = 0

	for iter = 1, water_simulation_iterations do
		old_max_flow = new_max_flow_found
		new_max_flow_found = 0
		local offset = math.random(all_tiles_count)

		generate_water_and_sediment_flow(adj_map, offset)--TODO

		if river_water_height_sum > 0 and river_count > 0 then
			river_depth_max = (river_water_height_sum / river_count) * 0.1 * (all_tiles_count / river_count)
			river_water_height_sum = 0
		end

		for i = 1, all_tiles_count do
			local base = iindex(i)
			local wh = tile_map[base + TAG_WH] or 0
			local rain = tile_map[base + TAG_RAIN] or 0
			local divisor = math.max(1, water_simulation_iterations - iter - 4)
			tile_map[base + TAG_WHCHANGE] = tile_map[base + TAG_WHCHANGE] + (rain / divisor)

			local whc = tile_map[base + TAG_WHCHANGE] or 0
			local total_wh = wh + whc
			if total_wh <= 0 then goto continue end

			local flow = tile_map[base + TAG_FLOW] or 0
			local velocity = flow / math.max(wh, 1e-5)
			local sediment_carry_capacity = sediment_carry_factor * total_wh * velocity
			local height = tile_map[base + TAG_HEIGHT]

			if iter > (water_simulation_iterations // 2) then
				if river_tiles[i] then
					if river_depth_max > total_wh then
						sediment_carry_capacity = sediment_carry_capacity * river_extra_sediment_carry_factor
					end
				elseif flow > old_max_flow * 0.5 and height > level_sea_surface - 20 then
					river_tiles[i] = true
					if river_depth_max > total_wh then
						sediment_carry_capacity = sediment_carry_capacity * river_extra_sediment_carry_factor
					end
				end
			end

			if height > level_sea_surface - 20 and flow > new_max_flow_found then
				new_max_flow_found = flow
			end

			if iter == ((water_simulation_iterations // 4) + 1) and river_tiles[i] then
				river_water_height_sum = river_water_height_sum + total_wh
				river_count = river_count + 1
			end

			local sediment = (tile_map[base + TAG_SEDIMENT] or 0) + (tile_map[base + TAG_SDCHANGE] or 0)
			local sediment_change = sediment_carry_capacity - sediment
			if sediment_change > 0 then
				sediment_change = sediment_change * water_erosion_factor
				if river_tiles[i] then
					sediment_change = sediment_change * 5
				end
			else
				sediment_change = 0
			end

			tile_map[base + TAG_SDCHANGE] = tile_map[base + TAG_SDCHANGE] + sediment_change
			tile_map[base + TAG_WHCHANGE] = tile_map[base + TAG_WHCHANGE] + sediment_change

			tile_map[base + TAG_WH] = tile_map[base + TAG_WH] + tile_map[base + TAG_WHCHANGE]
			tile_map[base + TAG_SEDIMENT] = tile_map[base + TAG_SEDIMENT] + tile_map[base + TAG_SDCHANGE]
			tile_map[base + TAG_HEIGHT] = tile_map[base + TAG_HEIGHT] - sediment_change

			if iter ~= water_simulation_iterations then
				tile_map[base + TAG_WHCHANGE] = 0
				tile_map[base + TAG_SDCHANGE] = 0
				tile_map[base + TAG_FLOW] = 0
			end

			::continue::
		end
	end
end

local function update_temperature_map()
	--Air temp effect
	for i = 1, all_tiles_count do
		tile_map[iindex(i, "temperature")]=tile_map[iindex(i, "temperature")]+(tile_map[iindex(i, "temperature_air")]-tile_map[iindex(i, "temperature")])/2
	end--Shadow from nearby heights temp effect
	local steepness=0
	local steepness_level=0
	local steepness_adjacent=0
	local steepness_adjacent_level=0
	for i = 1, all_tiles_count do
		if tile_map[iindex(i, "height")] then
			steepness=tile_map[iindex(i, "steepness")]
			if steepness>level_steepness_impassable_mountains_min then
				steepness_level=2.5
			elseif steepness>level_steepness_mountains_min then
				steepness_level=2
			elseif steepness>level_steepness_hills_min then
				steepness_level=1.5
			else
				steepness_level=1
			end
			for iter,i2 in ipairs(adjacent_locations[i]) do
				if tile_map[iindex(i2, "height")] and (iter==2 or iter==4 or iter==6) then --se, s ,sw --That isn't true any more --TODO, rething?
					steepness_adjacent=tile_map[iindex(i2, "steepness")]+tile_map[iindex(i2, "water_height")]
					if steepness_adjacent>level_steepness_impassable_mountains_min then
						steepness_adjacent_level=2.5
					elseif steepness_adjacent>level_steepness_mountains_min then
						steepness_adjacent_level=2
					elseif steepness_adjacent>level_steepness_hills_min then
						steepness_adjacent_level=1.5
					else
						steepness_adjacent_level=1
					end
					if steepness_adjacent_level>steepness_level then
						tile_map[iindex(i, "temperature")]=tile_map[iindex(i, "temperature")]-(steepness_adjacent_level-steepness_level)
					end
				end
			end
		end
	end

	--Shift the entire map down in temp so that we reach the targeted snow tiles
	if snow_terrain_goal>0 then
		local temp_adjust=0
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
				temp_adjust=t[1]
				break
			end
		end

		--Adjust all map temp
		for i = 1, all_tiles_count do
			tile_map[iindex(i, "temperature")]=tile_map[iindex(i, "temperature")]-temp_adjust
		end
	end
end

local function recalculate_water_thresholds()

	--Shift thresholds so that we reach the targeted freshwater tiles
	local candidate_list={}
	local count=0
	local water=0
	local water_tile_goal=freshwater_terrain_goal+seawater_terrain_goal
	if water_tile_goal==0 then
		level_water_deep_min=9999
		level_water_shallow_min=9999
		level_water_ford_min=9999
		level_steepness_reef_min=9999
		return
	end
	for i = 1, all_tiles_count do --removed the in-map condition iis_on_map(i,true)
		water=tile_map[iindex(i, "water_height")]
		if water>0 then
			count=count+1
			candidate_list[count]={water,i}
		end
	end
	water_tile_goal=math.min(count, water_tile_goal)

	--Sort
	table.sort(candidate_list, function(a, b) return a[1] > b[1] end)

	--Set water thresholds
	local deepwater_factor=0.05+(seawater_terrain_goal/(freshwater_terrain_goal+seawater_terrain_goal)*0.4) -- More deep water if sea is wanted
	local deep_goal=math.floor(water_tile_goal*deepwater_factor+0.5)
	local shallow_goal=math.floor((water_tile_goal-deep_goal)*0.7+0.5) --70% of	 leftover is shallow, rest is ford
	local reef_canidate_list={}
	local count_2=0
	local shallow_water_count=0
	local step=1
	for i,t in ipairs(candidate_list) do
		if step==1 then
			if count_2>=deep_goal then
				level_water_deep_min=t[1]
				step=step+1
			else
				count_2=count_2+1
			end
		end
		if step==2 then
			if count_2>=(shallow_goal+deep_goal) then
				level_water_shallow_min=t[1]
				step=step+1
			else
				count_2=count_2+1

				--Add reef canidates
				shallow_water_count=shallow_water_count+1
				reef_canidate_list[shallow_water_count]={tile_map[iindex(t[2], "steepness")],t[2]}
			end
		end
		if step==3 then
			if count_2>=water_tile_goal then
				level_water_ford_min=t[1]
				break
			else
				count_2=count_2+1
			end
		end

		if i==#candidate_list then
			if step==1 then
				level_water_deep_min=t[1]
			end
			if step<=2 then
				level_water_shallow_min=t[1]
			end
			if step<=3 then
				level_water_ford_min=t[1]
			end
		end

		--Issue warning
		if i==count and count_2<(freshwater_terrain_goal+seawater_terrain_goal) then
			wesnoth.interface.add_chat_message("Map generation issue: Could not find enough suitable tiles to put water on.")
		end
	end

	--Sort reef canidates
	table.sort(reef_canidate_list, function(a, b) return a[1] > b[1] end)

	--Set reef threshold
	local reef_goal=math.floor(shallow_water_count*reef_factor*(mountain_terrain_factor*0.3+0.03))
	local buffer_count=math.min(shallow_water_count,shallow_water_count//2+reef_goal)
	buffer_count=buffer_count//2 --Cut half away due to later having a water hight demand that removes 50% of shallow water as options
	reef_placement_chance=reef_goal/buffer_count
	for i,t in ipairs(reef_canidate_list) do
		if i>=reef_goal+buffer_count then
			level_steepness_reef_min=t[1]
		end
	end
end

local function recalculate_mountain_thresholds()
	local candidate_list={}
	local count=0
	local steepness=0
	local water=0
	local impassable_mountain_goal=0
	local mountain_goal=0

	if mountain_terrain_goal==0 then
		level_steepness_hills_min=9999
		level_steepness_mountains_min=9999
		level_steepness_impassable_mountains_min=9999
		return
	end

	--Make canidate list
	for i = 1, all_tiles_count do  --removed the in-map condition iis_on_map(i,true)
		steepness=tile_map[iindex(i, "steepness")]
		water=tile_map[iindex(i, "water_height")]
		if water<level_water_ford_min then
			count=count+1
			candidate_list[count]={steepness,i}
		end
	end

	--Issue warning
	if count<mountain_terrain_goal then
		wesnoth.interface.add_chat_message("Map generation issue: Could not find enough suitable tiles to put mountains on.")
		mountain_terrain_goal=count
	end

	--Set mountain type goals
	local mountain_goal=math.floor((mountain_terrain_goal-impassable_mountain_goal)*(0.5*random_bell_curve(2)))	--50%
	local impassable_mountain_goal=math.floor(mountain_goal*(0.4*random_bell_curve(2)))							--40% of mountains, this value is halved later on, hills gets remaining 30%-100%

	--Sort by steepness
	table.sort(candidate_list, function(a, b) return a[1] > b[1] end)

	--Set mountain steepness thresholds
	local step=1
	for i,t in ipairs(candidate_list) do
		if step==1 then
			if i>=impassable_mountain_goal then
				level_steepness_impassable_mountains_min=t[1]
				step=step+1
			end
		end
		if step==2 then
			if i>=(mountain_goal+impassable_mountain_goal) then
				level_steepness_mountains_min=t[1]
				step=step+1
			end
		end
		if step==3 then
			if i>=mountain_terrain_goal then
				level_steepness_hills_min=t[1]
				break
			end
		end
	end
end

local function recalculate_wetland_thresholds()
	local candidate_list={}
	local water_height=0
	local count=0
	for i = 1, all_tiles_count do  --removed the in-map condition iis_on_map(i,true)
		water_height=tile_map[iindex(i, "water_height")]
		--tile_map[iindex(i, "temperature")]>=0 and --TODO this is your comment Durzi, do you plan to account for frozen tiles?
		if tile_map[iindex(i, "steepness")]<level_steepness_hills_min and water_height<level_water_ford_min and water_height>0 and tile_map[iindex(i, "height")]>(level_sea_surface+swamp_sea_height_dif)then
			count=count+1
			candidate_list[count]={water_height,i}
		end
	end

	--Cut away some of swamp_terrain_goal to compensate for later adding kelp tiles, which counts as a swamp tile
	swamp_terrain_goal=math.floor(swamp_terrain_goal-(swamp_terrain_goal*0.3*(seawater_terrain_factor+freshwater_terrain_factor)))

	--Issue warning
	if count<swamp_terrain_goal then
		wesnoth.interface.add_chat_message("Map generation issue: Could not find enough suitable tiles to put swamps on.")
		swamp_terrain_goal=count
	end

	--Sort
	table.sort(candidate_list, function(a, b) return a[1] > b[1] end)

	--Set new thresholds
	local step=1
	if swamp_terrain_goal==0 then
		level_water_reed_min=level_water_ford_min
		level_water_mud_min=level_water_ford_min
		step=3
	end
	local reed_goal=math.floor(swamp_terrain_goal*(0.65+math.random()/5))
	local dark_dirt_goal=math.min(((count-swamp_terrain_goal)/5),(flatland_terrain_goal/10))*(0.75+math.random()/4)
	local regular_dirt_goal=math.min(((count-swamp_terrain_goal)/5),(flatland_terrain_goal/10))*(0.75+math.random()/4)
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

local function generate_soil_moisture()
	local max_water=level_water_regular_dirt_min
	local moisture=0
	local water=0
	local rainfall=0
	local evaporation=0

	for i = 1, all_tiles_count do
		water=tile_map[iindex(i, "water_height")]
		if water>=max_water then
			moisture=1 --Over saturation
		else
			moisture=water/max_water --Moisture from water above
		end
		tile_map[iindex(i, "soil_moisture")]=moisture
	end-- Smooth to simulate the groundwater being shared to adjacant tiles

	for i = 1, all_tiles_count do
		water=tile_map[iindex(i, "water_height")]
		moisture=tile_map[iindex(i, "soil_moisture")] --Get groundwater moisture
		rainfall=tile_map[iindex(i, "rain")]
		if rainfall<0 and moisture>0 then --Remove moisture from evaporation
			evaporation=-rainfall
			moisture=moisture/(1+evaporation)
		end
		if water>=max_water then
			moisture=water/max_water --Reset for max moisture over saturation
		else
			moisture=moisture+((1-moisture)*(water/max_water)) --Moisture from water on this tile
		end
		if moisture<1 and rainfall>0 then --Add moisture from rainfall
			moisture=moisture+(1-moisture)*math.min((1+rainfall)/10,1)
		end
		if moisture>2 then
			moisture=2
		end
		tile_map[iindex(i, "soil_moisture")]=moisture
	end

	smooth_tile_map("soil_moisture", math.random(5, 15))

	--add moisture to water tiles
	for i = 1, all_tiles_count do
		local water=tile_map[iindex(i, "water_height")]
		local moisture=tile_map[iindex(i, "soil_moisture")]
		if water>level_water_shallow_min then
			tile_map[iindex(i, "soil_moisture")]=moisture+10
		elseif water>level_water_ford_min then
			tile_map[iindex(i, "soil_moisture")]=moisture+4
		elseif water>level_water_mud_min then
			tile_map[iindex(i, "soil_moisture")]=moisture+2
		end
	end
end

local function recalculate_dryland_thresholds() --also does beaches
	local candidate_list={}
	local remaining_count=0

	do--First we handle beaches, since they counts as deserts in this game


		--TODO old code, for Durzi to review
		-- for x = 0, map_width + 1 do--Add sediment values
		-- 	for y = 0, map_height + 1 do
		-- 		tile_map[index(x, y, "is_beach")]=tile_map[index(x, y, "water_sediment")]
		-- 	end
		-- end--Smoothen beach_map
		-- for x = 0, map_width + 1 do --Fill canidate list and reset beach_map
		-- 	for y = 0, map_height + 1 do
		-- 		table.insert(candidate_list,{x=x,y=y,value=tile_map[index(x, y, "is_beach")]})
		-- 		tile_map[index(x, y, "is_beach")]=0
		-- 	end
		-- end

		for i = 1, all_tiles_count do
			table.insert(candidate_list,{i=i,value=tile_map[iindex(i, "water_sediment")]})
		end

		local beach_goal=seawater_terrain_goal*0.2+freshwater_terrain_goal*0.1 --set beach tile count goal
		beach_goal=math.floor(math.min(beach_goal, (flatland_terrain_goal+desert_terrain_goal)/2))
		remaining_count=beach_goal
		do --Add extra value if att sea level or if replacing wet tile at sea level
			local height=0
			local water_height=0
			for iter,tile in ipairs(candidate_list) do
				height=tile_map[iindex(tile.i, "height")]
				water_height=tile_map[iindex(tile.i, "water_height")]
				if tile_map[iindex(tile.i, "temperature")]>0 and tile_map[iindex(tile.i, "steepness")]<level_steepness_hills_min then
					if height<(level_sea_surface+swamp_sea_height_dif) and water_height>level_water_regular_dirt_min and water_height<level_water_reed_min then
						candidate_list[iter].value=999 --force sand on these tiles
					elseif water_height<level_water_mud_min then
						if height<level_sea_surface+100 then
							candidate_list[iter].value=candidate_list[iter].value*(1+(100+level_sea_surface-height)/2) --want more sand near ocean
						end
					else
						candidate_list[iter].value=0 --is swamp or water
					end
				else
					candidate_list[iter].value=0 --frozen or hill/mountain
				end
			end
		end
		table.sort(candidate_list, function(a, b) return a.value>b.value end) -- sort candidate_list
		desert_terrain_goal=math.max(0,desert_terrain_goal-beach_goal) --subtract count from desert_terrain_goal
		for iter,tile in ipairs(candidate_list) do --set beach_map
			if (tile.value==999 or remaining_count>0) and candidate_list[iter].value>0 then
				tile_map[iindex(tile.i, "is_beach")]=1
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
		if tile_map[iindex(i, "water_height")]<level_water_regular_dirt_min and tile_map[iindex(i, "steepness")]<level_steepness_hills_min then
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
	local step=1
	if desert_terrain_goal==0 then
		level_moisture_desert_max=-1
		step=2
	end
	dry_terrain_factor=math.max(0,0.4+(desert_terrain_factor*3)-(snow_terrain_factor*4))
	if is_autumn then
		dry_terrain_factor=math.min(dry_terrain_factor+0.6,0.9)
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
			level_moisture_desert_max=t[1]
			step=2
		end
		if step==2 and i>=(dry_dirt_goal+desert_terrain_goal) then
			level_moisture_dry_dirt_max=t[1]
			step=3
		end
		if step==3 and i>=(dry_grass_goal+dry_dirt_goal+desert_terrain_goal) then
			level_moisture_dry_grass_max=t[1]
			step=4
		end
		if step==4 and i>=(semi_dry_grass_goal+dry_grass_goal+dry_dirt_goal+desert_terrain_goal) then
			level_moisture_semi_dry_grass_max=t[1]
			break
		end
	end
end

local function create_forests()

	--Vars
	local sea_dist_max=forest_avoid_sea_factor*30
	local wanted_moisture=0
	local wanted_temp=0
	local placed_tree_sum=0 -- forest count on playable tiles
	local placed_tree_count=0
	local temp_dif=0
	local candidate_list={}
	local highest_moisture_found=0
	local candidate_count=0
	local water_free_count=0
	local moisture=0
	local temp=0
	local sea_height_dif=0
	local total_buffer_sum=0
	local buffer_count=0
	local water_adjacent=false

	--Fill candidate_list
	for i = 1, all_tiles_count do
		moisture=tile_map[iindex(i, "soil_moisture")]
		sea_height_dif=tile_map[iindex(i, "height")]-level_sea_surface
		temp=tile_map[iindex(i, "temperature")]
		water_adjacent=false
		for unused,i2 in ipairs(iget_ring(i,0,1)) do
			if tile_map[iindex(i2, "water_height")]>level_water_regular_dirt_min then
				water_adjacent=true
			end
		end
		if tile_map[iindex(i, "water_height")]<level_water_shallow_min and (tile_map[iindex(i, "water_height")]>level_water_ford_min or tile_map[iindex(i, "steepness")]<level_steepness_mountains_min) then
			candidate_count=candidate_count+1
			candidate_list[candidate_count]={m=moisture,t=temp,s=sea_height_dif,i=i,w=water_adjacent, beach=tile_map[iindex(i, "is_beach")]}
			if tile_map[iindex(i, "water_height")]<level_water_mud_min and tile_map[iindex(i, "is_beach")]==0 then
				water_free_count=water_free_count+1
			end
			if moisture>highest_moisture_found then
				highest_moisture_found=moisture
			end
		end
	end

	--Issue warning
	if candidate_count<forest_terrain_goal then
		wesnoth.interface.add_chat_message("Map generation issue: Could not find enough suitable tiles to put trees on.")
	end

	if is_hot_climate then --Hot climate (Savanna, Palm Forest, Tropical Forest, Rainforest..)

		--Vars
		total_buffer_sum=math.min((candidate_count-forest_terrain_goal)*0.3, water_free_count-forest_terrain_goal)
		if candidate_count<forest_terrain_goal then
			forest_terrain_goal=candidate_count
		end
		local desert_forest_goal=math.floor(forest_terrain_goal*(desert_terrain_factor/(desert_terrain_factor+dry_terrain_factor+freshwater_terrain_factor+swamp_terrain_factor))+0.5)
		local savanna_goal=math.floor(forest_terrain_goal*(dry_terrain_factor/(dry_terrain_factor+desert_terrain_factor+freshwater_terrain_factor+swamp_terrain_factor))+0.5)
		local jungle_goal=forest_terrain_goal-desert_forest_goal-savanna_goal

		do --Make desert forest (Bone Dry)
			buffer_count=math.floor(total_buffer_sum*(desert_forest_goal/(desert_forest_goal+savanna_goal+jungle_goal))+0.5)
			placed_tree_count=0
			wanted_moisture=level_moisture_dry_grass_max--Want dry area

			--Sort for desert forest, want 80% moisture, not too close to sea, should be desert area
			table.sort(candidate_list, function(a, b)
				local score_a=(wanted_moisture-math.abs(a.m-wanted_moisture))-(sea_dist_max-math.min(sea_dist_max,a.s))/sea_dist_max
				if a.w then
					score_a=score_a+1 --adjacant water tile
				end
				local score_b=(wanted_moisture-math.abs(b.m-wanted_moisture))-(sea_dist_max-math.min(sea_dist_max,b.s))/sea_dist_max
				if b.w then
					score_b=score_b+1 --adjacant water tile
				end
				return score_a<score_b
			end)

			--Plant trees
			for i = #candidate_list, 1, -1 do --Iterate backwards since we remove while iterating
				local t = candidate_list[i]
				table.remove(candidate_list, i) --Remove as a canidate so that the same tile cant be forested again
				if placed_tree_count<desert_forest_goal then
					if buffer_count>0 and math.random()<buffer_count/(buffer_count+desert_forest_goal-placed_tree_count) then
						buffer_count=buffer_count-1 --leave tile empty
					elseif math.random()<0.01 then --Great tree
						tile_map[iindex(t.i, "overlay")]="Fetd" --Dead Great Tree
						--removed on-map border check TODO, placed_tree_count should be increased accorfingly, maybe even other things, which I moved tresholds to borders count as a regular tiles
						placed_tree_count=placed_tree_count+1
					else --Normal forest
						if math.random()>(placed_tree_count/desert_forest_goal) then
							tile_map[iindex(t.i, "overlay")]="Ftp" --Dense Palm Forest
						else
							tile_map[iindex(t.i, "overlay")]="Ftd" --Palm Forest
						end
						--TODO why we don't update tile tags, like when placing other trees???
						--removed on-map border check
						placed_tree_count=placed_tree_count+1
					end
				else
					break
				end
			end
			placed_tree_sum=placed_tree_sum+placed_tree_count
		end

		do --Make savana (Dry)
			buffer_count=math.floor(total_buffer_sum*(savanna_goal/(desert_forest_goal+savanna_goal+jungle_goal))+0.5)
			placed_tree_count=0
			wanted_moisture=level_moisture_semi_dry_grass_max -- We want high moisture but we cap at dry grass min level

			--Sort for savana forest, want 80% moisture, not too close to sea, should be dryer than semi-dry grass
			table.sort(candidate_list, function(a, b)
				local score_a=(wanted_moisture-math.abs(a.m-wanted_moisture))-(sea_dist_max-math.min(sea_dist_max,a.s))/sea_dist_max-a.beach
				local score_b=(wanted_moisture-math.abs(b.m-wanted_moisture))-(sea_dist_max-math.min(sea_dist_max,b.s))/sea_dist_max-b.beach
				return score_a<score_b
			end)

			--Plant trees
			for i = #candidate_list, 1, -1 do --Iterate backwards since we remove while iterating
				local t = candidate_list[i]
				table.remove(candidate_list, i) --Remove as a canidate so that the same tile cant be forested again
				if placed_tree_count<savanna_goal then
					if buffer_count>0 and math.random()<buffer_count/(buffer_count+savanna_goal-placed_tree_count) then
						buffer_count=buffer_count-1 --leave tile empty
					elseif math.random()<0.05 then --Great tree
						if math.random()<0.3 then
							tile_map[iindex(t.i, "overlay")]="Fetd" --Dead Great Tree
						else
							tile_map[iindex(t.i, "overlay")]="Fet" --Great Tree
						end
						--removed on-map border check
						placed_tree_count=placed_tree_count+1
						iupdate_tile_tags(t.i)
					else --Normal forest
						tile_map[iindex(t.i, "overlay")]="Fts" --Savanna
						--removed on-map border check
						placed_tree_count=placed_tree_count+1
						iupdate_tile_tags(t.i)
					end
				else
					break
				end
			end
			placed_tree_sum=placed_tree_sum+placed_tree_count
		end

		do --Make jungle (Wet)
			buffer_count=math.floor(total_buffer_sum*(jungle_goal/(desert_forest_goal+savanna_goal+jungle_goal))+0.5)
			placed_tree_count=0
			wanted_moisture=1+(highest_moisture_found-1)/1.5 -- We want high moisture

			--Sort for jungle forest, want 110% moisture, not too close to sea
			table.sort(candidate_list, function(a, b)
				local score_a=(wanted_moisture-math.abs(a.m-wanted_moisture))-(sea_dist_max-math.min(sea_dist_max,a.s))/sea_dist_max-a.beach
				local score_b=(wanted_moisture-math.abs(b.m-wanted_moisture))-(sea_dist_max-math.min(sea_dist_max,b.s))/sea_dist_max-b.beach
				return score_a<score_b
			end)

			--Plant trees
			for i = #candidate_list, 1, -1 do --Iterate backwards since we remove while iterating
				local t = candidate_list[i]
				table.remove(candidate_list, i) --Remove as a canidate so that the same tile cant be forested again
				if placed_tree_count<jungle_goal then
					if buffer_count>0 and math.random()<buffer_count/(buffer_count+jungle_goal-placed_tree_count) then
						buffer_count=buffer_count-1 --leave tile empty
					elseif math.random()<0.01 and tile_map[iindex(t.i, "water_height")]<level_water_ford_min then --Great tree
						tile_map[iindex(t.i, "overlay")]="Fetd" --Dead Great Tree
						--removed on-map border check
						placed_tree_count=placed_tree_count+1
						iupdate_tile_tags(t.i)
					else --Normal forest
						if t.m>1.5 then
							tile_map[iindex(t.i, "overlay")]="Ftr" --Rainforest
						elseif math.random()>(placed_tree_count/jungle_goal) then
							tile_map[iindex(t.i, "overlay")]="Ft" --Tropical Forest
						else
							tile_map[iindex(t.i, "overlay")]="Ftp" --Dense Palm Forest
						end
						--removed on-map border check
						placed_tree_count=placed_tree_count+1
						iupdate_tile_tags(t.i)
					end
				else
					break
				end
			end
			placed_tree_sum=placed_tree_sum+placed_tree_count
		end

	end

	if not is_hot_climate then --Cold climate (Pine forests, Deciduous forests..)

		--Vars
		total_buffer_sum=math.min((candidate_count-forest_terrain_goal)*0.5, water_free_count-forest_terrain_goal)
		if candidate_count<forest_terrain_goal then
			forest_terrain_goal=candidate_count
		end
		local factor=math.max(snow_terrain_factor, math.min(1,(snow_terrain_factor*3-desert_terrain_factor*3)/flatland_terrain_factor)) --How much of map should be frozen?
		local pine_goal=math.floor(forest_terrain_goal*factor+0.5)
		local deciduous_goal=forest_terrain_goal-pine_goal

		do --Make Deciduous Forest (warmer)
			buffer_count=math.floor(total_buffer_sum*(deciduous_goal/(pine_goal+deciduous_goal))+0.5)
			placed_tree_count=0
			temp_dif=0
			wanted_moisture=1-(1-level_moisture_semi_dry_grass_max)/2
			wanted_temp=15

			--Sort for Deciduous Forest, want 80% moisture 15 degree Celsius, not too close to sea
			table.sort(candidate_list, function(a, b)
				local score_a=(wanted_moisture-math.abs(a.m-wanted_moisture))+(1/25)*(wanted_temp-math.abs(wanted_temp-a.t))-(sea_dist_max-math.min(sea_dist_max,a.s))/sea_dist_max-a.beach
				local score_b=(wanted_moisture-math.abs(b.m-wanted_moisture))+(1/25)*(wanted_temp-math.abs(wanted_temp-b.t))-(sea_dist_max-math.min(sea_dist_max,b.s))/sea_dist_max-b.beach
				return score_a<score_b
			end)

			--Plant trees
			for i = #candidate_list, 1, -1 do --Iterate backwards since we remove while iterating
				local t = candidate_list[i]
				table.remove(candidate_list, i) --Remove as a canidate so that the same tile cant be forested again
				if placed_tree_count<deciduous_goal then
					if buffer_count>0 and math.random()<buffer_count/(buffer_count+deciduous_goal-placed_tree_count) then
						buffer_count=buffer_count-1 --leave tile empty
					elseif math.random()<0.01 then --Great tree
						if t.t<-0.5 then
							tile_map[iindex(t.i, "overlay")]="Feta" --Snowy Great Tree
						elseif math.random()>0.3 and t.t>1 then
							tile_map[iindex(t.i, "overlay")]="Fet" --Great Tree
						else
							tile_map[iindex(t.i, "overlay")]="Feth" --Dead Great Oak Tree
						end
						--removed on-map border check
						placed_tree_count=placed_tree_count+1
						iupdate_tile_tags(t.i)
					else --Normal forest
						temp_dif=t.t-wanted_temp
						if math.random()<(0.05+math.max(0,-(temp_dif+10)/20)) then --small chance of Pine Forest for cold tiles
							if t.t<-0.5 then
								tile_map[iindex(t.i, "overlay")]="Fpa" --Snowy Pine Forest
							else
								if math.random()<0.05 then
									tile_map[iindex(t.i, "overlay")]="Fdw" --Winter Deciduous Forest (dead)
								else
									tile_map[iindex(t.i, "overlay")]="Fp" --Pine Forest
								end
							end
							--removed on-map border check
							placed_tree_count=placed_tree_count+1
						elseif math.random()<(0.05+math.max(0,-(temp_dif+5)/20)) then --small chance of Mixed Forest for chilly tiles
							if t.t<1 then
								if t.t<-0.5 then
									tile_map[iindex(t.i, "overlay")]="Fma" --Snowy Mixed Forest
								else
									tile_map[iindex(t.i, "overlay")]="Fmw" --Winter Mixed Forest
								end
							else
								if math.random()<0.05 then
									tile_map[iindex(t.i, "overlay")]="Fdw" --Winter Deciduous Forest (dead)
								else
									if is_autumn then
										tile_map[iindex(t.i, "overlay")]="Fmf" --Fall Mixed Forest
									else
										tile_map[iindex(t.i, "overlay")]="Fms" --Summer Mixed Forest
									end
								end
							end
							--removed on-map border check
							placed_tree_count=placed_tree_count+1
						else
							if t.t<1 then
								if t.t<-0.5 then
									tile_map[iindex(t.i, "overlay")]="Fda" --Snowy Deciduous Forest
								else
									tile_map[iindex(t.i, "overlay")]="Fdw" --Winter Deciduous Forest
								end
							else
								if math.random()<0.05 then
									tile_map[iindex(t.i, "overlay")]="Fdw" --Winter Deciduous Forest (dead)
								else
									if is_autumn then
										tile_map[iindex(t.i, "overlay")]="Fdf" --Fall Deciduous Forest
									else
										tile_map[iindex(t.i, "overlay")]="Fds" --Summer Deciduous Forest
									end
								end
							end
							--removed on-map border check
							placed_tree_count=placed_tree_count+1
						end
						iupdate_tile_tags(t.i)
					end
				else
					break
				end
			end
			placed_tree_sum=placed_tree_sum+placed_tree_count
		end

		do --Make Pine Forest (colder)
			buffer_count=math.floor(total_buffer_sum*(pine_goal/(pine_goal+deciduous_goal))+0.5)
			placed_tree_count=0
			temp_dif=0
			wanted_moisture=level_moisture_dry_grass_max+(level_moisture_semi_dry_grass_max-level_moisture_dry_grass_max)/2
			wanted_temp=0

			--Sort for Pine Forest, want 40% moisture 5 degree Celsius, not too close to sea
			table.sort(candidate_list, function(a, b)
				local score_a=(wanted_moisture-math.abs(a.m-wanted_moisture))+(1/25)*(wanted_temp-math.abs(wanted_temp-a.t))-(sea_dist_max-math.min(sea_dist_max,a.s))/sea_dist_max-a.beach
				local score_b=(wanted_moisture-math.abs(b.m-wanted_moisture))+(1/25)*(wanted_temp-math.abs(wanted_temp-b.t))-(sea_dist_max-math.min(sea_dist_max,b.s))/sea_dist_max-b.beach
				return score_a<score_b
			end)

			--Plant trees
			for i = #candidate_list, 1, -1 do --Iterate backwards since we remove while iterating
				local t = candidate_list[i]
				table.remove(candidate_list, i) --Remove as a canidate so that the same tile cant be forested again
				if placed_tree_count<pine_goal then
					if buffer_count>0 and math.random()<buffer_count/(buffer_count+pine_goal-placed_tree_count) then
						buffer_count=buffer_count-1 --leave tile empty
					elseif math.random()<0.01 then --Great tree
						if t.t<-0.5 then
							tile_map[iindex(t.i, "overlay")]="Feta" --Snowy Great Tree
						elseif math.random()>0.3 and t.t>1 then
							tile_map[iindex(t.i, "overlay")]="Fet" --Great Tree
						else
							tile_map[iindex(t.i, "overlay")]="Feth" --Dead Great Oak Tree
						end
						--removed on-map border check
						placed_tree_count=placed_tree_count+1
						iupdate_tile_tags(t.i)
					else --Normal forest
						temp_dif=t.t-wanted_temp
						if math.random()<(0.05+math.max(0,(temp_dif-10)/20)) then --small chance of Deciduous Forest for hot tiles
							if t.t<1 then
								if t.t<-0.5 then
									tile_map[iindex(t.i, "overlay")]="Fda" --Snowy Deciduous Forest
								else
									tile_map[iindex(t.i, "overlay")]="Fdw" --Winter Deciduous Forest
								end
							else
								if math.random()<0.05 then
									tile_map[iindex(t.i, "overlay")]="Fdw" --Winter Deciduous Forest (dead)
								else
									if is_autumn then
										tile_map[iindex(t.i, "overlay")]="Fdf" --Fall Deciduous Forest
									else
										tile_map[iindex(t.i, "overlay")]="Fds" --Summer Deciduous Forest
									end
								end
							end
							--removed on-map border check
							placed_tree_count=placed_tree_count+1
						elseif math.random()<(0.05+math.max(0,(temp_dif-5)/20)) then --small chance of Mixed Forest for warm tiles
							if t.t<1 then
								if t.t<-0.5 then
									tile_map[iindex(t.i, "overlay")]="Fma" --Snowy Mixed Forest
								else
									tile_map[iindex(t.i, "overlay")]="Fmw" --Winter Mixed Forest
								end
							else
								if math.random()<0.05 then
									tile_map[iindex(t.i, "overlay")]="Fdw" --Winter Deciduous Forest (dead)
								else
									if is_autumn then
										tile_map[iindex(t.i, "overlay")]="Fmf" --Fall Mixed Forest
									else
										tile_map[iindex(t.i, "overlay")]="Fms" --Summer Mixed Forest
									end
								end
							end
							--removed on-map border check
							placed_tree_count=placed_tree_count+1
						else
							if t.t<-0.5 then
								tile_map[iindex(t.i, "overlay")]="Fpa" --Snowy Pine Forest
							else
								if math.random()<0.05 then
									tile_map[iindex(t.i, "overlay")]="Fdw" --Winter Deciduous Forest (dead)
								else
									tile_map[iindex(t.i, "overlay")]="Fp" --Pine Forest
								end
							end
							--removed on-map border check
							placed_tree_count=placed_tree_count+1
						end
					end
					iupdate_tile_tags(t.i)
				else
					break
				end
			end
			placed_tree_sum=placed_tree_sum+placed_tree_count
		end
	end
end

local function assign_standard_terrain()
	local steepness=0
    local water_height=0

	local function get_bottom_adjacent_hexes(loc) --TODO how to convert this to indexes?
		-- Convert location to cubic coordinates
		local cubic_loc = to_cubic(loc)

		-- Table to store adjacent hex locations
		local adjacent_hexes = {}

		-- Calculate adjacent hexes by adding direction vectors
		for _, dir in ipairs({{q = 0, r = 1, s = -1},{q = -1, r = 1, s = 0},{q = 1, r = 0, s = -1}}) do
			local adjacent_cubic = {
				q = cubic_loc.q + dir.q,
				r = cubic_loc.r + dir.r,
				s = cubic_loc.s + dir.s
			}

			-- Convert back to map coordinates
			table.insert(adjacent_hexes, from_cubic(adjacent_cubic))
		end

		return adjacent_hexes
	end

	--Add beaches
	for i = 1, all_tiles_count do
		if tile_map[iindex(i, "is_beach")]==1 then
			tile_map[iindex(i, "terrain")]="Ds" --Beach Sands
			--MERGE seashells ?
		end
    end

	--High water tiles
	for i = 1, all_tiles_count do
		if tile_map[iindex(i, "terrain")]=="" then
			water_height=tile_map[iindex(i, "water_height")]
			if water_height>level_water_ford_min then
				if water_height>level_water_deep_min then
					if tile_map[iindex(i, "temperature")]>deep_water_freeze_point then
						if water_type=="grey" then
							tile_map[iindex(i, "terrain")] = "Wog" --Gray Deep Water
						elseif water_type=="blue" then
							tile_map[iindex(i, "terrain")] = "Wo" --Medium deep water
						elseif water_type=="turquoise" then
							tile_map[iindex(i, "terrain")] = "Wot" --Tropical deep water
						end
					else
						tile_map[iindex(i, "terrain")] = "Ai" --Ice
					end
				elseif water_height>level_water_shallow_min then
					if tile_map[iindex(i, "temperature")]>shallow_water_freeze_point then
						if tile_map[iindex(i, "steepness")]>level_steepness_reef_min and math.random()<reef_placement_chance and water_height<(level_water_deep_min-(level_water_deep_min-level_water_shallow_min)/2) then
							if water_type=="grey" then
								tile_map[iindex(i, "terrain")] = "Wwrg" --Gray Coastal Reef
							elseif water_type=="blue" then
								tile_map[iindex(i, "terrain")] = "Wwr" --Medium Coastal Reef
							elseif water_type=="turquoise" then
								tile_map[iindex(i, "terrain")] = "Wwrt" --Tropical Coastal Reef
							end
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
					if tile_map[iindex(i, "temperature")]>ford_freeze_point then
						tile_map[iindex(i, "terrain")] = "Wwf" --Ford
					else
						--MERGE seasheels
						tile_map[iindex(i, "terrain")] = "Ai" --Ice
					end
				end
			end
		end
    end

	--Mountain tiles
	for i = 1, all_tiles_count do
		if tile_map[iindex(i, "height")] and tile_map[iindex(i, "terrain")]=="" then
			steepness=tile_map[iindex(i, "steepness")]
			moisture=tile_map[iindex(i, "soil_moisture")]
			temp=tile_map[iindex(i, "temperature")]
			if steepness>level_steepness_hills_min then
				if steepness>level_steepness_impassable_mountains_min  then
					if math.random()>0.5 then
						tile_map[iindex(i, "overlay")] = "Xm" --Impassable mountains
					end
					if desert_mountains_chosen then
						tile_map[iindex(i, "terrain")] = "Mdd" --Desert mountain
					else
						if temp<0 then
							tile_map[iindex(i, "terrain")] = "Ms" --Snowy mountain
						elseif moisture<level_moisture_semi_dry_grass_max then
							tile_map[iindex(i, "terrain")] = "Md" --Dry mountain
						else
							tile_map[iindex(i, "terrain")] = "Mm" --Regular mountain
						end
					end
				elseif steepness>level_steepness_mountains_min then
					if desert_mountains_chosen then
						tile_map[iindex(i, "terrain")] = "Mdd" --Desert mountain
					else
						if temp<0 then
							tile_map[iindex(i, "terrain")] = "Ms" --Snowy mountain
						elseif moisture<level_moisture_semi_dry_grass_max then
							tile_map[iindex(i, "terrain")] = "Md" --Dry mountain
						else
							tile_map[iindex(i, "terrain")] = "Mm" --Regular mountain
						end
					end
				else
					if temp<0 then
						tile_map[iindex(i, "terrain")] = "Ha" --Snowy hills
					elseif moisture<level_moisture_semi_dry_grass_max then
						if moisture<level_moisture_desert_max then
							tile_map[iindex(i, "terrain")] = "Hd" --Dunes
						else
							tile_map[iindex(i, "terrain")] = "Hhd" --Dry hills
						end
					else
						tile_map[iindex(i, "terrain")] = "Hh" --Regular hills
					end
				end
			end
		end
    end

	local volcano_disabled_chance = 0.8
	local volcano_frequency = 2.5
	local volcano_amount_randomness = 1

	--Volcano
	if math.random() > volcano_disabled_chance then --TODO convert to indexes
		local candidates = {}
		local adjacent_locs = {}
		local volcanic_center = {x=math.random(0,map_width+1),y=math.random(0,map_height+1)}
		local volcano_goal = randomize_whole_number(volcano_frequency*map_area_scale,volcano_amount_randomness)
		if volcano_goal > 0 then
			for x = 0, map_width+1 do
				adjacent_locs[x] = {}
				for y = 0, map_height+1 do
					if tile_map[index(x, y, "steepness")]>level_steepness_mountains_min then
						for i,l in pairs(get_bottom_adjacent_hexes({x=x,y=y})) do
							if not(is_on_map(l) and tile_map[index(l.x, l.y, "steepness")]>level_steepness_mountains_min) then
								goto unvalid_hex
							end
						end
						table.insert(candidates,{hex_distance({x=x,y=y},volcanic_center) *math.random(),x=x,y=y})
						::unvalid_hex::
					end
				end
			end
			table.sort(candidates, function(a, b) return a[1] < b[1] end)
			local c = 0
			for i,l in pairs(candidates) do
				if adjacent_locs[l.x][l.y] == nil then
					x,y = l.x,l.y

					c = c + 1
					tile_map[index(x, y, "terrain")] = "Mv" --Volcano
					tile_map[index(x, y, "overlay")] = ""
					for i,l in pairs(get_bottom_adjacent_hexes({x=x,y=y})) do
						tile_map[index(l.x, l.y, "terrain")] = "Md" --Dry mountains (only with these it's Volcano working (also works with Regular, but not as good as with dry ones :/ )
						tile_map[index(x, y, "overlay")] = ""
					end

					local all_coords = get_ring({x=x, y=y},1,1)
					table.insert(all_coords, {x=x-2, y=y})
					table.insert(all_coords, {x=x+2, y=y})
					for i,l in pairs(all_coords) do
						if is_on_map(l) then
							adjacent_locs[l.x][l.y] = true
						end
					end
				end
				if c == volcano_goal then break end
			end
		end
	end

	--Swamps and other low water tiles
	for i = 1, all_tiles_count do
		if tile_map[iindex(i, "terrain")]=="" then
			water_height=tile_map[iindex(i, "water_height")]
			height=tile_map[iindex(i, "height")]
			if tile_map[iindex(i, "temperature")]>0 then
				if height>(level_sea_surface+swamp_sea_height_dif) then
					if water_height>level_water_mud_min then
						if water_height>level_water_reed_min then
							tile_map[iindex(i, "terrain")] = "Ss" --Reeds
						else
							tile_map[iindex(i, "terrain")] = "Sm" --Mud
						end
					elseif water_height>level_water_dark_dirt_min then
						tile_map[iindex(i, "terrain")] = "Rb" --Dark dirt
					elseif water_height>level_water_regular_dirt_min then
						tile_map[iindex(i, "terrain")] = "Re" --Regular dirt
					end
				elseif water_height>level_water_reed_min then
					tile_map[iindex(i, "terrain")] = "Wwf" --Ford close to sea
					--MERGE seashells
				end
			elseif water_height>level_water_reed_min then
				tile_map[iindex(i, "terrain")] = "Ai" --Ice if frozen
			end
		end
    end

	--Dry flat land
	for i = 1, all_tiles_count do
		if tile_map[iindex(i, "terrain")]=="" then
			local tags=itile_tags(i)
			moisture=tile_map[iindex(i, "soil_moisture")]
			if tile_map[iindex(i, "steepness")]<level_steepness_hills_min and tile_map[iindex(i, "temperature")]>0 then
				if moisture<level_moisture_desert_max then
					tile_map[iindex(i, "terrain")] = "Dd" --Desert
				elseif moisture<level_moisture_dry_dirt_max  then
					tile_map[iindex(i, "terrain")] = "Rd" --Dry dirt
				elseif moisture<level_moisture_dry_grass_max then
					tile_map[iindex(i, "terrain")] = "Gd" --Dry grass
				elseif moisture<level_moisture_semi_dry_grass_max then
					if tags.forest and tile_map[iindex(i, "overlay")]~="Fp" then
						tile_map[iindex(i, "terrain")] = "Gll" --Leaf Litter
					else
						tile_map[iindex(i, "terrain")] = "Gs" --Semi-dry grass
					end
				end
			end
		end
    end

	--Flattland tiles
	for i = 1, all_tiles_count do
		if tile_map[iindex(i, "terrain")]=="" then
			local tags=itile_tags(i)
			if tile_map[iindex(i, "temperature")]<0 then
				tile_map[iindex(i, "terrain")] = "Aa" --Snow
			else
				if tags.forest and tile_map[iindex(i, "overlay")]~="Fp" then
					tile_map[iindex(i, "terrain")] = "Gll" --Leaf Litter
				else
					tile_map[iindex(i, "terrain")] = "Gg" --Grass
				end
			end
		end
    end

	--Update tags
	for i = 1, all_tiles_count do
		iupdate_tile_tags(i)--MERGE maybe should be done BEFORE doing vulcano? Vulcano still has the imapssable overlay-problem
	end

end

local function populate_overlay_map()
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
		local water_lilies_blooming_percentage=0.5
		if is_autumn then
			water_lilies_blooming_percentage=water_lilies_blooming_percentage/5
		end
		local lilies_goal=0
		for i = 1, all_tiles_count do
			water_height=tile_map[iindex(i, "water_height")]
			if water_height>deepest_water_found then
				deepest_water_found=water_height
			end
			if tile_map[iindex(i, "overlay")]=="" and water_height>level_water_ford_min and water_height<(level_water_shallow_min+((level_water_deep_min-level_water_shallow_min)*0.5)) and (tile_map[iindex(i, "height")]+water_height)>(level_sea_surface+30) and tile_map[iindex(i, "temperature")]>0 then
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
				if math.random()<water_lilies_blooming_percentage and tile_map[iindex(c.i, "temperature")]>3 then
					tile_map[iindex(c.i, "overlay")]="Ewf" --blooming(flowering) water lilies
					tile_map[iindex(c.i, "item")] = "minor"
				else
					tile_map[iindex(c.i, "overlay")]="Ewl" --water lilies
					tile_map[iindex(c.i, "item")] = "minor"
				end
				iupdate_tile_tags(c.i)
			else
				break
			end
		end
	end

	do--Kelp forest
		candidate_list = {}
		local kelp_goal=0
		local kelp_max_depth=(level_water_deep_min+((deepest_water_found-level_water_deep_min)*0.3))
		local kelp_wanted_depth=(level_water_ford_min+kelp_max_depth)/2
		for x = 0, map_width+1 do
			for y = 0, map_height+1 do
				water_height=tile_map[index(x, y, "water_height")]
				if tile_map[index(x, y, "overlay")]=="" and water_height>level_water_ford_min and water_height<kelp_max_depth and tile_map[index(x, y, "temperature")]>1 then
					table.insert(candidate_list, {x = x, y = y, value=water_height})
				end
			end
		end
		kelp_goal=math.floor(swamp_terrain_factor*#candidate_list*(0.5+seawater_terrain_factor*2))
		unplaced_count=kelp_goal
		buffer_count=math.floor((#candidate_list-kelp_goal)*0.5) --cuts away the 50% of worst canidates

		--Sort by kelp_wanted_depth
		table.sort(candidate_list, function(a, b) return (kelp_wanted_depth-math.abs(a.value-kelp_wanted_depth)) > (kelp_wanted_depth-math.abs(b.value-kelp_wanted_depth)) end)

		for i,candidate in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				unplaced_count=unplaced_count-1
				tile_map[index(candidate.x, candidate.y, "overlay")]="Wkf" --Kelp Forest
				tile_map[index(candidate.x, candidate.y, "item")] = "minor"
				update_tile_tags(candidate.x,candidate.y)
			else
				break
			end
		end
	end

	do--"Stones with Sand Drifts" and Stones
		local sanddrift_desert_percentage = 0.2
		local sanddrift_dry_dirt_percentage = 0.2 --only dry dirt next to desert can get sanddrifts
		for x = 0, map_width+1 do
			for y = 0, map_height+1 do
				if tile_map[index(x, y, "overlay")]=="" and tile_map[index(x, y, "soil_moisture")]<level_moisture_dry_dirt_max and tile_map[index(x, y, "temperature")]>0 and tile_map[index(x, y, "steepness")]<level_steepness_mountains_min then
					if tile_map[index(x, y, "soil_moisture")] < level_moisture_desert_max and tile_map[index(x, y, "temperature")] > 0 then
						if math.random() < sanddrift_desert_percentage then
							if math.random()>0.95 then
								tile_map[index(x, y, "overlay")] = "Es" --Stones
							else
								tile_map[index(x, y, "overlay")] = "Esd" --Stones with Sand Drifts
							end
							tile_map[index(x, y, "item")] = "minor"
							update_tile_tags(x,y)
						end
					elseif tile_map[index(x, y, "soil_moisture")] < level_moisture_dry_dirt_max and tile_map[index(x, y, "temperature")] > 0 then
						if math.random() < sanddrift_dry_dirt_percentage then
							--Add sanddrifts to adjacent desert tiles, for better transition
							local c = 0
							for i,l in ipairs(get_ring({x=x,y=y},1,1)) do
								local x,y = l.x,l.y
								if tile_map[index(x, y, "overlay")] == "" and tile_map[index(x, y, "steepness")] < level_steepness_mountains_min and tile_map[index(x, y, "soil_moisture")] < level_moisture_desert_max and tile_map[index(x, y, "temperature")] > 0 then
									tile_map[index(x, y, "overlay")] = "Esd" --Stones with Sand Drifts
									tile_map[index(x, y, "item")] = "minor"
									c = c + 1
									update_tile_tags(x,y)
								end
							end
							if c > 0 then
								tile_map[index(x, y, "overlay")] = "Esd" --Stones with Sand Drifts
								tile_map[index(x, y, "item")] = "minor"
								update_tile_tags(x,y)
							end
						end
					end
				end
			end
		end
	end

	do--Stones for none-desert
		candidate_list={}
		local stone_goal=0
		for x = 0, map_width+1 do
			for y = 0, map_height+1 do
				steepness=tile_map[index(x, y, "steepness")]
				water_height=tile_map[index(x, y, "water_height")]
				if tile_map[index(x, y, "overlay")]=="" and water_height<level_water_shallow_min and tile_map[index(x, y, "temperature")]>0 and steepness<level_steepness_mountains_min and tile_map[index(x, y, "soil_moisture")]>level_moisture_desert_max then
					if water_height>level_water_ford_min or water_height<level_water_reed_min then -- avoid reed tiles
						table.insert(candidate_list, {x = x, y = y, value=steepness})
					end
				end
			end
		end
		stone_goal=math.floor(mountain_terrain_factor*#candidate_list*0.4)
		unplaced_count=stone_goal
		buffer_count=math.floor((#candidate_list-stone_goal)*0.5) --cuts away the 50% of worst canidates
		table.sort(candidate_list, function(a, b) return a.value > b.value end)
		for i,candidate in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				unplaced_count=unplaced_count-1
				tile_map[index(candidate.x, candidate.y, "overlay")]="Es" --Stones
				tile_map[index(candidate.x, candidate.y, "item")] = "minor"--MERGE overwork minor system
				update_tile_tags(candidate.x,candidate.y)
			else
				break
			end
		end
	end

	do--Desert Plants
		candidate_list={}
		local desert_plant_goal=0
		for x = 0, map_width+1 do
			for y = 0, map_height+1 do
				moisture=tile_map[index(x, y, "soil_moisture")]
				if tile_map[index(x, y, "overlay")]=="" and tile_map[index(x, y, "is_beach")]==0 and moisture<level_moisture_dry_grass_max and tile_map[index(x, y, "temperature")]>0 and tile_map[index(x, y, "steepness")]<level_steepness_hills_min and water_height<level_water_mud_min then
					table.insert(candidate_list, {x = x, y = y, value=moisture})
				end
			end
		end
		desert_plant_goal=math.floor(desert_terrain_goal*0.2)
		unplaced_count=desert_plant_goal
		buffer_count=math.floor((#candidate_list-desert_plant_goal)*0.5) --cuts away the 50% of worst canidates
		table.sort(candidate_list, function(a, b) return a.value > b.value end)
		for i,candidate in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				unplaced_count=unplaced_count-1
				if math.random()>0.7 then
					tile_map[index(candidate.x, candidate.y, "overlay")]="Edp" --Desert Plants
				else
					tile_map[index(candidate.x, candidate.y, "overlay")]="Edpp" --Desert Plants without Bones
				end
				tile_map[index(candidate.x, candidate.y, "item")] = "minor"
				update_tile_tags(candidate.x,candidate.y)
			else
				break
			end
		end
	end

	do--Oasis
	--TODO, noticed only now, this system isn't optimal, I don't have time to review it now (time pressure) but should be rewised in future
		local oasis_map = {}
		candidate_list={}
		local oasis_goal=0
		moisture=0

		--fill oasis_map with good desert tiles
		for x = 0, map_width+1 do
			oasis_map[x]={}
			for y = 0, map_height+1 do
				moisture=tile_map[index(x, y, "soil_moisture")]
				if tile_map[index(x, y, "temperature")]>0 and moisture<level_moisture_dry_dirt_max then
					oasis_map[x][y]=moisture
				else
					oasis_map[x][y]=-100 -- stay away!
				end
			end
		end
		smooth_map(oasis_map,3,1) --Will stay 3 tiles inside a desert with this

		--do the rest as before
		for x = 0, map_width+1 do
			for y = 0, map_height+1 do
				moisture=oasis_map[x][y]
				if tile_map[index(x, y, "overlay")]=="" and moisture>0 and tile_map[index(x, y, "steepness")]<level_steepness_hills_min and tile_map[index(x, y, "temperature")]>15 then
					table.insert(candidate_list, {x = x, y = y, value=moisture})
				end
			end
		end
		oasis_goal=math.floor(desert_terrain_factor*(desert_terrain_goal+100)*0.01) --desert_terrain_goal+100 is to compensate for smaller deserts getting too few oasises
		oasis_goal=math.min(oasis_goal, #candidate_list)
		unplaced_count=oasis_goal
		buffer_count=math.floor((#candidate_list-oasis_goal)*0.5) --cuts away the 50% of worst canidates
		table.sort(candidate_list, function(a, b) return a.value > b.value end)
		for i,candidate in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				--check if adjacant Oasis
				local nearby_oasis_found=false
				for j,tile in ipairs(get_ring({x=candidate.x,y=candidate.y},1,5)) do
					if tile_map[index(tile.x, tile.y, "overlay")]=="Do" then
						nearby_oasis_found=true
						break
					end
				end
				if not nearby_oasis_found then
					unplaced_count=unplaced_count-1
					tile_map[index(candidate.x, candidate.y, "overlay")]="Do" --Oasis
					update_tile_tags(candidate.x,candidate.y)
				else
					buffer_count=buffer_count-1 --leave tile empty
				end
			else
				break
			end
		end
	end

	do--Mixed Flowers
		candidate_list = {}
		local flowers_goal=0
		local flowers_wanted_moisture=1-(1-level_moisture_semi_dry_grass_max)/2
		for x = 0, map_width+1 do
			for y = 0, map_height+1 do
				moisture=tile_map[index(x, y, "soil_moisture")]
				water_height=tile_map[index(x, y, "water_height")]
				if tile_map[index(x, y, "overlay")]=="" and tile_map[index(x, y, "is_beach")]==0 and moisture>level_moisture_dry_grass_max and tile_map[index(x, y, "steepness")]<level_steepness_mountains_min and tile_map[index(x, y, "temperature")]>1 then
					if (water_height<level_water_regular_dirt_min) or (water_height<level_water_ford_min and water_height>level_water_reed_min and tile_map[index(x, y, "height")]>(level_sea_surface+swamp_sea_height_dif)) then --Skip most water with exception for reed
						table.insert(candidate_list, { x = x, y = y, value=moisture})
					end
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

		for i,candidate in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				unplaced_count=unplaced_count-1
				tile_map[index(candidate.x, candidate.y, "overlay")]="Efm" --Mixed Flowers
				tile_map[index(candidate.x, candidate.y, "item")] = "minor"
				update_tile_tags(candidate.x,candidate.y)
			else
				break
			end
		end
	end

	do--Snowbits at the edge of snow biome
		candidate_list = {}
		local snowbits_goal=0
		for x = 0, map_width+1 do
			for y = 0, map_height+1 do
				temp=tile_map[index(x, y, "temperature")]
				water_height=tile_map[index(x, y, "water_height")]
				if water_height>level_water_ford_min then
					if water_height>level_water_deep_min then
						temp=temp-deep_water_freeze_point
					elseif water_height>level_water_shallow_min then
						temp=temp-shallow_water_freeze_point
					else
						temp=temp-ford_freeze_point
					end
				end
				if tile_map[index(x, y, "overlay")]=="" and tile_map[index(x, y, "steepness")]<level_steepness_mountains_min and temp>0 and temp<0.5 then
					table.insert(candidate_list, { x = x, y = y, value=temp})
				end
			end
		end
		snowbits_goal=math.floor(math.min(0.5,snow_terrain_factor*2)*#candidate_list)
		unplaced_count=snowbits_goal
		buffer_count=math.floor((#candidate_list-snowbits_goal)*0.6) --cuts away the 40% of worst canidates
		table.sort(candidate_list, function(a, b) return a.value < b.value end)
		for i,candidate in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				unplaced_count=unplaced_count-1
				tile_map[index(candidate.x, candidate.y, "overlay")]="Esa" --Snowbits
				tile_map[index(candidate.x, candidate.y, "item")] = "minor"
				update_tile_tags(candidate.x,candidate.y)
			else
				break
			end
		end
	end

	do--Snowbits inside of snow biome
		candidate_list = {}
		local snowbits_goal=0
		for x = 0, map_width+1 do
			for y = 0, map_height+1 do
				local tags=tile_tags(x,y)
				temp=tile_map[index(x, y, "temperature")]
				steepness=tile_map[index(x, y, "steepness")]
				if tile_map[index(x, y, "overlay")]=="" and tile_map[index(x, y, "water_height")]<level_water_reed_min and steepness<level_steepness_mountains_min and temp<0 then
					table.insert(candidate_list, { x = x, y = y, value=steepness})
				end
			end
		end
		snowbits_goal=math.floor(#candidate_list*0.1)
		unplaced_count=snowbits_goal
		buffer_count=math.floor((#candidate_list-snowbits_goal)*0.6) --cuts away the 40% of worst canidates
		table.sort(candidate_list, function(a, b) return a.value > b.value end)
		for i,candidate in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				--wesnoth.map.add_label({x=candidate.x,y=candidate.y,text="h"})
				unplaced_count=unplaced_count-1
				tile_map[index(candidate.x, candidate.y, "overlay")]="Esa" --Snowbits
				tile_map[index(candidate.x, candidate.y, "item")] = "minor"
				update_tile_tags(candidate.x,candidate.y)
			else
				break
			end
		end
	end

	do--Small Mushrooms, Mushroom Farm and Mushroom Grove
		candidate_list = {}
		local mushroom_goal=0
		local mushroom_wanted_moisture=1-(1-level_moisture_semi_dry_grass_max)/2
		for x = 0, map_width+1 do
			for y = 0, map_height+1 do
				local tags=tile_tags(x,y)
				moisture=tile_map[index(x, y, "soil_moisture")]
				water_height=tile_map[index(x, y, "water_height")]
				if tile_map[index(x, y, "overlay")]=="" and tile_map[index(x, y, "is_beach")]==0 and moisture>level_moisture_dry_dirt_max and tile_map[index(x, y, "steepness")]<level_steepness_mountains_min and tile_map[index(x, y, "temperature")]>0 then
					if water_height<level_water_regular_dirt_min or (water_height<level_water_reed_min and tile_map[index(x, y, "height")]>(level_sea_surface+swamp_sea_height_dif)) then
						table.insert(candidate_list, { x = x, y = y, value=moisture})
					end
				end
			end
		end
		mushroom_goal=math.floor((mushroom_factor+forest_terrain_factor*mushroom_factor)*#candidate_list*0.01)
		if is_autumn then
			mushroom_goal=mushroom_goal*8
		end
		unplaced_count=mushroom_goal
		buffer_count=math.floor((#candidate_list-mushroom_goal)*0.6) --cuts away the 40% of worst canidates

		--sort by mushroom_wanted_moisture
		table.sort(candidate_list, function(a, b) return (mushroom_wanted_moisture-math.abs(a.value-mushroom_wanted_moisture)) > (mushroom_wanted_moisture-math.abs(b.value-mushroom_wanted_moisture)) end)

		for i,candidate in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				unplaced_count=unplaced_count-1
				if math.random() < 0.07 then
					if math.random()<0.9 then
						tile_map[index(candidate.x, candidate.y, "overlay")]="Tf" --Mushroom Grove
					else
						tile_map[index(candidate.x, candidate.y, "overlay")]="Emf" --Mushroom Farm
					end
					update_tile_tags(candidate.x,candidate.y)
				else
					tile_map[index(candidate.x, candidate.y, "overlay")]="Em" --Small Mushrooms
					tile_map[index(candidate.x, candidate.y, "item")] = "minor"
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
		for x = 0, map_width+1 do
			for y = 0, map_height+1 do
				if not tile_tag_has_any(x, y, "overlay","block_change") then
					local value=0
					water_height=tile_map[index(x, y, "water_height")]
					if tile_tag_has_any(x, y, "water") then
						if water_height>level_water_deep_min then
						elseif water_height>level_water_shallow_min then
							value=1
						elseif water_height>level_water_ford_min then
							value=2
						end
					elseif tile_tag_has_any(x, y, "beach") then
						value=2.5
					end
					if value~=0 then
						if (tile_map[index(x, y, "height")]+water_height)<(level_sea_surface+50) then
							value=value+2
						end
						table.insert(candidate_list, { x = x, y = y, value=value})
					end
				end
			end
		end
		seashells_goal=math.floor(#candidate_list*0.2)
		unplaced_count=seashells_goal
		buffer_count=math.floor((#candidate_list-seashells_goal)*0.3) --cuts away the 70% of worst canidates

		--sort by value
		table.sort(candidate_list, function(a, b) return a.value > b.value end)

		for i,candidate in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				unplaced_count=unplaced_count-1
				if tile_tag_has_any(candidate.x, candidate.y, "beach") then
					tile_map[index(candidate.x, candidate.y, "overlay")]="Ewsh" --Seashells
					tile_map[index(candidate.x, candidate.y, "item")] = "minor"
				else --underwater, we now place seashell images and "submerge" them
					local nr_string=math.random(1,5)
					if nr_string==1 then
						nr_string=""
					else
						nr_string=tostring(nr_string)
					end
					local image_string=image_string_base..nr_string..".png"
					image_string=image_string..submerge_tile_string(candidate.x,candidate.y)
					if math.random()>0.5 then
						image_string=image_string.."~FL(vert)"
					end
					tile_map[index(candidate.x, candidate.y, "item")]=image_string
					update_tile_tags(candidate.x,candidate.y)
				end
				update_tile_tags(candidate.x,candidate.y)
			else
				break
			end
		end
	end
end

local function assign_detailed_terrain()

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
			for x = 0, map_width+1 do
				distance_map[x],nearby_map[x] = {},{}
				for y = 0, map_height+1 do
					if tile_map[index(x, y, "overlay")] == "" and tile_map[index(x, y, "is_beach")]==0 and tile_map[index(x, y, "water_height")]<level_water_mud_min and tile_map[index(x, y, "steepness")]<level_steepness_hills_min then
						table.insert(crater_candidates, {
							x = x,
							y = y,
						})
						if tile_map[index(x, y, "soil_moisture")] < level_moisture_desert_max then --Double the chance for desert tiles
							table.insert(crater_candidates, {
								x = x,
								y = y,
							})
						end
					end
				end
			end
			crater_candidates = shuffle_array(crater_candidates)


			local function place_crater(loc)
				local x,y = loc.x,loc.y
				set_tile_tag(x,y,"overlay",true)
				tile_map[index(x, y, "overlay")] = "Dc" --Crater
				for i,l in ipairs(get_ring({x=x,y=y}, 0, crater_min_distance - 1)) do
					distance_map[l.x][l.y] = true
				end
				for i,l in ipairs(get_ring({x=x,y=y}, crater_min_distance, crater_cluster_max_distance)) do
					nearby_map[l.x][l.y] = true
				end
			end

			local i = 1
			local place_crater_at_random = true
			for c = 1, crater_goal do
				if place_crater_at_random or math.random() > crater_cluster_chance then
					while crater_candidates[i] and distance_map[crater_candidates[i].x][crater_candidates[i].y] do
						i = i + 1
					end
					if not crater_candidates[i] then break end
					place_crater(crater_candidates[i])
					i = i + 1
					place_crater_at_random = false
				else
					local i = #crater_candidates
					while crater_candidates[i] and (distance_map[crater_candidates[i].x][crater_candidates[i].y] or not nearby_map[crater_candidates[i].x][crater_candidates[i].y]) do
						i = i - 1
					end
					if not crater_candidates[i] then
						c = c - 1
						place_crater_at_random = true
					else
						place_crater(crater_candidates[i])
						i = i + 1
						place_crater_at_random = false
					end
				end
				if not crater_candidates[i] then break end
			end
		end
	end
end

local function generate_manmade_scenery()--fully converted to i

	--TODO highest category: vulcano/impassable_mountain/oasis -> no items on top of them

	--Lighthouse
	local max_c = randomize_whole_number(seawater_terrain_goal/300,1)	--TODO change the factor
	if max_c > 0 then
		local c = 0
		local score_map,dst_map = {},{}
		for i = 1, all_tiles_count do
			score_map[i] = tile_map[iindex(i, "height")] < level_sea_surface and tile_map[iindex(i, "water_height")] or -10
		end
		ismooth_map(score_map,3)--NOW
		local candidate_list = {}
		for i = 1, all_tiles_count do
			--TODO if not oasis/vulcano
			if not itile_tag_has_any(i, "water","swamp","manmade") then
				table.insert(candidate_list, {i=i, value=score_map[i]})
			end
		end
		table.sort(candidate_list, function(a, b) return a.value > b.value end)
		for unused,candidate in pairs(candidate_list) do
			local i = candidate.i
			if c >= max_c then break end
			if not dst_map[i] then
				for unused2,i2 in pairs(iget_ring(i,0,4)) do
					if iis_on_map(i2) then
						dst_map[i2] = true
					end
				end
				local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
				tile_map[iindex(i, "item")] = "scenery/lighthouse.png"..flip
				free_decoration_tiles:remove(i)
				iupdate_tile_tags(i)
				c = c + 1
			end
		end
	end

	--Monolith circles --TODO remove the amount of monoliths that's off map!!!
	local max_c = randomize_whole_number(map_area_scale*10,1)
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
			if itile_tag_has_any(i, "mountain","manmade","overlay","item") or tile_map[iindex(i, "water_height")] > level_water_deep_min then--TODO ONLY non-minor items/overlays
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
						iplace_monolith(i2,stone_type)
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
	local max_c = randomize_whole_number(map_area_scale*0.05*(swamp_terrain_portion + 4 * flatland_terrain_portion + 5 * mountain_terrain_portion),1)--todo * flatland portion + desert + mountain_terrain_portion
	if max_c > 0 then
		local condition--TODO should depend on the terrain portions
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
					return itile_tag_has_any(i, "water")--TODO and a pond water
				end
			end
		end

		local c = 0
		randomize_condition()
		free_decoration_tiles:shuffle()
		local tiles, count = free_decoration_tiles:iterate() for iter = count, 1, -1 do local i = tiles[iter]
			if condition(i) and not itile_tag_has_any(i, "item","overlay","manmade") then
				--TODO not on vulcano
				for unused,i2 in ipairs(adjacent_locations[i]) do
					if itile_tag_has_any(i2, "manmade") then
						goto next
					end
				end
				iplace_rock(i)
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
		if not itile_tag_has_any(i, "overlay","item","manmade","water","swamp","hill","mountain") then
			local f = false
			for unused,i2 in pairs(shuffle_array(adjacent_locations[i])) do
				if not itile_tag_has_any(i2, "overlay","item","manmade","water","swamp","hill","mountain") then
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
		local max_c = randomize_whole_number(seawater_terrain_goal/300+freshwater_terrain_goal/200,1) -- adjust
		local c = 0
		local function ocean(i)
			return tile_map[iindex(i, "height")] + level_water_deep_min < level_sea_surface
		end
		local function sea_shore(i)
			if not itile_tag_has_any(i, "water","swamp") then
				for unused,i2 in pairs(adjacent_locations[i]) do
					if tile_map[iindex(i2, "height")] < level_sea_surface and itile_tag_has_any(i2, "water") then
						return true
					end
				end
			end
			return false
		end
		local function water(i)
			if itile_tag_has_any(i, "water","swamp") then
				for unused,i2 in pairs(adjacent_locations[i]) do
					if not itile_tag_has_any(i2, "water","swamp") then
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
				if not itile_tag_has_any(i, "overlay") and math.random() < 0.3 and tile_map[iindex(i, "water_height")] < level_water_shallow_min then
					tile_map[iindex(i, "overlay")] = "Edt" --Trash
				end
				local image = ""
				local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
				if math.random() < 0.9 and tile_map[iindex(i, "water_height")] > level_water_deep_min then
					image = "scenery/shipwreck-1.png"	--best looking in deep water
				elseif math.random() < 0.4 and tile_map[iindex(i, "water_height")] < level_water_deep_min and tile_map[iindex(i, "water_height")] > level_water_mud_min then
					image = "scenery/wreck-2.png"	--this looks good, but not on land and not in deep water
				elseif math.random() < 0.5 then
					image = "scenery/wreck.png"
				else
					image = "scenery/wreck-3.png"
				end
				--TODO submerge
				tile_map[iindex(i, "item")] = image .. flip
				free_decoration_tiles:remove(i)
				iupdate_tile_tags(i)

				local skeleton = false
				if math.random()<0.1 then
					skeleton=true
				end
				local chest = false
				if math.random()<0.1 then
					chest=true
				end
				for unused,i2 in pairs(shuffle_array(adjacent_locations[i])) do
					if not itile_tag_has_any(i2, "item","overlay","manmade","mountain") and tile_map[iindex(i2, "water_height")] < level_water_shallow_min then
						--TODO or just stones/kelp/lilies... on the tile
						local flip = math.random() > 0.5 and "~FL(horizontal)" or ""
						if skeleton then
							tile_map[iindex(i2, "item")] = "items/bones.png"..flip
							free_decoration_tiles:remove(i2)
							iupdate_tile_tags(i2)
							--TODO submerge
							skeleton = false
						elseif chest and tile_map[iindex(i2, "water_height")] < level_water_mud_min then
							tile_map[iindex(i2, "item")] = "items/chest-plain-open.png"..flip
							free_decoration_tiles:remove(i2)
							iupdate_tile_tags(i2)
							chest = false
						elseif not itile_tag_has_any(i2, "overlay") and math.random() < 0.15 then
							tile_map[iindex(i2, "overlay")] = "Edt" --Trash
							iupdate_tile_tags(i2)
						end
					end
				end
				c = c + 1
				randomize_condition()
			end
		end
	end

	--TODO remove this
	local i = 1
	iall_tiles = {}
	for x = 0, map_width+1 do
		for y = 0, map_height+1 do
			all_tiles[i]={x=x,y=y}
			iall_tiles[i]=i
			i=i+1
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
		local max_c = randomize_whole_number(mountain_terrain_goal/500,1) --adjust
		local c = 0
		if c == max_c then
			goto finished
		end
		randomize_condition()
		free_decoration_tiles:shuffle()
		local tiles, count = free_decoration_tiles:iterate() for iter = count, 1, -1 do local i = tiles[iter]

			--NOW TODO MERGE "water" missing aditional "swamp" tags
			if condition(i) and not itile_tag_has_any(i, "item","overlay","manmade","water") and tile_map[iindex(i, "water_height")] < level_water_regular_dirt_min then
				--TODO not on vulcano
				if math.random() < 0.9 then
					iplace_dwarven_buildng(i,"mine",1)
				else
					iplace_dwarven_buildng(i,"door",1)
				end
				free_decoration_tiles:remove(i)
				iupdate_tile_tags(i)
				c = c + 1
				if c == max_c then
					goto finished
				end
				randomize_condition()
			end
		end
		::finished::
	end

	--nests
	local max_c = randomize_whole_number(mountain_terrain_goal/300,1)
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
			if condition(i) and not itile_tag_has_any(i, "item","overlay","manmade","water") then
				--TODO not on vulcano
				for unused,i2 in ipairs(adjacent_locations[i]) do
					if itile_tag_has_any(i2, "manmade") then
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

local function assign_manmade_terrain()

	--debug
	-- for x = 0, map_width+1 do
        -- for y = 0, map_height+1 do
			-- --if x==35 and y==19 then
				-- local tile_tags=tile_tags(x,y)
				-- local str=""
				-- for key,nr in pairs(tile_terrain_tag_bits) do
					-- if key=="road" or key=="bridge"then
						-- if tile_tags[key] then
							-- str=str..key.."\n"
						-- end
					-- end
				-- end
				-- wesnoth.map.add_label({x=x,y=y,text=str})
			-- --end
		-- end
	-- end

	for x = 0, map_width+1 do
        for y = 0, map_height+1 do
			--if tile_map[index(x, y, "water_height")]~=0 then
				--wesnoth.map.add_label({x=x,y=y,text=(string.format("%.3f", tile_map[index(x, y, "soil_moisture")]).."\n"..string.format("%.0f", tile_map[index(x, y, "height")]))})
			--end
		end
	end


	-- local path=hex_curved_line({x=10,y=10}, {x=50,y=30}, math.random(1, 3), map_side_scale*12+8)
	-- for i,tile in pairs(path) do
		-- wesnoth.map.add_label({x=tile.x,y=tile.y,text="h"})
	-- end

end

local function redraw_map()
	wesnoth.wml_actions.remove_item({})
	local new_map=""
	local row = ""
	local overlay
	local i = 1
	for y = 0, map_height+1 do
		row = ""
		for x = 0, map_width+1 do
			overlay = (tile_map[iindex(i, "overlay")] ~= "") and "^"..tile_map[iindex(i, "overlay")] or ""
			row = row .. tile_map[iindex(i, "terrain")]..overlay
			if x ~= map_width+1 then
				row = row .. ", "
			end
			if tile_map[iindex(i, "item")]~="" and tile_map[iindex(i, "item")] ~= "minor" then --TODO the minor stuff has to be reviewed, it isn't a great approach probably, and code is very inconsistent about it
				wesnoth.wml_actions.item({x=x,y=y,image=tile_map[iindex(i, "item")]})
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

	function submerge_tile_string(x,y,do_partial_submerge, x_offset, y_offset) --TODO remove
		local x_offset=x_offset or 0
		local y_offset=y_offset or 0
		local terrain = wesnoth.current.map[{x,y}]
		local red,green,blue,fade_speed,fade_offset,total_submerge_opacity = 0,0,0,0,0,0
		local water_height

		local function shallow_water()
			water_height="0.2"
			red,green,blue = -60,-60,-50
			fade_speed = 2.0
			fade_offset = 0.3
			total_submerge_opacity = 50
		end
		local function reed()
			water_height="0.3"
			red,green,blue = -60,0,-20
			fade_speed = 5.0
			fade_offset = 0.2
			total_submerge_opacity = 25
		end
		if terrain == "Chw" or terrain == "Cm" or terrain == "Km" or terrain == "Cme" or terrain == "Kme" then
			shallow_water()
		elseif terrain == "Chs" then
			reed()
		elseif terrain == "Wo" then
			water_height="0.8"
			red,green,blue = -60,-60,-50
			fade_speed = 2.0
			fade_offset = 0.3
			total_submerge_opacity = 50
		elseif terrain == "Ww" then
			water_height="0.4"
			red,green,blue = -60,-60,-50
			fade_speed = 2.0
			fade_offset = 0.3
			total_submerge_opacity = 50
		elseif terrain == "Wwf" then
			shallow_water()
		elseif terrain == "Ss" then
			reed()
		elseif terrain == "Sm" then
			water_height="0.2"
			red,green,blue = 20,-5,-30
			fade_speed = 4.0
			fade_offset = 0.6
			total_submerge_opacity = 25
		elseif terrain == "Ai" then
			water_height="0.3"
			red,green,blue = 40,40, 60
			fade_speed = 4.0
			fade_offset = 0.6
			total_submerge_opacity = 25
		else
			return ""
		end

		red,green,blue = red/255.0,green/255.0,blue/255.0

		-- wesnoth.wml_actions.inspect({})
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

local function main()
	fulltime=os.clock()

	local a

	time = os.clock()
	initialize_variables_1() --USING INDEXES
	a = os.clock()-time
	std_print(a,"initialize_variables_1")
	time = os.clock()

	randomize_input() --WAS NOT USING COORDINATES ALREADY
	a = os.clock()-time
	std_print(a,"randomize_input")
	time = os.clock()

	initialize_variables_2() --WAS NOT USING COORDINATES ALREADY
	a = os.clock()-time
	std_print(a,"initialize_variables_2")
	time = os.clock()

	tilt_height_map() --makes the map slope --USING INDEXES MOSTLY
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

	create_temperature_map()--USING INDEXES
	a = os.clock()-time
	std_print(a,"create_temperature_map")
	time = os.clock()

	create_rain_map()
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

	assign_standard_terrain() --MAKE THE VULCANO TO USE INDEXES
	a = os.clock()-time
	std_print(a,"assign_standard_terrain")
	time = os.clock()

	populate_overlay_map()	--MERGE
	a = os.clock()-time
	std_print(a,"populate_overlay_map")
	time = os.clock()

    assign_detailed_terrain()--WHY?
	a = os.clock()-time
	std_print(a,"assign_detailed_terrain")
	time = os.clock()

	generate_manmade_scenery()	--USING INDEXES
	a = os.clock()-time
	std_print(a,"generate_manmade_scenery")
	time = os.clock()

    assign_manmade_terrain()	--NOTHING
	a = os.clock()-time
	std_print(a,"assign_manmade_terrain")
	time = os.clock()

	redraw_map() --USING INDEXES
	a = os.clock()-time
	std_print(a,"redraw_map")
	time = os.clock()

	wesnoth.interface.add_chat_message("Map generation time: " .. os.clock()-fulltime ..  " ms. Seed number: " .. map_seed )

	-- for i,i2 in ipairs(iget_ring(304,2,2)) do
	-- 	wesnoth.wml_actions.label({x=(i2-1)%map_width2,y=math.floor((i2-1)/map_width2),text=i2})
	-- 	wesnoth.wml_actions.terrain({x=(i2-1)%map_width2,y=math.floor((i2-1)/map_width2),terrain="Mv"})
	-- end
	-- for i,i2 in ipairs(iget_ring(705,3,3)) do
	-- 	wesnoth.wml_actions.label({x=(i2-1)%map_width2,y=math.floor((i2-1)/map_width2),text=i2})
	-- 	wesnoth.wml_actions.terrain({x=(i2-1)%map_width2,y=math.floor((i2-1)/map_width2),terrain="Mv"})
	-- end

end

main()
--TODO make sure it's not placed in sunken parts of human castle/ sink items?

--TODO add windmills to castle field generation

--TODO how to handle wrecks on ice?

--TODO place whirlpools (only few of them throught)

-- Convert map to Wesnoth format string, so it can be saved in a file

-- wesnoth.interface.add_chat_message("Step 1: " .. 1 ..  " value: " ..1)

--wesnoth.wml_actions.set_menu_item({id="generate_map",description="Generate Map",{"command",{{"lua",{code ="wesnoth.dofile '~add-ons/Bandits_from_Brown_Hills/22.3.water(xy-switch).lua'"}}}},{"default_hotkey",{key="G"}}})

--Bluffs wait, maybe add waterfall?

--Can make rice field with crop overlay + ford? -- maybe?

--Todo make new bridge terrain: crop of som stilts form the plank bridge and add more corss sections for normal/decrepid bridges.

--Teleport issue, seem to not teleport to any area that is part of resized map

--todo allow for more compac camp placement if many sides on small map or is lack of land.. see maps getting camps in ocean

--TODO
-- make kelps to "swarm" more
-- river freezing point
-- temperature bias map and some noise
-- more map splits, map shapes
-- Stone bridges and rubble
-- (would be good to place villages on small islands, into lakes)

--Torches next to high quality roads entering a castle
--Trash, and Remains

--TODO 2
--make roads go around farms

--TODO flowers in fords
--TODO distance factor for keeps

--Todo make it easy to move images etc from save file into scenario file for UCM

--Todo beutify the ford lines that comes from natural roads

--Todo add custom natural road for snow/ice.. perhaps make it an overlay and make it connect a path like bridges would .. only do it if it can change the movement cost

--convert seashells to images and submerge them where needed

--todo store adjacant tiles in global table, replace most uses of get_ring

--todo fix an issue with a new bridge merging with and old stright bridge..You would have to build a function that propagates over the old bridge and replaces it with a wood bridge
