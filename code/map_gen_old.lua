--User input
local map_seed = math.random(0,999999)
--map_seed=175214
wesnoth.interface.add_chat_message("Map generation random seed nr: " .. map_seed )
math.randomseed(map_seed)
local map_width=50	--20 50 135
local map_height=30	--20 30 65
local randomize_factor=0.2 --0; 0.1; 0.5
local roads_multiplier=3 --0 means no roads, 1 will make sure there is 1 road between each side/player, any more will just increase the amount
local villages_multiplier=5 --roughly the number of villages per side on the map
local camp_size=4
local do_manmade_terrain=true
local fully_randomize=true
local mountain_terrain_portion=70
local desert_terrain_portion=70
local forest_terrain_portion=140
local seawater_terrain_portion=700
local freshwater_terrain_portion=700
local snow_terrain_portion=0
local swamp_terrain_portion=40
local flatland_terrain_portion=200

--Tile information
local terrain_type_sets={} --Auto adjusted
local all_tiles={} --Auto adjusted
local adjacency_array={} --Auto adjusted
local tile_map={} --Auto adjusted
local tile_info_last_x,tile_info_last_y=0,0 --Auto adjusted
local tile_info_last_base_index=0 --Auto adjusted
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
	is_beach=17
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
	village=1<<19
}

--General vars
local time=wesnoth.ms_since_init()
local map_tile_count=(map_height+2)*(map_width+2)
local map_playable_tile_count=(map_height)*(map_width)
local map_side_scale=math.max(map_width,map_height)/50
local map_area_scale=map_tile_count/1664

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

--Manmade terrain vars
local road_data={} --Auto adjusted
local road_natural_factor=0.5
local manmade_stage=false --Auto adjusted

--Utility functions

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

local function is_on_map(loc, playable_area) -- if within map boundaries, the map size should be passed, for maximum clarity
    if playable_area and (loc.x < 1 or loc.x > map_width or loc.y < 1 or loc.y > map_height) then
		return false
	elseif loc.x < 0 or loc.x > map_width+1 or loc.y < 0 or loc.y > map_height+1 then
        return false
    end
    return true
end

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

	do -- get an array of all tiles, in order from top-left to bottom-right, column by column
		all_tiles={}
	end

	do --precalculate adjacency map up to 5 radius range
		for y = 0, map_height+1 do
			local y_part=y*(map_width+2)+1
			for x = 0, map_width+1 do
				local index=y_part+x
				adjacency_array[index]={{},{},{},{},{},{}}
				adjacency_array[index][1]={x=x,y=y}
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
								table.insert(adjacency_array[index][math.floor(distance+1.5)], tile)
							end
						end
					end
				end
			end
		end
	end
end

local function randomize_whole_number(number, factor)
	return math.floor(number * (1 + (math.random() * 2 - 1) * factor) + math.random())
end

local function random_bell_curve(strength) --strength=0 is normal randomness, strength=10 will return numbers very close to 0.5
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

local function bool_to_int(value)
	return value and 1 or 0
end

local function create_priority_queue() --used to sort quicker than lua sorting can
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

local function get_ring(center, min, max) -- Get hexagonal ring of tiles between min and max distance
    local center_index=center.y*(map_width+2)+center.x+1
	local tiles = {}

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
					end
				end
			end
		end
	end

    return tiles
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

local function hex_random_path(start_point,end_point,homing_strength,max_steps) --Returns a list of tiles (a path), homing_strength is how meandering the path is (1=straight path).
	if homing_strength>1 then
		homing_strength=1
	elseif homing_strength<0 then
		homing_strength=0
	end
	if not max_steps then
		max_steps=9999
	end
	local path={start_point}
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
			table.insert(path,next_pos)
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

local function index(x,y,tag) --tile_map[index(x,y,"water_height")]
	if x~=tile_info_last_x or y~=tile_info_last_y then
		tile_info_last_x=x
		tile_info_last_y=y
		tile_info_last_base_index=(y*(map_width+2)+x)*index_tag_count
	end
	if tag then
		return tile_info_last_base_index+tile_tags_indices[tag]
	else
		return tile_info_last_base_index
	end
end

local function smooth_tile_map(tag, iterations, strength, min_dif, max_dif)
	local TAG = tile_tags_indices[tag]
	local width = map_width + 2
	local height = map_height + 2
	local tile_count = width * height

	iterations = (iterations and iterations >= 0) and iterations or 1
	strength   = (strength and strength >= 0) and strength or 1
	min_dif    = (min_dif and min_dif >= 0) and min_dif or 0
	max_dif    = (max_dif and max_dif >= 0) and max_dif or 0

	local current_array = {}
	local updated_array = {}
	local adjacency = {}

	-- Precompute adjacency once
	for y = 0, map_height + 1 do
		for x = 0, map_width + 1 do
			local i = y * width + x + 1
			current_array[i] = tile_map[index(x, y) + TAG]
			updated_array[i] = current_array[i]
			local parity = x % 2
			local directions = parity == 0 and
				{{0, -1}, {1, 1}, {1, 0}, {0, 1}, {-1, 1}, {-1, 0}} or
				{{1, -1}, {0, -1}, {1, 0}, {0, 1}, {-1, -1}, {-1, 0}}
			local neighbors = {}
			for _, d in ipairs(directions) do
				local nx, ny = x + d[1], y + d[2]
				if nx >= 0 and nx <= map_width + 1 and ny >= 0 and ny <= map_height + 1 then
					neighbors[#neighbors + 1] = ny * width + nx + 1
				end
			end
			adjacency[i] = neighbors
		end
	end

	-- Smoothing iterations
	for iter = 1, iterations do
		for i, value in ipairs(current_array) do
			local sum = value
			local neighbors = adjacency[i]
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
	for y = 0, map_height + 1 do
		for x = 0, map_width + 1 do
			local i = y * width + x
			tile_map[i * index_tag_count + TAG] = current_array[i + 1]
		end
	end
end

local function smooth_map(score_map, iterations, strength, min_dif, max_dif)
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
					local adjacent_cells = get_ring({x = x, y = y},1,1)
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

local function shuffle_array(array) --Fisher-Yates algorithm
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

local function submerge_tile_string(x,y,do_partial_submerge, x_offset, y_offset) --the offset will adjust the water line
	local x_offset=x_offset or 0
	local y_offset=y_offset or 0
	local image_string=""
	local water_height=tile_map[index(x, y, "water_height")]
	local tags=tile_tags(x,y)
	if tags.water then
		if not do_partial_submerge then
			if water_height>level_water_deep_min then
				image_string="~O(10%)~CS(-50,-50,-40)"
			elseif water_height>level_water_shallow_min then
				image_string="~O(25%)~CS(-40,-40,-30)"
			elseif water_height>level_water_ford_min then
				image_string="~O(50%)~CS(-30,-30,-20)"
			end
			return image_string
		else
			image_string=image_string.."~CS(-20,-20,-20)" --darken to make it look wet
			if water_height>level_water_deep_min then
				water_height="0.8"
			elseif water_height>level_water_shallow_min then
				water_height="0.4"
			elseif water_height>level_water_ford_min then
				water_height="0.2"
			else
				water_height="0"
			end
			local water_line_string= "y<"..tostring(y_offset).."+height*(0.7-"..water_height.."-0.4*((abs(x+"..tostring(x_offset).."-width/2))^1.9)/((width/2)^1.9))"
			image_string=image_string..
			"~CHAN(" ..
				"red   *("..water_line_string.." and 1 or 1-0.5*((y*1.0)/height)),"..
				"green *("..water_line_string.." and 1 or 1-0.5*((y*1.0)/height)),"..
				"blue  *("..water_line_string.." and 1 or 1-0.4*((y*1.0)/height)),"..
				"alpha *("..water_line_string.." and 1 or (0.75-(y*0.75)/height))"..
			")"
			return image_string
		end
	end
	return ""
end

local function generate_water_and_sediment_flow(adj_map, shuffled_indices, offset)
	local TAG_HEIGHT = tile_tags_indices["height"]
	local TAG_WH = tile_tags_indices["water_height"]
	local TAG_WHCHANGE = tile_tags_indices["water_height_change"]
	local TAG_SEDIMENT = tile_tags_indices["water_sediment"]
	local TAG_SDCHANGE = tile_tags_indices["water_sediment_change"]
	local TAG_FLOW = tile_tags_indices["water_flow"]

	for j = 1, #shuffled_indices do
		local idx = shuffled_indices[((j + offset - 1) % #shuffled_indices) + 1]
		local x = idx % (map_width + 2)
		local y = math.floor(idx / (map_width + 2))
		local base = index(x, y)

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

		for _, adj_idx in ipairs(adj_list) do
			local ax = adj_idx % (map_width + 2)
			local ay = math.floor(adj_idx / (map_width + 2))
			local ab = index(ax, ay)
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

	local function update_adjacant(x,y)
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
			end
		end

		for key,index in pairs(tile_tags_indices) do
			tile_tags_numbered[index]=key
		end
		index_tag_count=#tile_tags_numbered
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

local function update_slope_map()
	local step_x,step_y=0,0
	local curent_height=0
	local height=0
	local lowest_tile={0,0,0}
	local highest_tile={0,0,0}
	local length_reached=0
	local lowest_point_data={0,0,0,0}
	local highest_point_data={0,0,0,0}
	local angle=0

	for x = 0, map_width+1 do
        for y = 0, map_height+1 do
			step_x,step_y=x,y
			curent_height=tile_map[index(x, y, "height")]
			length_reached=0

			--Go down hill
			for i=1,10 do
				lowest_tile={curent_height, step_x, step_y}
				local adj_tiles=get_ring({x=step_x,y=step_y},1,1,true)
				if #adj_tiles~=6 and i>=3 then --At the edge of the map and count over 3
					lowest_tile={0, step_x, step_y}
				else
					for j,tile in ipairs(get_ring({x=step_x,y=step_y},1,1,true)) do
						height=tile_map[index(tile.x, tile.y, "height")]
						if height<lowest_tile[1] then
							lowest_tile={height, tile.x, tile.y}
						end
					end
				end
				if lowest_tile[2]~=step_x or lowest_tile[3]~=step_y then
					length_reached=length_reached+1
					step_x=lowest_tile[2]
					step_y=lowest_tile[3]
					curent_height=lowest_tile[1]
				else
					break
				end
			end
			lowest_point_data={curent_height, step_x, step_y, length_reached}

			--Go up hill
			if length_reached<3 then --If too close to edge or local low point we will try going up hill instead
				step_x,step_y=x,y
				curent_height=tile_map[index(x, y, "height")]
				length_reached=0

				for i=1,10 do
					highest_tile={curent_height, step_x, step_y}
					local adj_tiles=get_ring({x=step_x,y=step_y},1,1,true)
					if #adj_tiles~=6 and i>=3 then --At the edge of the map and count over 3
						highest_tile={0, step_x, step_y}
					else
						for j,tile in ipairs(adj_tiles) do
							if is_on_map(tile) then
								height=tile_map[index(tile.x, tile.y, "height")]
								if height>highest_tile[1] then
									highest_tile={height, tile.x, tile.y}
								end
							end
						end
					end
					if highest_tile[2]~=step_x or highest_tile[3]~=step_y then
						length_reached=length_reached+1
						step_x=highest_tile[2]
						step_y=highest_tile[3]
						curent_height=highest_tile[1]
					else
						break
					end
				end
			end
			highest_point_data={curent_height, step_x, step_y, length_reached}

			if lowest_point_data[4]>=highest_point_data[4] then --get the longest path we got
				angle=math.atan(y-lowest_point_data[3], x-lowest_point_data[2])
			else
				angle=math.atan(y-highest_point_data[3], x-highest_point_data[2])+math.pi
			end
			angle=(angle%(2*math.pi)+(2*math.pi))%(2*math.pi) --get to 0-2*pi
			tile_map[index(x, y, "slope_direction")]=angle
		end
	end
end

local function tilt_height_map()
	local maps={}
	local tilt_height_map={}
	for x = 0, map_width+1 do
		tilt_height_map[x]={}
		for y = 0, map_height+1 do
			tilt_height_map[x][y]={}
		end
	end

	local function normalize_map(map, max_height, set_tilt_angle)
		local lowest_point=0
		local highest_point=0
		local offset=0
		local normalization_factor=0
		local lowest_point_x=0
		local highest_point_x=0
		local lowest_point_y=0
		local highest_point_y=0

		--Get min and max values
		for x=0,map_width+1 do
			for y=0, map_height+1 do
				if x==0 and y==0 then
					lowest_point=map[x][y]
					highest_point=map[x][y]
				end
				if map[x][y]<lowest_point then
					lowest_point=map[x][y]
					if set_tilt_angle then
						lowest_point_x=x
						lowest_point_y=y
					end
				end
				if map[x][y]>highest_point then
					highest_point=map[x][y]
					if set_tilt_angle then
						highest_point_x=x
						highest_point_y=y
					end
				end
			end
		end

		--Set map_tilt_angle (A global var)
		if set_tilt_angle then
			map_tilt_angle=math.atan((lowest_point_y-highest_point_y), (lowest_point_x-highest_point_x))-math.pi
		end

		--Offset all values so that min value is 0
		if lowest_point~=0 then
			offset=lowest_point
			highest_point=highest_point-offset
			for x=0,map_width+1 do
				for y=0, map_height+1 do
					map[x][y]=map[x][y]-offset
				end
			end
		end

		--Multiply all values so that max value is 1
		if highest_point~=max_height then
			normalization_factor=max_height/highest_point
			for x=0,map_width+1 do
				for y=0, map_height+1 do
					map[x][y]=map[x][y]*normalization_factor
				end
			end
		end
		return map
	end

	local function merge_maps(maps)
		local map_count=#maps
		local sum=0
		local return_map={}
		for x=0,map_width+1 do
			return_map[x]={}
			for y=0, map_height+1 do
				sum=0
				for i=1,map_count do
					sum=sum+maps[i][x][y]
				end
				return_map[x][y]=sum
			end
		end
		return return_map
	end

	local function tilt_hill_or_basin_at_edge(doHill)
		local map={}
		local tilt=-1 --Hill
		if not doHill then
			tilt=1 --Basin
		end

		--Decide on the start point
		local side=math.random(1,4)
		local x,y=0,0
		if side==1 then
			x=0
			y=math.random(0,map_height+1)
		elseif side==2 then
			x=math.random(0,map_width+1)
			y=0
		elseif side==3 then
			x=map_width+1
			y=math.random(0,map_height+1)
		else
			x=math.random(0,map_width+1)
			y=map_height+1
		end

		--Apply
		local distance=0
		for x2 = 0, map_width+1 do
			map[x2]={}
			for y2 = 0, map_height+1 do
				distance=math.sqrt(((x-x2)*math.sqrt(3))^2 + ((y-y2)*1.5)^2)
				map[x2][y2]=distance*tilt
			end
		end

		return map
	end

	local function tilt_by_gradiant()
		local map={}
		local angle = math.random() * 2 * math.pi  -- Random angle in radians
		local dx = math.cos(angle)
		local dy = math.sin(angle)

		for x = 0, map_width+1 do
			map[x] = {}
			for y = 0, map_height+1 do
				-- Calculate the distance from the "high point" (opposite of tilt direction)
				map[x][y] = dx * (x - (map_width+2) / 2) + dy * (y - (map_height+2) / 2)
			end
		end

		return map
	end

	function tilt_hill_or_basin_in_middle(doHill)
		local map={}
		local x=math.floor(random_bell_curve(5)*(map_width+1)+0.5)
		local y=math.floor(random_bell_curve(5)*(map_height+1)+0.5)
		local tilt=-1 --Hill
		if not doHill then
			tilt=1 --Basin
		end

		--Apply
		local distance=0
		for x2 = 0, map_width+1 do
			map[x2]={}
			for y2 = 0, map_height+1 do
				distance=math.sqrt(((x-x2)*math.sqrt(3))^2 + ((y-y2)*1.5)^2)
				map[x2][y2]=distance*tilt
			end
		end

		return map

	end

	local function tilt_ridge_or_valley(doRidge)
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
				end_x=-math.floor(5*map_side_scale)
				end_y=math.floor(random_bell_curve(0.5)*(map_height+1)+0.5)
			elseif side==2 then
				end_x=math.floor(random_bell_curve(0.5)*(map_width+1)+0.5)
				end_y=-math.floor(5*map_side_scale)
			elseif side==3 then
				end_x=math.floor(map_width+1+5*map_side_scale)
				end_y=math.floor(random_bell_curve(0.5)*(map_height+1)+0.5)
			else
				end_x=math.floor(random_bell_curve(0.5)*(map_width+1)+0.5)
				end_y=math.floor(map_height+1+5*map_side_scale)
			end
		end

		--Format map table
		for x=0,(map_width+1) do
			if not map[x] then
				map[x]={}
			end
		end

		--Create ridge/valley line and add the low/high points to map
		while true do
			if math.random()>0.5 then
				line=hex_random_path({x=start_x,y=start_y},{x=end_x,y=end_y},math.random(3,15)/100)
			else
				line=hex_curved_line({x=start_x,y=start_y}, {x=end_x,y=end_y}, math.random(1, 3), map_side_scale*12+8)
			end

			local found=false
			for _, pos in ipairs(line) do
				if is_on_map(pos) then
					found=true
					break
				end
			end
			if found then
				break --break loop if any part of the line is on the map
			end
		end

		--Set the main heights/lows
		for _, pos in ipairs(line) do
			if is_on_map(pos) then
				map[pos.x][pos.y]=0
				--wesnoth.map.add_label({x=pos.x,y=pos.y,text="h"})
			end
		end

		--Iterate over map to apply distance from a tile to the nearest low point
		local change_done=false
		while true do --keep doing it until ther is no change_done
			change_done=false

			for x=0,(map_width+1) do
				for y=0,(map_height+1) do
					if map[x][y] then
						for i,adj_tile in ipairs(get_ring({x=x,y=y},1,1)) do
							if not map[adj_tile.x][adj_tile.y] then
								map[adj_tile.x][adj_tile.y]=map[x][y]+1 -- Add 1 to distance from low point
								change_done=true
							elseif map[adj_tile.x][adj_tile.y]>(map[x][y]+1) then
								map[adj_tile.x][adj_tile.y]=map[x][y]+1 -- Lower point found, replace old one with new low
								change_done=true
							end
						end
					end
				end
			end

			--Redo same iteration but backwards (since slopes are often directional we can faster follow them by iterating from diffrent directions)
			for x=(map_width+1),0,-1 do
				for y=(map_height+1),0,-1 do
					if map[x][y] then
						for i,adj_tile in ipairs(get_ring({x=x,y=y},1,1)) do
							if not map[adj_tile.x][adj_tile.y] then
								map[adj_tile.x][adj_tile.y]=map[x][y]+1 -- Add 1 to distance from low point
								change_done=true
							elseif map[adj_tile.x][adj_tile.y]>(map[x][y]+1) then
								map[adj_tile.x][adj_tile.y]=map[x][y]+1 -- Lower point found, replace old one with new low
								change_done=true
							end
						end
					end
				end
			end

			if not change_done then
				break
			end
		end

		--Convert values to negative if we are doing a Ridge
		if tilt==-1 then
			for x=0,(map_width+1) do
				for y=0,(map_height+1) do
					 map[x][y]=map[x][y]*tilt
				end
			end
		end

		return map
	end

	local function apply_to_base_height_map(map)
		for x = 0, map_width+1 do
			for y = 0, map_height+1 do
				tile_map[index(x, y, "height")]=tile_map[index(x, y, "height")]+map[x][y]
			end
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
	local start_x, start_y = 0, 0
	local end_x, end_y = 0, 0
	local direction = 0
	local unaltered_tiles = {}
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
	for x = 0, map_width + 1 do
		mountain_height_map[x] = {}
		for y = 0, map_height + 1 do
			if mountain_system==1 then
				mountain_height_map[x][y] = math.random() * map_max_noise_height * 0.5
			else
				mountain_height_map[x][y] = 0
			end
		end
	end

	if math.random() > 0.5 then do_branches = true end

	if mountain_system ~= 1 then
		-- Fill unaltered_tiles
		for x = 0, map_width + 1 do
			for y = 0, map_height + 1 do
				unaltered_tiles[x .. "," .. y] = { x = x, y = y }
			end
		end

		for i = 1, 9999 do
			-- Select a tile
			local keys = {}
			for k in pairs(unaltered_tiles) do table.insert(keys, k) end
			if #keys == 0 then break end

			local tile = unaltered_tiles[keys[math.random(#keys)]]
			start_x, start_y = tile.x, tile.y
			new_tilt_angle = tile_map[index(start_x, start_y, "slope_direction")]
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
				new_tilt_angle = tile_map[index(start_x, start_y, "slope_direction")]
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

				end_x = math.floor(start_x + math.cos(section_angle + direction * math.pi) * section_length)
				end_y = math.floor(start_y + math.sin(section_angle + direction * math.pi) * section_length)

				local path = (mountain_path_type == 1) and
					hex_curved_line({ x = start_x, y = start_y }, { x = end_x, y = end_y }, math.random(1, 3), 3) or
					hex_random_path({ x = start_x, y = start_y }, { x = end_x, y = end_y }, math.random(30, 50) / 100)

				for _, location in ipairs(path) do
					if not is_branch then
						start_x, start_y = location.x, location.y
						if math.abs(tile_map[index(start_x, start_y, "slope_direction")] - old_tilt_angle) > math.pi / 4 then
							break
						end
					end

					slope_factor = 1 / (section_width + 1)
					range_length_left = range_length_left - 1
					if range_length_left < 0 then
						break
					end
					for _, tile in ipairs(get_ring(location, 0, section_width)) do
						distance = hex_distance(location, tile)
						height = section_height * (math.random() / 5 + 0.8)
						if distance > 0 then
							height = height - (height * distance * slope_factor)
						end

						if height > mountain_height_map[tile.x][tile.y] and math.abs(tile_map[index(tile.x, tile.y, "slope_direction")] - old_tilt_angle) < math.pi / 4 then --the slope_direction condition should prevent mountatins on other side of a ridge
							unaltered_tiles[tile.x .. "," .. tile.y] = nil
							mountain_height_map[tile.x][tile.y] = height
						end
					end
				end
			end
		end
	end

	-- Apply mountain heights to tile_map
	for x = 0, map_width + 1 do
		for y = 0, map_height + 1 do
			tile_map[index(x, y, "height")] = tile_map[index(x, y, "height")] + mountain_height_map[x][y]
		end
	end
	smooth_tile_map("height", map_smoothing_factor*25, map_smoothing_factor, 15 - (map_smoothing_factor * 15))

	-- Fill out steepness map
	local adjacent_height_sum = 0
	local adjacent_count = 0
	for x = 0, map_width+1 do
		for y = 0, map_height+1 do
			adjacent_count = 0
			adjacent_height_sum = 0
			for _, adj_tile in ipairs(get_ring({x = x, y = y}, 1, 1)) do
				adjacent_count = adjacent_count + 1
				adjacent_height_sum = adjacent_height_sum + tile_map[index(adj_tile.x, adj_tile.y, "height")]
			end
			tile_map[index(x, y, "steepness")] = math.max(0, tile_map[index(x, y, "height")] - (adjacent_height_sum / adjacent_count))
		end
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
		local count=0
		for x = 0, map_width + 1 do
			for y = 0, map_height + 1 do
				count=count+1
				candidate_list[count]={tile_map[index(x, y, "height")],x,y}
			end
		end

		--Sort
		table.sort(candidate_list, function(a, b) return a[1] < b[1] end)

		--Set level_sea_surface
		for i,t in ipairs(candidate_list) do
			if i>=seawater_terrain_goal or i==count then
				level_sea_surface=t[1]
				break
			end
		end
	end

	--fill out lowest_flow_map at start to highest possible height
	for x = 0, map_width+1 do
		lowest_flow_map[x]={}
		for y = 0, map_height+1 do
			lowest_flow_map[x][y]=map_max_tilt_height+map_max_noise_height
		end
	end

	local function get_lowest_flow_adjacent(loc) --Gets the lowest nearby height that a water can flow off the map at (builds a path of least resistance)
		local adjacents=get_ring(loc, 1, 1)
		local lowest_point=-1
		local point=0

		if #adjacents~=6 then
			lowest_point=0 --At the edge
		else
			for _, adj in ipairs(adjacents) do
				point=math.max(tile_map[index(adj.x, adj.y, "height")], lowest_flow_map[adj.x][adj.y])
				if lowest_point==-1 or (point < lowest_point) then
					lowest_point=point
				end
			end
		end

		--Update change_found if a new low is found for hex
		if lowest_flow_map[loc.x][loc.y]~=lowest_point then
			change_found=true
		end
		return lowest_point
	end

	--iterate the flow height maping
	while true do
		change_found=false

		--iterate from diffrent directions to speed it up since flows often goes in a specific direction
		for x = 0, map_width+1, 1 do
			for y = 0, map_height+1, 1 do
				lowest_flow_map[x][y]=get_lowest_flow_adjacent({x = x, y = y})
			end
		end
		for x = map_width+1, 0, -1 do
			for y = map_height+1, 0, -1 do
				lowest_flow_map[x][y]=get_lowest_flow_adjacent({x = x, y = y})
			end
		end
		for x = map_width+1, 0, -1 do
			for y = 0, map_height+1, 1 do
				lowest_flow_map[x][y]=get_lowest_flow_adjacent({x = x, y = y})
			end
		end
		for x = 0, map_width+1, 1 do
			for y = map_height+1, 0, -1 do
				lowest_flow_map[x][y]=get_lowest_flow_adjacent({x = x, y = y})
			end
		end

		if not change_found then
			break
		end
	end

	--fill out water map
	for x = 0, map_width+1 do
		for y = 0, map_height+1 do
			tile_map[index(x, y, "water_height")]=math.max(0, math.max(lowest_flow_map[x][y], level_sea_surface) - tile_map[index(x, y, "height")])
		end
	end
end

local function create_temperature_map()
	for x = 0, map_width+1 do
		for y = 0, map_height+1 do
			if tile_map[index(x, y, "height")] then
				tile_map[index(x, y, "temperature")]=max_temperature - (tile_map[index(x, y, "height")]+tile_map[index(x, y, "water_height")])/(map_max_noise_height+map_max_tilt_height)*30
			end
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
		local steepness_offset=index(0, 0, "steepness")
		local water_offset=index(0, 0, "water_height")
		local index_multiplier=#tile_tags_numbered
		for i=1,map_tile_count do
			if tile_map[(i-1)*index_multiplier+water_offset]<1 then
				val=tile_map[(i-1)*index_multiplier+steepness_offset]
				sum=sum+val
				if val>val_max then
					val_max=val
				end
			end
		end
		average_steepness=sum/map_tile_count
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
			local rain_adjust=(average_rain-rain_sum/map_tile_count)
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

local function simulate_moving_water()
	local TAG_HEIGHT = tile_tags_indices["height"]
	local TAG_WH = tile_tags_indices["water_height"]
	local TAG_WHCHANGE = tile_tags_indices["water_height_change"]
	local TAG_SEDIMENT = tile_tags_indices["water_sediment"]
	local TAG_SDCHANGE = tile_tags_indices["water_sediment_change"]
	local TAG_FLOW = tile_tags_indices["water_flow"]
	local TAG_RAIN = tile_tags_indices["rain"]

	-- Precompute adjacency and shuffled tile list
	local map_w2 = map_width + 2
	local tile_count = map_w2 * (map_height + 2)
	local adj_map = {}
	local shuffled_indices = {}

	for y = 0, map_height + 1 do
		for x = 0, map_width + 1 do
			local i = y * map_w2 + x
			shuffled_indices[#shuffled_indices + 1] = i
			local parity = x % 2
			local directions = parity == 0 and
				{{0, -1}, {1, 1}, {1, 0}, {0, 1}, {-1, 1}, {-1, 0}} or
				{{1, -1}, {0, -1}, {1, 0}, {0, 1}, {-1, -1}, {-1, 0}}
			local neighbors = {}
			for _, d in ipairs(directions) do
				local nx, ny = x + d[1], y + d[2]
				if nx >= 0 and nx <= map_width + 1 and ny >= 0 and ny <= map_height + 1 then
					table.insert(neighbors, ny * map_w2 + nx)
				end
			end
			adj_map[i] = neighbors
		end
	end

	--local river_extra_depth = level_water_deep_min - (level_water_deep_min - level_water_shallow_min) / 2
	local old_max_flow, new_max_flow_found = 0, 0
	local river_tiles = {}
	local river_water_height_sum, river_count = 0, 0
	local river_depth_max = 0

	for i = 1, water_simulation_iterations do
		old_max_flow = new_max_flow_found
		new_max_flow_found = 0
		local offset = math.random(#shuffled_indices)

		generate_water_and_sediment_flow(adj_map, shuffled_indices, offset)

		if river_water_height_sum > 0 and river_count > 0 then
			river_depth_max = (river_water_height_sum / river_count) * 0.1 * (map_tile_count / river_count)
			river_water_height_sum = 0
		end

		for y = 0, map_height + 1 do
			for x = 0, map_width + 1 do
				local base = index(x, y)
				local wh = tile_map[base + TAG_WH] or 0
				local rain = tile_map[base + TAG_RAIN] or 0
				local divisor = math.max(1, water_simulation_iterations - i - 4)
				tile_map[base + TAG_WHCHANGE] = tile_map[base + TAG_WHCHANGE] + (rain / divisor)

				local whc = tile_map[base + TAG_WHCHANGE] or 0
				local total_wh = wh + whc
				if total_wh <= 0 then goto continue end

				local flow = tile_map[base + TAG_FLOW] or 0
				local velocity = flow / math.max(wh, 1e-5)
				local sediment_carry_capacity = sediment_carry_factor * total_wh * velocity
				local key = x * 10000 + y
				local height = tile_map[base + TAG_HEIGHT]

				if i > (water_simulation_iterations // 2) then
					if river_tiles[key] then
						if river_depth_max > total_wh then
							sediment_carry_capacity = sediment_carry_capacity * river_extra_sediment_carry_factor
						end
					elseif flow > old_max_flow * 0.5 and height > level_sea_surface - 20 then
						river_tiles[key] = true
						if river_depth_max > total_wh then
							sediment_carry_capacity = sediment_carry_capacity * river_extra_sediment_carry_factor
						end
					end
				end

				if height > level_sea_surface - 20 and flow > new_max_flow_found then
					new_max_flow_found = flow
				end

				if i == ((water_simulation_iterations // 4) + 1) and river_tiles[key] then
					river_water_height_sum = river_water_height_sum + total_wh
					river_count = river_count + 1
				end

				local sediment = (tile_map[base + TAG_SEDIMENT] or 0) + (tile_map[base + TAG_SDCHANGE] or 0)
				local sediment_change = sediment_carry_capacity - sediment
				if sediment_change > 0 then
					sediment_change = sediment_change * water_erosion_factor
					if river_tiles[key] then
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

				if i ~= water_simulation_iterations then
					tile_map[base + TAG_WHCHANGE] = 0
					tile_map[base + TAG_SDCHANGE] = 0
					tile_map[base + TAG_FLOW] = 0
				end

				::continue::
			end
		end
	end
end

local function update_temperature_map()
	--Air temp effect
	for x = 0, map_width+1 do
		for y = 0, map_height+1 do
			if tile_map[index(x, y, "height")] then
				tile_map[index(x, y, "temperature")]=tile_map[index(x, y, "temperature")]+(tile_map[index(x, y, "temperature_air")]-tile_map[index(x, y, "temperature")])/2
			end
		end
	end--Shadow from nearby heights temp effect
	local steepness=0
	local steepness_level=0
	local steepness_adjacent=0
	local steepness_adjacent_level=0
	for x = 0, map_width+1 do
		for y = 0, map_height+1 do
			if tile_map[index(x, y, "height")] then
				steepness=tile_map[index(x, y, "steepness")]
				if steepness>level_steepness_impassable_mountains_min then
					steepness_level=2.5
				elseif steepness>level_steepness_mountains_min then
					steepness_level=2
				elseif steepness>level_steepness_hills_min then
					steepness_level=1.5
				else
					steepness_level=1
				end
				for i,l in ipairs(get_ring({x=x, y=y},1,1)) do
					if tile_map[index(l.x, l.y, "height")] and (i==2 or i==4 or i==6) then --se, s ,sw
						steepness_adjacent=tile_map[index(l.x, l.y, "steepness")]+tile_map[index(l.x, l.y, "water_height")]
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
							tile_map[index(x, y, "temperature")]=tile_map[index(x, y, "temperature")]-(steepness_adjacent_level-steepness_level)
						end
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
		for x = 0, map_width + 1 do
			for y = 0, map_height + 1 do
				if is_on_map({x=x,y=y},true) then
					temp=tile_map[index(x, y, "temperature")]
					count=count+1
					candidate_list[count]={temp,x,y}
				end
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
		for x = 0, map_width + 1 do
			for y = 0, map_height + 1 do
				tile_map[index(x, y, "temperature")]=tile_map[index(x, y, "temperature")]-temp_adjust
			end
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
	for x = 0, map_width + 1 do
		for y = 0, map_height + 1 do
			if is_on_map({x=x,y=y},true) then
				water=tile_map[index(x, y, "water_height")]
				if water>0 then
					count=count+1
					candidate_list[count]={water,x,y}
				end
			end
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
				reef_canidate_list[shallow_water_count]={tile_map[index(t[2],t[3], "steepness")],t[2],t[3]}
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
	for x = 0, map_width + 1 do
		for y = 0, map_height + 1 do
			if is_on_map({x=x,y=y},true) then
				steepness=tile_map[index(x, y, "steepness")]
				water=tile_map[index(x, y, "water_height")]
				if water<level_water_ford_min then
					count=count+1
					candidate_list[count]={steepness,x,y}
				end
			end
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
	for x = 0, map_width + 1 do
		for y = 0, map_height + 1 do
			if is_on_map({x=x,y=y},true) then
				water_height=tile_map[index(x, y, "water_height")]
				--tile_map[index(x, y, "temperature")]>=0 and
				if tile_map[index(x, y, "steepness")]<level_steepness_hills_min and water_height<level_water_ford_min and water_height>0 and tile_map[index(x, y, "height")]>(level_sea_surface+swamp_sea_height_dif)then
					count=count+1
					candidate_list[count]={water_height,x,y}
				end
			end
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

	for x = 0, map_width+1 do --Groundwater sharing loop
        for y = 0, map_height+1 do
			water=tile_map[index(x, y, "water_height")]
			if water>=max_water then
				moisture=1 --Over saturation
			else
				moisture=water/max_water --Moisture from water above
			end
			tile_map[index(x, y, "soil_moisture")]=moisture
		end
	end-- Smooth to simulate the groundwater being shared to adjacant tiles

	for x = 0, map_width+1 do
        for y = 0, map_height+1 do
			water=tile_map[index(x, y, "water_height")]
			moisture=tile_map[index(x, y, "soil_moisture")] --Get groundwater moisture
			rainfall=tile_map[index(x, y, "rain")]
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
			tile_map[index(x, y, "soil_moisture")]=moisture
		end
	end

	smooth_tile_map("soil_moisture", math.random(5, 15))

	--add moisture to water tiles
	for x = 0, map_width+1 do
        for y = 0, map_height+1 do
			local water=tile_map[index(x, y, "water_height")]
			local moisture=tile_map[index(x, y, "soil_moisture")]
			if water>level_water_shallow_min then
				tile_map[index(x, y, "soil_moisture")]=moisture+10
			elseif water>level_water_ford_min then
				tile_map[index(x, y, "soil_moisture")]=moisture+4
			elseif water>level_water_mud_min then
				tile_map[index(x, y, "soil_moisture")]=moisture+2
			end
		end
	end
end

local function recalculate_dryland_thresholds() --also does beaches
	local candidate_list={}
	local remaining_count=0

	do--First we handle beaches, since they counts as deserts in this game
		for x = 0, map_width + 1 do--Add sediment values
			for y = 0, map_height + 1 do
				tile_map[index(x, y, "is_beach")]=tile_map[index(x, y, "water_sediment")]
			end
		end--Smoothen beach_map
		for x = 0, map_width + 1 do --Fill canidate list and reset beach_map
			for y = 0, map_height + 1 do
				table.insert(candidate_list,{x=x,y=y,value=tile_map[index(x, y, "is_beach")]})
			end
		end
		local beach_goal=seawater_terrain_goal*0.2+freshwater_terrain_goal*0.1 --set beach tile count goal
		beach_goal=math.floor(math.min(beach_goal, (flatland_terrain_goal+desert_terrain_goal)/2))
		remaining_count=beach_goal
		do --Add extra value if att sea level or if replacing wet tile at sea level
			local height=0
			local water_height=0
			for i,tile in ipairs(candidate_list) do
				height=tile_map[index(tile.x, tile.y, "height")]
				water_height=tile_map[index(tile.x, tile.y, "water_height")]
				if tile_map[index(tile.x, tile.y, "temperature")]>0 and tile_map[index(tile.x, tile.y, "steepness")]<level_steepness_hills_min then
					if height<(level_sea_surface+swamp_sea_height_dif) and water_height>level_water_regular_dirt_min and water_height<level_water_reed_min then
						candidate_list[i].value=999 --force sand on these tiles
					elseif water_height<level_water_mud_min then
						if height<level_sea_surface+100 then
							candidate_list[i].value=candidate_list[i].value*(1+(100+level_sea_surface-height)/2) --want more sand near ocean
						end
					else
						candidate_list[i].value=0 --is swamp or water
					end
				else
					candidate_list[i].value=0 --frozen or hill/mountain
				end
			end
		end
		table.sort(candidate_list, function(a, b) return a.value>b.value end) -- sort candidate_list
		desert_terrain_goal=math.max(0,desert_terrain_goal-beach_goal) --subtract count from desert_terrain_goal
		for i,tile in ipairs(candidate_list) do --set beach_map
			if (tile.value==999 or remaining_count>0) and candidate_list[i].value>0 then
				tile_map[index(tile.x, tile.y, "is_beach")]=1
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
	for x = 0, map_width + 1 do
		for y = 0, map_height + 1 do
			moisture=tile_map[index(x, y, "soil_moisture")]
			if tile_map[index(x, y, "water_height")]<level_water_regular_dirt_min and tile_map[index(x, y, "steepness")]<level_steepness_hills_min then
				count=count+1
				candidate_list[count]={moisture,x,y}
			end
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
	dry_terrain_factor=allocated_dry_tiles/map_tile_count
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
	for x = 0, map_width + 1 do
		for y = 0, map_height + 1 do
			moisture=tile_map[index(x, y, "soil_moisture")]
			sea_height_dif=tile_map[index(x, y, "height")]-level_sea_surface
			temp=tile_map[index(x, y, "temperature")]
			water_adjacent=false
			for i,l in ipairs(get_ring({x=x,y=y},0,1)) do
				if tile_map[index(l.x, l.y, "water_height")]>level_water_regular_dirt_min then
					water_adjacent=true
				end
			end
			if tile_map[index(x, y, "water_height")]<level_water_shallow_min and (tile_map[index(x, y, "water_height")]>level_water_ford_min or tile_map[index(x, y, "steepness")]<level_steepness_mountains_min) then
				candidate_count=candidate_count+1
				candidate_list[candidate_count]={m=moisture,t=temp,s=sea_height_dif,x=x,y=y,w=water_adjacent, beach=tile_map[index(x, y, "is_beach")]}
				if tile_map[index(x, y, "water_height")]<level_water_mud_min and tile_map[index(x, y, "is_beach")]==0 then
					water_free_count=water_free_count+1
				end
				if moisture>highest_moisture_found then
					highest_moisture_found=moisture
				end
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
						tile_map[index(t.x, t.y, "overlay")]="Fetd" --Dead Great Tree
						if is_on_map({x=t.x,y=t.y},true) then
							placed_tree_count=placed_tree_count+1
						end
					else --Normal forest
						if math.random()>(placed_tree_count/desert_forest_goal) then
							tile_map[index(t.x, t.y, "overlay")]="Ftp" --Dense Palm Forest
						else
							tile_map[index(t.x, t.y, "overlay")]="Ftd" --Palm Forest
						end
						if is_on_map({x=t.x,y=t.y},true) then
							placed_tree_count=placed_tree_count+1
						end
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
							tile_map[index(t.x, t.y, "overlay")]="Fetd" --Dead Great Tree
						else
							tile_map[index(t.x, t.y, "overlay")]="Fet" --Great Tree
						end
						if is_on_map({x=t.x,y=t.y},true) then
							placed_tree_count=placed_tree_count+1
						end
						update_tile_tags(t.x,t.y)
					else --Normal forest
						tile_map[index(t.x, t.y, "overlay")]="Fts" --Savanna
						if is_on_map({x=t.x,y=t.y},true) then
							placed_tree_count=placed_tree_count+1
						end
						update_tile_tags(t.x,t.y)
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
					elseif math.random()<0.01 and tile_map[index(t.x, t.y, "water_height")]<level_water_ford_min then --Great tree
						tile_map[index(t.x, t.y, "overlay")]="Fetd" --Dead Great Tree
						if is_on_map({x=t.x,y=t.y},true) then
							placed_tree_count=placed_tree_count+1
						end
						update_tile_tags(t.x,t.y)
					else --Normal forest
						if t.m>1.5 then
							tile_map[index(t.x, t.y, "overlay")]="Ftr" --Rainforest
						elseif math.random()>(placed_tree_count/jungle_goal) then
							tile_map[index(t.x, t.y, "overlay")]="Ft" --Tropical Forest
						else
							tile_map[index(t.x, t.y, "overlay")]="Ftp" --Dense Palm Forest
						end
						if is_on_map({x=t.x,y=t.y},true) then
							placed_tree_count=placed_tree_count+1
						end
						update_tile_tags(t.x,t.y)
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
							tile_map[index(t.x, t.y, "overlay")]="Feta" --Snowy Great Tree
						elseif math.random()>0.3 and t.t>1 then
							tile_map[index(t.x, t.y, "overlay")]="Fet" --Great Tree
						else
							tile_map[index(t.x, t.y, "overlay")]="Feth" --Dead Great Oak Tree
						end
						if is_on_map({x=t.x,y=t.y},true) then
							placed_tree_count=placed_tree_count+1
						end
						update_tile_tags(t.x,t.y)
					else --Normal forest
						temp_dif=t.t-wanted_temp
						if math.random()<(0.05+math.max(0,-(temp_dif+10)/20)) then --small chance of Pine Forest for cold tiles
							if t.t<-0.5 then
								tile_map[index(t.x, t.y, "overlay")]="Fpa" --Snowy Pine Forest
							else
								if math.random()<0.05 then
									tile_map[index(t.x, t.y, "overlay")]="Fdw" --Winter Deciduous Forest (dead)
								else
									tile_map[index(t.x, t.y, "overlay")]="Fp" --Pine Forest
								end
							end
							if is_on_map({x=t.x,y=t.y},true) then
								placed_tree_count=placed_tree_count+1
							end
						elseif math.random()<(0.05+math.max(0,-(temp_dif+5)/20)) then --small chance of Mixed Forest for chilly tiles
							if t.t<1 then
								if t.t<-0.5 then
									tile_map[index(t.x, t.y, "overlay")]="Fma" --Snowy Mixed Forest
								else
									tile_map[index(t.x, t.y, "overlay")]="Fmw" --Winter Mixed Forest
								end
							else
								if math.random()<0.05 then
									tile_map[index(t.x, t.y, "overlay")]="Fdw" --Winter Deciduous Forest (dead)
								else
									if is_autumn then
										tile_map[index(t.x, t.y, "overlay")]="Fmf" --Fall Mixed Forest
									else
										tile_map[index(t.x, t.y, "overlay")]="Fms" --Summer Mixed Forest
									end
								end
							end
							if is_on_map({x=t.x,y=t.y},true) then
								placed_tree_count=placed_tree_count+1
							end
						else
							if t.t<1 then
								if t.t<-0.5 then
									tile_map[index(t.x, t.y, "overlay")]="Fda" --Snowy Deciduous Forest
								else
									tile_map[index(t.x, t.y, "overlay")]="Fdw" --Winter Deciduous Forest
								end
							else
								if math.random()<0.05 then
									tile_map[index(t.x, t.y, "overlay")]="Fdw" --Winter Deciduous Forest (dead)
								else
									if is_autumn then
										tile_map[index(t.x, t.y, "overlay")]="Fdf" --Fall Deciduous Forest
									else
										tile_map[index(t.x, t.y, "overlay")]="Fds" --Summer Deciduous Forest
									end
								end
							end
							if is_on_map({x=t.x,y=t.y},true) then
								placed_tree_count=placed_tree_count+1
							end
						end
						update_tile_tags(t.x,t.y)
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
							tile_map[index(t.x, t.y, "overlay")]="Feta" --Snowy Great Tree
						elseif math.random()>0.3 and t.t>1 then
							tile_map[index(t.x, t.y, "overlay")]="Fet" --Great Tree
						else
							tile_map[index(t.x, t.y, "overlay")]="Feth" --Dead Great Oak Tree
						end
						if is_on_map({x=t.x,y=t.y},true) then
							placed_tree_count=placed_tree_count+1
						end
						update_tile_tags(t.x,t.y)
					else --Normal forest
						temp_dif=t.t-wanted_temp
						if math.random()<(0.05+math.max(0,(temp_dif-10)/20)) then --small chance of Deciduous Forest for hot tiles
							if t.t<1 then
								if t.t<-0.5 then
									tile_map[index(t.x, t.y, "overlay")]="Fda" --Snowy Deciduous Forest
								else
									tile_map[index(t.x, t.y, "overlay")]="Fdw" --Winter Deciduous Forest
								end
							else
								if math.random()<0.05 then
									tile_map[index(t.x, t.y, "overlay")]="Fdw" --Winter Deciduous Forest (dead)
								else
									if is_autumn then
										tile_map[index(t.x, t.y, "overlay")]="Fdf" --Fall Deciduous Forest
									else
										tile_map[index(t.x, t.y, "overlay")]="Fds" --Summer Deciduous Forest
									end
								end
							end
							if is_on_map({x=t.x,y=t.y},true) then
								placed_tree_count=placed_tree_count+1
							end
						elseif math.random()<(0.05+math.max(0,(temp_dif-5)/20)) then --small chance of Mixed Forest for warm tiles
							if t.t<1 then
								if t.t<-0.5 then
									tile_map[index(t.x, t.y, "overlay")]="Fma" --Snowy Mixed Forest
								else
									tile_map[index(t.x, t.y, "overlay")]="Fmw" --Winter Mixed Forest
								end
							else
								if math.random()<0.05 then
									tile_map[index(t.x, t.y, "overlay")]="Fdw" --Winter Deciduous Forest (dead)
								else
									if is_autumn then
										tile_map[index(t.x, t.y, "overlay")]="Fmf" --Fall Mixed Forest
									else
										tile_map[index(t.x, t.y, "overlay")]="Fms" --Summer Mixed Forest
									end
								end
							end
							if is_on_map({x=t.x,y=t.y},true) then
								placed_tree_count=placed_tree_count+1
							end
						else
							if t.t<-0.5 then
								tile_map[index(t.x, t.y, "overlay")]="Fpa" --Snowy Pine Forest
							else
								if math.random()<0.05 then
									tile_map[index(t.x, t.y, "overlay")]="Fdw" --Winter Deciduous Forest (dead)
								else
									tile_map[index(t.x, t.y, "overlay")]="Fp" --Pine Forest
								end
							end
							if is_on_map({x=t.x,y=t.y},true) then
								placed_tree_count=placed_tree_count+1
							end
						end
					end
					update_tile_tags(t.x,t.y)
				else
					break
				end
			end
			placed_tree_sum=placed_tree_sum+placed_tree_count
		end
	end
end

local function generate_natural_scenery()


end

local function assign_standard_terrain()
	local steepness=0
    local water_height=0

	local function get_bottom_adjacent_hexes(loc)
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
	for x = 0, map_width+1 do
        for y = 0, map_height+1 do
			if tile_map[index(x, y, "is_beach")]==1 then
				tile_map[index(x, y, "terrain")]="Ds" --Beach Sands
			end
		end
    end

	--High water tiles
	for x = 0, map_width+1 do
        for y = 0, map_height+1 do
			if tile_map[index(x, y, "terrain")]=="" then
				water_height=tile_map[index(x, y, "water_height")]
				if water_height>level_water_ford_min then
					if water_height>level_water_deep_min then
						if tile_map[index(x, y, "temperature")]>deep_water_freeze_point then
							if water_type=="grey" then
								tile_map[index(x, y, "terrain")] = "Wog" --Gray Deep Water
							elseif water_type=="blue" then
								tile_map[index(x, y, "terrain")] = "Wo" --Medium deep water
							elseif water_type=="turquoise" then
								tile_map[index(x, y, "terrain")] = "Wot" --Tropical deep water
							end
						else
							tile_map[index(x, y, "terrain")] = "Ai" --Ice
						end
					elseif water_height>level_water_shallow_min then
						if tile_map[index(x, y, "temperature")]>shallow_water_freeze_point then
							if tile_map[index(x, y, "steepness")]>level_steepness_reef_min and math.random()<reef_placement_chance and water_height<(level_water_deep_min-(level_water_deep_min-level_water_shallow_min)/2) then
								if water_type=="grey" then
									tile_map[index(x, y, "terrain")] = "Wwrg" --Gray Coastal Reef
								elseif water_type=="blue" then
									tile_map[index(x, y, "terrain")] = "Wwr" --Medium Coastal Reef
								elseif water_type=="turquoise" then
									tile_map[index(x, y, "terrain")] = "Wwrt" --Tropical Coastal Reef
								end
							else
								if water_type=="grey" then
									tile_map[index(x, y, "terrain")] = "Wwg" --Gray shallow water
								elseif water_type=="blue" then
									tile_map[index(x, y, "terrain")] = "Ww" --Medium shallow water
								elseif water_type=="turquoise" then
									tile_map[index(x, y, "terrain")] = "Wwt" --Tropical shallow water
								end
							end
						else
							tile_map[index(x, y, "terrain")] = "Ai" --Ice
						end
					else
						if tile_map[index(x, y, "temperature")]>ford_freeze_point then
							tile_map[index(x, y, "terrain")] = "Wwf" --Ford
						else
							tile_map[index(x, y, "terrain")] = "Ai" --Ice
						end
					end
				end
			end
		end
    end

	--Mountain tiles
	for x = 0, map_width+1 do
        for y = 0, map_height+1 do
			if tile_map[index(x, y, "height")] and tile_map[index(x, y, "terrain")]=="" then
				steepness=tile_map[index(x, y, "steepness")]
				moisture=tile_map[index(x, y, "soil_moisture")]
				temp=tile_map[index(x, y, "temperature")]
				if steepness>level_steepness_hills_min then
					if steepness>level_steepness_impassable_mountains_min  then
						if math.random()>0.5 then
							tile_map[index(x, y, "overlay")] = "Xm" --Impassable mountains
						end
						if desert_mountains_chosen then
							tile_map[index(x, y, "terrain")] = "Mdd" --Desert mountain
						else
							if temp<0 then
								tile_map[index(x, y, "terrain")] = "Ms" --Snowy mountain
							elseif moisture<level_moisture_semi_dry_grass_max then
								tile_map[index(x, y, "terrain")] = "Md" --Dry mountain
							else
								tile_map[index(x, y, "terrain")] = "Mm" --Regular mountain
							end
						end
					elseif steepness>level_steepness_mountains_min then
						if desert_mountains_chosen then
							tile_map[index(x, y, "terrain")] = "Mdd" --Desert mountain
						else
							if temp<0 then
								tile_map[index(x, y, "terrain")] = "Ms" --Snowy mountain
							elseif moisture<level_moisture_semi_dry_grass_max then
								tile_map[index(x, y, "terrain")] = "Md" --Dry mountain
							else
								tile_map[index(x, y, "terrain")] = "Mm" --Regular mountain
							end
						end
					else
						if temp<0 then
							tile_map[index(x, y, "terrain")] = "Ha" --Snowy hills
						elseif moisture<level_moisture_semi_dry_grass_max then
							if moisture<level_moisture_desert_max then
								tile_map[index(x, y, "terrain")] = "Hd" --Dunes
							else
								tile_map[index(x, y, "terrain")] = "Hhd" --Dry hills
							end
						else
							tile_map[index(x, y, "terrain")] = "Hh" --Regular hills
						end
					end
				end
			end
		end
    end

	local volcano_disabled_chance = 0.8
	local volcano_frequency = 2.5
	local volcano_amount_randomness = 1

	--Volcano
	if math.random() > volcano_disabled_chance then
		local candidates = {}
		local adjacent_locations = {}
		local volcanic_center = {x=math.random(0,map_width+1),y=math.random(0,map_height+1)}
		local volcano_goal = randomize_whole_number(volcano_frequency*map_area_scale,volcano_amount_randomness)
		for x = 0, map_width+1 do
			adjacent_locations[x] = {}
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
			if adjacent_locations[l.x][l.y] == nil then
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
						adjacent_locations[l.x][l.y] = true
					end
				end
			end
			if c == volcano_goal then break end
		end
	end

	--Swamps and other low water tiles
	for x = 0, map_width+1 do
        for y = 0, map_height+1 do
			if tile_map[index(x, y, "terrain")]=="" then
				water_height=tile_map[index(x, y, "water_height")]
				height=tile_map[index(x, y, "height")]
				if tile_map[index(x, y, "temperature")]>0 then
					if height>(level_sea_surface+swamp_sea_height_dif) then
						if water_height>level_water_mud_min then
							if water_height>level_water_reed_min then
								tile_map[index(x, y, "terrain")] = "Ss" --Reeds
							else
								tile_map[index(x, y, "terrain")] = "Sm" --Mud
							end
						elseif water_height>level_water_dark_dirt_min then
							tile_map[index(x, y, "terrain")] = "Rb" --Dark dirt
						elseif water_height>level_water_regular_dirt_min then
							tile_map[index(x, y, "terrain")] = "Re" --Regular dirt
						end
					elseif water_height>level_water_reed_min then
						tile_map[index(x, y, "terrain")] = "Wwf" --Ford close to sea
					end
				elseif water_height>level_water_reed_min then
					tile_map[index(x, y, "terrain")] = "Ai" --Ice if frozen
				end
			end
		end
    end

	--Dry flat land
	for x = 0, map_width+1 do
        for y = 0, map_height+1 do
			if tile_map[index(x, y, "terrain")]=="" then
				local tags=tile_tags(x,y)
				moisture=tile_map[index(x, y, "soil_moisture")]
				if tile_map[index(x, y, "steepness")]<level_steepness_hills_min and tile_map[index(x, y, "temperature")]>0 then
					if moisture<level_moisture_desert_max then
						tile_map[index(x, y, "terrain")] = "Dd" --Desert
					elseif moisture<level_moisture_dry_dirt_max  then
						tile_map[index(x, y, "terrain")] = "Rd" --Dry dirt
					elseif moisture<level_moisture_dry_grass_max then
						tile_map[index(x, y, "terrain")] = "Gd" --Dry grass
					elseif moisture<level_moisture_semi_dry_grass_max then
						if tags.forest and tile_map[index(x, y, "overlay")]~="Fp" then
							tile_map[index(x, y, "terrain")] = "Gll" --Leaf Litter
						else
							tile_map[index(x, y, "terrain")] = "Gs" --Semi-dry grass
						end
					end
				end
			end
		end
    end

	--Flattland tiles
	for x = 0, map_width+1 do
        for y = 0, map_height+1 do
			if tile_map[index(x, y, "terrain")]=="" then
				local tags=tile_tags(x,y)
				if tile_map[index(x, y, "temperature")]<0 then
					tile_map[index(x, y, "terrain")] = "Aa" --Snow
				else
					if tags.forest and tile_map[index(x, y, "overlay")]~="Fp" then
						tile_map[index(x, y, "terrain")] = "Gll" --Leaf Litter
					else
						tile_map[index(x, y, "terrain")] = "Gg" --Grass
					end
				end
			end
		end
    end

	--Update tags
	for x = 0, map_width+1 do
        for y = 0, map_height+1 do
			update_tile_tags(x,y)
		end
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
		for x = 0, map_width+1 do
			for y = 0, map_height+1 do
				water_height=tile_map[index(x, y, "water_height")]
				if water_height>deepest_water_found then
					deepest_water_found=water_height
				end
				if tile_map[index(x, y, "overlay")]=="" and water_height>level_water_ford_min and water_height<(level_water_shallow_min+((level_water_deep_min-level_water_shallow_min)*0.5)) and (tile_map[index(x, y, "height")]+water_height)>(level_sea_surface+30) and tile_map[index(x, y, "temperature")]>0 then
					table.insert(candidate_list, { x = x, y = y, value=tile_map[index(x, y, "water_flow")]})
				end
			end
		end
		lilies_goal=math.floor(water_lilies_factor*#candidate_list*0.5)
		unplaced_count=lilies_goal
		buffer_count=math.floor((#candidate_list-lilies_goal)*0.6) --cuts away the 40% of worst canidates
		table.sort(candidate_list, function(a, b) return a.value < b.value end)
		for i,candidate in pairs(candidate_list) do
			if buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif unplaced_count>0 then
				unplaced_count=unplaced_count-1
				if math.random()<water_lilies_blooming_percentage and tile_map[index(candidate.x, candidate.y, "temperature")]>3 then
					tile_map[index(candidate.x, candidate.y, "overlay")]="Ewf" --blooming(flowering) water lilies
					tile_map[index(candidate.x, candidate.y, "item")] = "minor"
				else
					tile_map[index(candidate.x, candidate.y, "overlay")]="Ewl" --water lilies
					tile_map[index(candidate.x, candidate.y, "item")] = "minor"
				end
				update_tile_tags(candidate.x,candidate.y)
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
				tile_map[index(candidate.x, candidate.y, "item")] = "minor"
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
				if math.random()<0.05 then
					tile_map[index(candidate.x, candidate.y, "overlay")]="Tf" --Mushroom Grove  5%
				else
					tile_map[index(candidate.x, candidate.y, "overlay")]="Em" --Small Mushrooms 95%
					tile_map[index(candidate.x, candidate.y, "item")] = "minor"
				end
				update_tile_tags(candidate.x,candidate.y)
			else
				break
			end
		end
	end

	do--Seashells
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
	for x = 0, map_width + 1 do
		value_map[x]={}
		for y = 0, map_height + 1 do
			local tags=tile_tags(x,y)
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
			value_map[x][y]=value
		end
	end

	--Get start loc in middle of Map
	start_loc={x=0,y=math.floor((map_height+1)/2)}
	end_loc={x=map_width+1,y=math.floor((map_height+1)/2)}

	--Get initial value sums
	for x = 0, map_width + 1 do
		for y = 0, map_height + 1 do
			if y<start_loc.y then
				side_1_value_sum=side_1_value_sum+value_map[x][y]
			elseif  y>start_loc.y then
				side_2_value_sum=side_2_value_sum+value_map[x][y]
			end
		end
	end

	--Iterate over map by drawing lines and comparing
	local step=1
	new_line=hex_line(start_loc,end_loc)
	old_line=new_line
	for i=1,(map_height+2)+(map_width+2) do

		do --set the stage of the iteration
			if step==1 and end_loc.x==(map_width+1) and end_loc.y==(map_height+1) then
				step=2
			elseif step==2 and end_loc.x==0 and end_loc.y==(map_height+1) then
				step=3
			end

			--set next line start/end
			if step==1 then
				start_loc={x=start_loc.x,y=math.max(0,start_loc.y-1)}
				end_loc={x=end_loc.x,y=math.min((map_height+1),end_loc.y+1)}
			elseif step==2 then
				start_loc={x=math.min((map_width+1),start_loc.x+1),y=start_loc.y}
				end_loc={x=math.max(0,end_loc.x-1),y=end_loc.y}
			elseif step==3 then
				start_loc={x=start_loc.x,y=math.min((map_height+1),start_loc.y+1)}
				end_loc={x=end_loc.x,y=math.max(0,end_loc.y-1)}
			end
		end

		new_line=hex_line(start_loc,end_loc)

		do --Add/remove values from side_1_value_sum/side_2_value_sum
			local found=false

			--new tiles on line and values to remove from value_sum
			for j,tile_1 in ipairs(new_line) do
				found=false
				for k,tile_2 in ipairs(old_line) do
					if tile_1.x==tile_2.x and tile_1.y==tile_2.y then
						found=true
						break
					end
				end
				if not found then
					if j<=#new_line/2 then --Half way point should coninside with centre of map
						side_1_value_sum=side_1_value_sum-value_map[tile_1.x][tile_1.y]
					else
						side_2_value_sum=side_2_value_sum-value_map[tile_1.x][tile_1.y]
					end
				end
			end

			--tiles leaving line and values to re-add to value_sum
			for j,tile_1 in ipairs(old_line) do
				found=false
				for k,tile_2 in ipairs(new_line) do
					if tile_1.x==tile_2.x and tile_1.y==tile_2.y then
						found=true
						break
					end
				end
				if not found then
					if j>#old_line/2 then --Half way point should coninside with center of map
						side_1_value_sum=side_1_value_sum+value_map[tile_1.x][tile_1.y]
					else
						side_2_value_sum=side_2_value_sum+value_map[tile_1.x][tile_1.y]
					end
				end
			end
		end

		--compare values, pick the one with the highest low sum (the most even one)
		local val=math.min(side_1_value_sum,side_2_value_sum)
		if val>highest_lowsum_found_sum then
			highest_lowsum_found_sum=val
			highest_lowsum_found_loc={{x=start_loc.x,y=start_loc.y},{x=end_loc.x,y=end_loc.y}}
		end

		--Update values for next round
		old_line=new_line
	end

	map_split_data=highest_lowsum_found_loc
end

local function create_camps_and_move_players()
	--Finds good camp locations, creates a camp, teleports player/ai units to that camp

	--Vars
	manmade_stage=true --global var to trigge the manmade tag for future changes
	local best_locations_map={}
	local team_1_candidates={}
	local team_2_candidates={}
	for x = 0, map_width + 1 do
		best_locations_map[x]={}
		for y = 0, map_height + 1 do
			best_locations_map[x][y]=0
		end
	end

	do--Nuke values near the slit/middle of the map so that we dont get hostile players near each other
		local line=hex_line(map_split_data[1],map_split_data[2])
		for i,tile in ipairs(line) do
			best_locations_map[tile.x][tile.y]=-9999
		end
		smooth_map(best_locations_map, 5+math.floor(map_side_scale*15))
	end

	do--Populate best_locations_map, the value is how good the terrain is for base building
		for x = 0, map_width + 1 do
			for y = 0, map_height + 1 do
				if is_on_map({x=x,y=y}, true) then
					tags=tile_tags(x,y)
					if tile_map[index(x, y, "temperature")]>0 then
						if tile_map[index(x, y, "steepness")]<level_steepness_hills_min and tile_map[index(x, y, "water_height")]<level_water_mud_min then
							if tags.forest then
								best_locations_map[x][y]=best_locations_map[x][y]+10 --flat no trees
							else
								best_locations_map[x][y]=best_locations_map[x][y]+8 --flat trees
							end
						elseif tile_map[index(x, y, "steepness")]<level_steepness_mountains_min and tile_map[index(x, y, "water_height")]<level_water_ford_min then
							if not tags.forest then
								best_locations_map[x][y]=best_locations_map[x][y]+6 --uneven no trees
							else
								best_locations_map[x][y]=best_locations_map[x][y]+4 --uneven trees
							end
						end
					elseif tile_map[index(x, y, "steepness")]<level_steepness_hills_min and tile_map[index(x, y, "water_height")]<level_water_reed_min and not tags.forest then
						best_locations_map[x][y]=best_locations_map[x][y]+2 -- frozen flat terrain
					elseif tile_map[index(x, y, "steepness")]<level_steepness_mountains_min and tile_map[index(x, y, "water_height")]<level_water_ford_min then
						best_locations_map[x][y]=best_locations_map[x][y]+1 -- frozen rough terrain
					end
				end
			end
		end
		smooth_map(best_locations_map, 2)
	end

	do --fill team camp candidates by drawing lines iterated from the map split data
		local x_start,y_start=map_split_data[1].x,map_split_data[1].y
		local x_end,y_end=map_split_data[2].x,map_split_data[2].y
		local line={}
		local move_x,move_y=0,0
		local found_more=false
		if (x_start==0 and x_end==map_width+1) or (x_start==map_width+1 and x_end==0)  then
			move_y=1
		else
			move_x=1
		end

		--fill team_1_candidates
		while true do
			found_more=false
			x_start=x_start+move_x
			y_start=y_start+move_y
			x_end=x_end+move_x
			y_end=y_end+move_y
			line=hex_line({x=x_start,y=y_start},{x=x_end,y=y_end})
			for i,tile in ipairs(line) do
				if is_on_map(tile, true) then
					table.insert(team_1_candidates, {x=tile.x, y=tile.y , value=best_locations_map[tile.x][tile.y]})
					found_more=true
				end
			end
			if not found_more then
				break
			end
		end

		--fill team_2_candidates
		x_start,y_start=map_split_data[1].x,map_split_data[1].y
		x_end,y_end=map_split_data[2].x,map_split_data[2].y
		while true do
			found_more=false
			x_start=x_start-move_x
			y_start=y_start-move_y
			x_end=x_end-move_x
			y_end=y_end-move_y
			line=hex_line({x=x_start,y=y_start},{x=x_end,y=y_end})
			for i,tile in ipairs(line) do
				if is_on_map(tile, true) then
					table.insert(team_2_candidates, {x=tile.x, y=tile.y , value=best_locations_map[tile.x][tile.y]})
					found_more=true
				end
			end
			if not found_more then
				break
			end
		end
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

	local function generate_keep(loc,size,damaged)
		damaged = damaged or 0.1 --add more logic, as some keep types should be more damaged and some keeps should be ruined too
		local start = loc
		local d,water,steepness,moisture,forest,snow
		local keep_type --"Orcish","Human","Sunken_Human","Elven","Dwarven","Dwarven_Underground","Encampment","Aquatic_Encampment","Aquatic_Castle","Desert","Troll"
		local Orcish,Human,Sunken_Human,Elven,Dwarven,Dwarven_Underground,Encampment,Aquatic_Encampment,Aquatic_Castle,Desert,Troll = 0,0,0,0,0,0,0,0,0,0,0
		local max_dist = 3
		set_tile_tag(loc.x,loc.y,"keep",true)
		for i,l in ipairs(get_ring(loc,0,max_dist)) do
			d = (max_dist + 1 -hex_distance(loc,l))
			water = tile_map[index(l.x, l.y, "water_height")]
			steepness = tile_map[index(l.x, l.y, "steepness")]
			moisture = tile_map[index(l.x, l.y, "soil_moisture")]
			forest = tile_map[index(l.x, l.y, "overlay")] and tile_tag_has_any(l.x, l.y, "forest") or ""
			snow = tile_map[index(l.x, l.y, "temperature")] < 0

			Orcish = Orcish + d * (2 * bool_to_int(forest ~= "") + 2 * bool_to_int(steepness >= level_steepness_hills_min and steepness < level_steepness_mountains_min))
			Human = Human + d * (bool_to_int(steepness < level_steepness_hills_min and moisture > level_moisture_dry_grass_max))
			Sunken_Human = Sunken_Human + d * ( 3 * bool_to_int(water >= level_water_mud_min and water < level_water_shallow_min))
			Elven = Elven + d * (2.5 * bool_to_int(forest ~= ""))
			Dwarven = Dwarven + d * (3 * bool_to_int(steepness >= level_steepness_mountains_min) + 6 * bool_to_int(steepness >= level_steepness_impassable_mountains_min))
			Dwarven_Underground = 0
			Encampment = Encampment + d * (bool_to_int(steepness < level_steepness_hills_min and moisture <= level_moisture_dry_grass_max))
			Aquatic_Encampment = Aquatic_Encampment + d * (3 * bool_to_int(water >= level_water_ford_min and water < level_water_deep_min))
			Aquatic_Castle = Aquatic_Castle + d * (3 * bool_to_int(water >= level_water_deep_min))
			Desert = Desert + d * (bool_to_int(moisture < level_moisture_desert_max and not snow))
			Troll = Troll + d * (3 * bool_to_int(steepness >= level_steepness_hills_min and steepness < level_steepness_mountains_min))
		end
		local keep_type = table_with_greatest_value({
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
		local function get_castle_tile(keep_type, keep, loc, damaged_keep_chance)
			local snow = tile_map[index(loc.x, loc.y, "temperature")] < 0
			local damaged = math.random() < damaged_keep_chance
			local rand = math.random()
			local water_level = tile_map[index(loc.x, loc.y, "water_height")]
			local water = water_level >= level_water_ford_min
			local swamp = (water_level >= level_water_mud_min) and not water
			local result = "Ce"  -- Default value, just to be sure

			if keep_type == "Human" or keep_type == "Sunken_Human" then
				if keep then
					if snow then
						result = "Kha"
					elseif water then
						result = "Khw"
					elseif swamp then
						result = "Khs"
					elseif damaged then
						result = "Khr"
					else
						result = "Kh"
					end
				else
					if snow then
						result = "Cha"
					elseif water then
						result = "Chw"
					elseif swamp then
						result = "Chs"
					elseif damaged then
						result = "Chr"
					else
						result = "Ch"
					end
				end
			elseif keep_type == "Orcish" then
				if keep then
					if snow then
						result = "Koa"
					else
						result = "Ko"
					end
				else
					if snow then
						result = "Coa"
					else
						result = "Co"
					end
				end
			elseif keep_type == "Elven" then
				if keep then
					if snow then
						result = "Kva"
					elseif damaged then
						result = "Kvr"
					else
						result = "Kv"
					end
				else
					if snow then
						result = "Cva"
					elseif damaged then
						result = "Cvr"
					else
						result = "Cv"
					end
				end
			elseif keep_type == "Dwarven" then
				if keep then
					if snow then
						result = "Kfa"
					elseif damaged then
						result = "Kfr"
					else
						result = "Kf"
					end
				else
					if snow then
						result = "Cfa"
					elseif damaged then
						result = "Cfr"
					else
						result = "Cf"
					end
				end
			elseif keep_type == "Dwarven_Underground" then
				if keep then
					result = "Kud"
				else
					result = "Cud"
				end
			elseif keep_type == "Encampment" then
				if keep then
					if snow then
						result = "Kea"
					elseif damaged then
						result = "Ker"
					elseif rand < 0.2 then
						result = "Ket"
					else
						result = "Ke"
					end
				else
					if snow then
						result = "Cea"
					elseif damaged then
						result = "Cer"
					else
						result = "Ce"
					end
				end
			elseif keep_type == "Aquatic_Encampment" then
				if keep then
					result = "Kme"
				else
					result = "Cme"
				end
			elseif keep_type == "Aquatic_Castle" then
				if keep then
					result = "Km"
				else
					result = "Cm"
				end
			elseif keep_type == "Desert" then
				if keep then
					if damaged then
						result = "Kdr"
					else
						result = "Kd"
					end
				else
					if snow then
						result = "Cdr"
					else
						result = "Cd"
					end
				end
			elseif keep_type == "Troll" then
				if keep then
					result = "Kte"
				else
					result = "Cte"
				end
			end

			return result
		end

		local keep = {}
		local t = get_castle_tile(keep_type,true,loc,damaged)
		tile_map[index(loc.x, loc.y, "terrain")] = t
		table.insert(keep,loc)
		update_tile_tags(loc.x,loc.y)
		wesnoth.wml_actions.terrain({x = loc.x, y = loc.y, terrain = t}) --for debugging
		local candidates = {}

		local forest_factor = 2
		local hill_factor = 5
		local swamp_factor = 20
		local shallow_water_factor = 40
		local deep_water_factor = 1000
		if keep_type == "Sunken_Human" then
			swamp_factor = 0
			shallow_water_factor = 0
		elseif keep_type == "Encampment" and damaged >= 0.6 then
			swamp_factor = 0
			shallow_water_factor = 10
		elseif keep_type == "Aquatic_Encampment" then
			swamp_factor = -10
			shallow_water_factor = -20
			deep_water_factor = -5
		elseif keep_type == "Aquatic_Castle" then
			swamp_factor = -5
			shallow_water_factor = -10
			deep_water_factor = -20
		elseif keep_type == "Dwarven" or keep_type == "Dwarven_Underground" or keep_type == "Troll" then
			hill_factor = 0
		elseif keep_type == "Elven" then
			forest_factor = 0
		end
		local castle = {}
		for i = 0,size do
			if #candidates > 0 or i == 0 then
				if i > 0 then
					table.sort(candidates,function(a, b) return a.value > b.value end)
					loc = table.remove(candidates)
					table.insert(castle,loc)
					t = get_castle_tile(keep_type,false,loc,damaged)
					tile_map[index(loc.x, loc.y, "terrain")] = t
					update_tile_tags(loc.x,loc.y)
					wesnoth.wml_actions.terrain({x = loc.x, y = loc.y, terrain = t}) --for debugging
				end
				for i2,l in pairs(get_ring(loc, 1, 1)) do
					if is_on_map(l, true) and not tile_tag_has_any(l.x, l.y, "keep") then
						local water = tile_map[index(l.x, l.y, "water_height")]
						local steepness = tile_map[index(l.x, l.y, "steepness")]
						local value = (5*math.random()																			--Randomness
						+ forest_factor * bool_to_int(tile_tag_has_any(l.x, l.y, "forest"))															--Forest
						+ swamp_factor * bool_to_int(water >= level_water_mud_min and water < level_water_ford_min)				--Swamp
						+ shallow_water_factor * bool_to_int(water >= level_water_ford_min and water < level_water_deep_min) 	--Shallow water
						+ deep_water_factor * bool_to_int(water >= level_water_deep_min)										--Deep Water
						+ hill_factor * bool_to_int(steepness >= level_steepness_hills_min and steepness < level_steepness_mountains_min)	--Hills
						+ 100 * bool_to_int(steepness >= level_steepness_mountains_min))										--Mountains
						local distance = 1 * hex_distance(l,start)
						if value >= 0 then
							value = value * distance
						else
							value = value / distance
						end
						table.insert(candidates,{x=l.x,y=l.y,value=value})
						set_tile_tag(l.x,l.y,"keep",true)
					end
				end
			end
		end


		--keep there from previous generation
		local trees = 0				--ON-OFF
		local lilies = 0			--ON-OFF
		local desert_plants = 0		--ON-OFF

		--one per castle
		local big_tree = 0			--ON-OFF
		local dead_tree = 0			--ON-OFF
		local oasis = 0				--ON-OFF

		--outside castle
		local cut_trees = 0			--ON-OFF
		local wheat_farm = 0		--ON-OFF
		local mushroom_farm = 0		--ON-OFF
		local kelp_farm = 0			--ON-OFF
		local bridges = 0			--ON-OFF

		--fires (outside and inside)
		local fire = 0				--ON-OFF
		local campfire = 0 			--ON-OFF 0 means allways brazier
		local burning = 0			--CHANCE

		--inside castle
		local torches = 0			--ON-OFF
		local rubble_chance = 0		--ON-OFF
		local rubble = 0			--CHANCE
		local mushroom = 0			--CHANCE
		local kelp = 0				--CHANCE
		local seashells = 0			--CHANCE
		local stones = 0 			--CHANCE
		local small_mushrooms = 0	--CHANCE
		local flowers = 0			--CHANCE

		if keep_type == "Human" then
			std_print("human keep")
			--events
			dead_tree = 0.2
			cut_trees = 0.9
			wheat_farm = 0.7
			bridges = 0.9
			--fires
			fire = 0.3
			campfire = 0
			burning = 0.9
		elseif keep_type == "Sunken_Human" then
			std_print("sunken human keep")
			--events
			trees = 0.8
			lilies = 0.9
			cut_trees = 0.05
			bridges = 0.4
			--fires
			fire = 0.1
			campfire = 0
			burning = 0
		elseif keep_type == "Orcish" then
			--events
			cut_trees = 0.5
			bridges = 0.6
			--fires
			fire = 0.5
			campfire = 0.7
			burning = 0.6
		elseif keep_type == "Elven" then
			--events
			trees = 0.5
			big_tree = 0.3
			dead_tree = 0.05
			cut_trees = 0.1
			wheat_farm = 0.1
			bridges = 0.8
			--fires
			fire = 0.3
			campfire = 0
			burning = 0.9
		elseif keep_type == "Dwarven" then
			--events
			dead_tree = 0.4
			cut_trees = 0.95
			bridges = 0.7
			--fires
			fire = 0.5
			campfire = 0
			burning = 0.5
		elseif keep_type == "Dwarven_Underground" then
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
			--fires
			fire = 0
			campfire = 0
			burning = 0
		elseif keep_type == "Encampment" then
			--events
			trees = 0.5
			cut_trees = 0.5
			wheat_farm = 0.5
			bridges = 0.3
			--fires
			fire = 0.8
			campfire = 0.7
			burning = 0.3
		elseif keep_type == "Aquatic_Encampment" then
			--events
			lilies = 0.9
			cut_trees = 1
			kelp_farm = 0.4
		elseif keep_type == "Aquatic_Castle" then
			--events
			lilies = 0.5
			cut_trees = 1
			kelp_farm = 0.8
		elseif keep_type == "Desert" then
			--events
			trees = 0.5
			desert_plants = 0.85
			oasis = 0.4
			cut_trees = 0.5
			wheat_farm = 0.1
			bridges = 0.9
			--fires
			fire = 0.7
			campfire = 0.5
			burning = 0.9
		elseif keep_type == "Troll" then
			--events
			trees = 0.3
			cut_trees = 0.3
			mushroom_farm = 0.7
			--fires
			fire = 0.5
			campfire = 0.9
			burning = 0.2
		end
		--keep there from previous generation
		trees = trees > math.random()
		lilies = lilies > math.random()
		desert_plants = desert_plants > math.random()

		--one per castle
		big_tree = big_tree > math.random()
		dead_tree = dead_tree > math.random()
		oasis = oasis > math.random()

		--outside castle
		cut_trees = cut_trees > math.random()
		wheat_farm = wheat_farm > math.random()
		mushroom_farm = mushroom_farm > math.random()
		kelp_farm = kelp_farm > math.random()
		bridges = bridges > math.random()

		--fires (outside and inside)
		fire = fire > math.random()
		campfire = campfire > math.random()

		local o,x,y
		local free_tiles = {}

		--TODO clear keeps too
		for i,l in pairs(castle) do
			x,y = l.x,l.y
			o = tile_map[index(x, y, "overlay")]
			if not ((trees and tile_tag_has_any(l.x, l.y, "forest")) or (lilies and (o == "Ewl" or o == "Ewf") ) or (desert_plants and (o == "Edp" or o == "Edpp"))) then
				tile_map[index(x, y, "overlay")] = ""
				set_tile_tag(x,y,"forest",false)
				table.insert(free_tiles,l)
			end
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
		local l
		if big_tree and #free_tiles ~= 0 then
			l = remove_random_index(free_tiles)
			if tile_map[index(l.x, l.y, "temperature")] > -1 then
				tile_map[index(l.x, l.y, "overlay")] = "Fet"
			else
				tile_map[index(l.x, l.y, "overlay")] = "Feta"
			end
			set_tile_tag(l.x,l.y,"forest",true)
			set_tile_tag(l.x,l.y,"overlay",true)
			set_tile_tag(l.x,l.y,"manmade",true)
		end
		if dead_tree and #free_tiles ~= 0 then
			l = remove_random_index(free_tiles)
			if math.random() > 0.8 then
				tile_map[index(l.x, l.y, "overlay")] = "Fetd"
			else
				tile_map[index(l.x, l.y, "overlay")] = "Feth"
			end
			set_tile_tag(l.x,l.y,"forest",true)
			set_tile_tag(l.x,l.y,"overlay",true)
			set_tile_tag(l.x,l.y,"manmade",true)
		end
		if oasis and #free_tiles ~= 0 then
			l = remove_random_index(free_tiles)
			tile_map[index(l.x, l.y, "overlay")] = "Do"
			set_tile_tag(l.x,l.y,"overlay",true)
			set_tile_tag(l.x,l.y,"manmade",true)
		end
		local function is_flat(x,y)
			local tags=tile_tags(x,y)
			return not tags.manmade and tile_map[index(x, y, "overlay")] == "" and  not tags.forest and tile_map[index(x, y, "steepness")] < level_steepness_hills_min and tile_map[index(x, y, "water_height")] < level_water_reed_min and tile_map[index(x, y, "temperature")] > 0
		end
		local function is_flat_or_hill(x,y)
			local tags=tile_tags(x,y)
			return not tags.manmade and tile_map[index(x, y, "overlay")] == "" and  not tags.forest and tile_map[index(x, y, "steepness")] < level_steepness_mountains_min and tile_map[index(x, y, "water_height")] < level_water_reed_min and tile_map[index(x, y, "temperature")] > 0
		end
		local function is_water(x,y)
			local tags=tile_tags(x,y)
			return not tags.manmade and tile_map[index(x, y, "overlay")] == "" and tile_map[index(x, y, "water_height")] >= level_water_ford_min and tile_map[index(x, y, "temperature")] > 0
		end
		local function is_swamp(x,y)
			local tags=tile_tags(x,y)
			return not tags.manmade and tile_map[index(x, y, "overlay")] == "" and tile_map[index(x, y, "water_height")] >= level_water_mud_min and tile_map[index(x, y, "water_height")] < level_water_ford_min and tile_map[index(x, y, "temperature")] > 0
		end

		--TODO cut trees

		local c = 0
		if wheat_farm then
			local max_c = math.random(1,3)
			local tiles
			if math.random() < 0.5 then
				tiles = shuffle_array(castle)
			else
				tiles = shuffle_array(keep)
			end
			for i,loc in pairs(tiles) do
				if c >= max_c then break end
				for i,l in pairs(shuffle_array(get_ring(loc, 1, 1))) do
					x,y = l.x,l.y
					if is_flat(x,y) then
						update_tile_tags(x,y)
						tile_map[index(x, y, "overlay")] = "Gvs"	--Farmland
						if math.random() < 0.7 then
							set_tile_tag(x,y,"grass_dirt",true)
							tile_map[index(x, y, "terrain")] = "Gll"	--Leaf Litter
						else
							set_tile_tag(x,y,"grass_dirt",true)
							tile_map[index(x, y, "terrain")] = "Rb"	--Dark Dirt
						end
						for i,l2 in pairs(get_ring(loc, 1, 1)) do
							x,y = l2.x,l2.y
							if math.random() < 0.7 and is_flat(x,y) then
								update_tile_tags(x,y)
								tile_map[index(x, y, "overlay")] = "Gvs"	--Farmland
								if math.random() < 0.8 then
									set_tile_tag(x,y,"grass_dirt",true)
									tile_map[index(x, y, "terrain")] = "Gll"	--Leaf Litter
								else
									set_tile_tag(x,y,"grass_dirt",true)
									tile_map[index(x, y, "terrain")] = "Rb"	--Dark Dirt
								end
							end
						end
						c = c + 1
						break --does iterate around different tile instead
					end
				end
			end
		end
		if mushroom_farm then
			c = 0
			local max_c = math.random(1,4)
			local tiles
			if math.random() < 0.8 then
				tiles = shuffle_array(castle)
			else
				tiles = shuffle_array(keep)
			end
			for i,loc in pairs(tiles) do
				if c >= max_c then break end
				for i,l in pairs(shuffle_array(get_ring(loc, 1, 1))) do
					x,y = l.x,l.y
					if is_flat_or_hill(x,y) then
						if math.random() < 0.6 then
							tile_map[index(x, y, "overlay")] = "Emf"	--Mushroom farm
						else
							tile_map[index(x, y, "overlay")] = "Tf"	--Big Mushrooms
						end
						if tile_map[index(x, y, "steepness")] < level_steepness_hills_min then
							local r = math.random()
							if r < 0.4 then
								tile_map[index(x, y, "terrain")] = "Rb"	--Dark Dirt
							elseif r < 0.7 then
								tile_map[index(x, y, "terrain")] = "Gll"	--Leaf Litter
							else
								tile_map[index(x, y, "terrain")] = "Uue"	--Earthy Cave
							end
						end
						update_tile_tags(x,y)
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
				tiles = shuffle_array(castle)
			else
				tiles = shuffle_array(keep)
			end
			for i,loc in pairs(tiles) do
				if c >= max_c then break end
				for i,l in pairs(shuffle_array(get_ring(loc, 1, 1))) do
					x,y = l.x,l.y
					if is_water(x,y) then
						tile_map[index(x, y, "overlay")] = "Wkf"	--Kelp
						set_tile_tag(x,y,"overlay",true)
						set_tile_tag(x,y,"manmade",true)
						for i,l2 in pairs(get_ring(loc, 1, 1)) do
							x,y = l2.x,l2.y
							if math.random() < 0.5 and is_water(x,y) then
								tile_map[index(x, y, "overlay")] = "Wkf"	--Kelp
								set_tile_tag(x,y,"overlay",true)
								set_tile_tag(x,y,"manmade",true)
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
				tiles = shuffle_array(castle)
			else
				tiles = shuffle_array(keep)
			end
			for i,loc in pairs(tiles) do
				if c >= max_c then break end
				for i,l in pairs(shuffle_array(get_ring(loc, 1, 1))) do
					x,y = l.x,l.y
					if is_water(x,y) or math.random() < 0.1 and is_swamp(x,y) then
						d = wesnoth.map.get_relative_dir(l, loc)
						local bridge = "Bw" --Wooden Bridge
						if d=="n" or d=="s" then
							bridge = bridge .. "|"
						elseif d=="sw" or d=="ne" then
							bridge = bridge .. "/"
						else
							bridge = bridge .. "\\"
						end
						if math.random() < damaged then
							bridge = bridge .. "r" --Damaged bridge
						end
						tile_map[index(x, y, "overlay")] = bridge
						set_tile_tag(x,y,"bridge",true)
						set_tile_tag(x,y,"forest",false)
						set_tile_tag(x,y,"overlay",true)
						set_tile_tag(x,y,"manmade",true)
						c = c + 1
						break --does iterate around different tile instead
					end
				end
			end
		end

		if fire then
			c = 0
			local max_c = 1
			if not campfire then
				max_c = math.random(1,2)
			end
			local tiles
			if math.random() < 0.85 then
				tiles = shuffle_array(castle)
			else
				tiles = shuffle_array(keep)
			end
			for i,loc in pairs(tiles) do
				if c >= max_c then break end
				for i,l in pairs(shuffle_array(get_ring(loc, 1, 1))) do
					x,y = l.x,l.y
					local tags=tile_tags(x,y)
					if tile_map[index(x, y, "item")] == "" and tile_map[index(x, y, "overlay")] == "" and tags.keep and tile_map[index(x, y, "water_height")] < level_water_mud_min and tile_map[index(x, y, "steepness")] < level_steepness_mountains_min then
						c = c + 1
						set_tile_tag(x,y,"manmade",true)
						if campfire then
							if burning > math.random() then
								tile_map[index(x, y, "overlay")] = "Ecf"
								set_tile_tag(x,y,"overlay",true)
							else
								std_print("campfire: ",x,y)
								tile_map[index(x, y, "item")] = "scenery/campfire_remains.png"
								set_tile_tag(x,y,"item",true)
							end
						else
							if burning > math.random() then
								tile_map[index(x, y, "overlay")] = "Ebn"
								set_tile_tag(x,y,"overlay",true)
							else
								tile_map[index(x, y, "overlay")] = "Eb"
								set_tile_tag(x,y,"overlay",true)
							end
							if c < max_c then
								--TODO PLACE ONLY IN THE SAME LEVEL(all braziers either iside or outside of castle)... not big issue tho
							end
						end
						break --does iterate around different tile instead
					end
				end
			end
		end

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

	local function reduce_candidate_values_near(loc,candidate_list)
		--We dont want team members to be too near each other, but we do want some closeness

		local distance=0
		for i,candidate in pairs(candidate_list) do
			distance=hex_distance(loc, candidate)
			if distance<8*map_side_scale then --Very close, stay away!
				candidate_list[i].value=candidate_list[i].value-(100-(distance/map_side_scale)*10)
			elseif distance<16*map_side_scale then --Somewhat too close
				candidate_list[i].value=candidate_list[i].value-(3-(distance/map_side_scale)/8)
			else --Come a bit closer please
				candidate_list[i].value=candidate_list[i].value+2/(distance/map_side_scale)
			end
		end
		return candidate_list
	end

	do --pick locations for bases
		for i=1,#team_1_data do
			table.sort(team_1_candidates, function(a, b) return a.value>b.value end)
			generate_keep(team_1_candidates[1],6)
			team_1_data[i]["camp_location"]={x=team_1_candidates[1].x,y=team_1_candidates[1].y}
			reduce_candidate_values_near(team_1_candidates[1],team_1_candidates)
		end

		for i=1,#team_2_data do
			table.sort(team_2_candidates, function(a, b) return a.value>b.value end)
			generate_keep(team_2_candidates[1],6)
			team_2_data[i]["camp_location"]={x=team_2_candidates[1].x,y=team_2_candidates[1].y}
			reduce_candidate_values_near(team_2_candidates[1],team_2_candidates)
		end
	end

	do--teleport players/ai to their new camps
		local function teleport_all_units(side_num, teleport_hex)
			local units = wesnoth.units.find_on_map({ side = side_num })
			for i, unit in ipairs(units) do
				local offset_x = (i - 1) % 3 --Unsure if this is needed
				local offset_y = math.floor((i - 1) / 3)
				unit:teleport(teleport_hex.x + offset_x, teleport_hex.y + offset_y, false, true, false)
			end
		end

		for i=1,#team_1_data do
			teleport_all_units(team_1_data[i].side_number, team_1_data[i]["camp_location"])
		end

		for i=1,#team_2_data do
			teleport_all_units(team_2_data[i].side_number, team_2_data[i]["camp_location"])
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
			if tile_map[index(adj_tile.x, adj_tile.y, "water_height")]<level_water_mud_min then
				land_distance_factor=1
				break
			end
		end
		if land_distance_factor==100 then
			for i,adj_tile in ipairs(get_ring({x=x,y=y},2,2)) do
				if tile_map[index(adj_tile.x, adj_tile.y, "water_height")]<level_water_mud_min then
					land_distance_factor=3
					break
				end
			end
		end
		if land_distance_factor==100 then
			for i,adj_tile in ipairs(get_ring({x=x,y=y},3,3)) do
				if tile_map[index(adj_tile.x, adj_tile.y, "water_height")]<level_water_mud_min then
					land_distance_factor=10
					break
				end
			end
		end
		if land_distance_factor==100 then
			for i,adj_tile in ipairs(get_ring({x=x,y=y},4,4)) do
				if tile_map[index(adj_tile.x, adj_tile.y, "water_height")]<level_water_mud_min then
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
				elseif tile_map[index(x, y, "water_height")]>level_water_deep_min then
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
					local min_distance=math.min(x, map_width+1-x, y, map_height+1-y)
					if min_distance<4 then
						cost=cost*(4-min_distance)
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

				while not queue.is_empty() do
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
						radius=math.min(10*map_side_scale, road.length/3)
						radius=math.floor(radius/(roads_multiplier/2-0.5))
					elseif j==2 then
						x=road.near_start_location.x
						y=road.near_start_location.y
						radius=math.min(15*map_side_scale, road.length/2)
						radius=math.floor(radius/(roads_multiplier/2-0.5))
					else
						x=road.near_end_location.x
						y=road.near_end_location.y
						radius=math.min(10*map_side_scale, road.length/3)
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

local function place_villages()
	local side_count=#team_1_data+#team_2_data
	local village_goal=math.floor(villages_multiplier*side_count+0.5)
	local camp_adjacant_village_goal=villages_multiplier*(1/3)*side_count
	local camp_adjacant_village_goal=math.floor(camp_adjacant_village_goal-(camp_adjacant_village_goal%side_count)+0.5)
	local middle_of_road_village_goal=camp_adjacant_village_goal+1
	local far_away_village_count=village_goal-camp_adjacant_village_goal-middle_of_road_village_goal
	local candidate_list={}
	local buffer_count=0
	local unplaced_count=0
	local placed_villages_theme={}
	local road_cost_map={}
	local road_distort_cost_map={}

	do --populate road_cost_map
		for x = 0, map_width + 1 do
			road_cost_map[x]={}
			road_distort_cost_map[x]={}
			for y = 0, map_height + 1 do
				local tags=tile_tags(x,y)
				road_distort_cost_map[x][y]=1
				if  tags.road or tags.bridge then
					cost=1
				elseif tags.block_change or tags.village or tags.camp then
					cost=99
				elseif tile_map[index(x, y, "water_height")]>level_water_deep_min then
					cost=30
				elseif tile_map[index(x, y, "overlay")]=="Xm" then --impassable
					cost=30
				elseif tags.mountain then
					cost=20
				elseif tags.water or tags.ice then
					cost=18
				elseif tags.swamp then
					cost=14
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
				road_cost_map[x][y]=cost
			end
		end
	end

	local function connect_to_nearest_road(x,y,max_distance)
		local start={x=x, y=y}
		local nearby_road_goal=false
		local road_path={}

		do --get nearby road
			local candidate_list={}
			for i=1,max_distance do
				for i,tile in ipairs(get_ring({x=x, y=y},i,i)) do
					if tile_tag_has_any(tile.x, tile.y, "road","bridge") then
						table.insert(candidate_list,tile)
					end
				end
				if #candidate_list>0 then
					nearby_road_goal=candidate_list[math.random(#candidate_list)]
					break
				end
			end
		end
		if nearby_road_goal and hex_distance(start, nearby_road_goal)>1 then
			road_path=get_road_path(nearby_road_goal, start, road_cost_map, road_distort_cost_map, false)
			place_road_and_update(road_path,1,0,true)
		end
	end

	local function decorate_around_village(x,y,village_theme)
		local tags={}
		local fence_candidate_list={}
		local tag_cut_forest=false
		local tag_grow_mushrooms=false
		local tag_grow_grain=false
		local tag_build_fence=false
		local tag_build_desert_water_source=false
		local got_scarwcrow=false
		local village_string=tile_map[index(x, y, "overlay")]
		if village_theme=="farm" or village_theme=="elven" or village_string=="Vhcr" or village_string=="Vhr" or village_string=="Vhhr" then
			tag_build_fence=true
			if village_theme=="farm" or village_theme=="elven" then
				tag_grow_grain=true
			end
		end
		if village_string=="Vu" or village_string=="Vo" or village_string=="Vht" then
			tag_grow_mushrooms=true
		end
		if village_theme~="elven" and village_theme~="water" and village_string~="Vdr" and village_string~="Vhr" and village_string~="Vhcr" and village_string~="Vhhr" then
			tag_cut_forest=true -- dont cut trees for elves/merfolk or ruined villages
		end
		if village_theme=="desert" or village_theme=="desert_brutal" then
			tag_build_desert_water_source=true
		end

		if tag_build_fence and math.random()>0.3 then
			if math.random()>0.5 then --Fence outer layer
				local tiles={}
				local function valid_fence_tiles()
					for i=1,3 do
						if not is_on_map(tiles[i]) then
							return false
						end
						if tile_tag_has_any(x, y, "manmade","water","swamp","mountain","forest","block_change") then
							return false
						end
					end
					return true
				end
				local function place_fence()
					for i=1,3 do
						local x2,y2=tiles[i].x,tiles[i].y
						tile_map[index(x2, y2, "overlay")]="Eff"
						update_tile_tags(x2,y2)
					end
				end

				--northen corner
				tiles[1]=wesnoth.map.get_direction(x, y, "ne")
				tiles[2]=wesnoth.map.get_direction(tiles[1].x, tiles[1].y, "nw")
				tiles[3]=wesnoth.map.get_direction(tiles[2].x, tiles[2].y, "sw")
				if valid_fence_tiles() then
					place_fence()
				end

				--west corner
				tiles[1]=wesnoth.map.get_direction(tiles[3].x, tiles[3].y, "sw")
				tiles[2]=wesnoth.map.get_direction(tiles[1].x, tiles[1].y, "sw")
				tiles[3]=wesnoth.map.get_direction(tiles[2].x, tiles[2].y, "se")
				if valid_fence_tiles() then
					place_fence()
				end

				--south corner
				tiles[1]=wesnoth.map.get_direction(tiles[3].x, tiles[3].y, "se")
				tiles[2]=wesnoth.map.get_direction(tiles[1].x, tiles[1].y, "se")
				tiles[3]=wesnoth.map.get_direction(tiles[2].x, tiles[2].y, "ne")
				if valid_fence_tiles() then
					place_fence()
				end

				--east corner
				tiles[1]=wesnoth.map.get_direction(tiles[3].x, tiles[3].y, "ne")
				tiles[2]=wesnoth.map.get_direction(tiles[1].x, tiles[1].y, "ne")
				tiles[3]=wesnoth.map.get_direction(tiles[2].x, tiles[2].y, "nw")
				if valid_fence_tiles() then
					place_fence()
				end

			else--do paddock (50% chance)
				local paddock_count=0
				for i,tile in ipairs(get_ring({x=x, y=y},1,2)) do
					if not tile_tag_has_any(x, y, "manmade","water","swamp","mountain","forest","block_change") then
						table.insert(fence_candidate_list, tile)
					end
				end

				--search for 4 tiles to from a fence square
				for i,tile in ipairs(fence_candidate_list) do
				local fence_start_tile=tile
				local next_pos=tile
				local full_match=false
				for j,dir in ipairs({5,3,2}) do -- "sw","se","ne"
					next_pos=get_adjacant_in_direction(next_pos, dir)
					local next_match=false
					for k,tile_2 in ipairs(fence_candidate_list) do
						if next_pos.x==tile_2.x and next_pos.y==tile_2.y then
							next_match=true
							if j==3 then
								full_match=true
							end
							break
						end
					end
					if not next_match then
						break
					end
				end

				--build a squared fence
				if full_match and math.random()>0.25+(paddock_count/4) then
					paddock_count=paddock_count+1
					next_pos=fence_start_tile
					tile_map[index(next_pos.x, next_pos.y, "overlay")]="Eff"
					for i,str in ipairs({"sw","se","ne" }) do
						next_pos=wesnoth.map.get_direction(next_pos.x, next_pos.y, str)
						local x2,y2=next_pos.x,next_pos.y
						tile_map[index(x2, y2, "overlay")]="Eff"
						update_tile_tags(x2,y2)
					end
				end
			end
			end
		end

		local count_table={}

		local function pick_decoration(tile) --town, brutal, mountain
			local x2,y2=tile.x,tile.y
			if not tile_tag_has_any(x2, y2, "manmade","block_change") then
				local tags=tile_tags(tile.x,tile.y)

				--forest cutting
				if tag_cut_forest then
						if not count_table.tree_cut_count then
							count_table.tree_cut_count=0
							count_table.log_pile_count=0
						end
						if tags.forest and tile_map[index(x2, y2, "terrain")]~="Ss" and math.random()>0.2+count_table.tree_cut_count/5 then
							count_table.tree_cut_count=count_table.tree_cut_count+1
							tile_map[index(x2, y2, "overlay")]=""
							local str="data/add-ons/map_generator/images/scenery/tree_stumps_"
							local nr=math.random(1,3)
							str=str..nr
							if tile_map[index(x2, y2, "temperature")]<-0.4 then
								str=str.."_snow"
							end
							str=str..".png"
							if math.random()>0.5 then
								str=str.."~FL(horiz)"
							end
							if tags.water then
								str=str.."~O(60%)~CS(-20,-20,-10)"
							end
							tile_map[index(x2, y2, "item")]=str
							update_tile_tags(x2,y2)
							return
						end
						if count_table.tree_cut_count>1 and tags.flatland and not tags.snow and not tags.overlay and not tags.item and math.random()<(count_table.tree_cut_count-count_table.log_pile_count*2)/30 then
							count_table.log_pile_count=count_table.log_pile_count+1
							local str="data/add-ons/map_generator/images/items/log_pile.png"
							if math.random()>0.5 then
								str=str.."~FL(horiz)"
							end
							tile_map[index(x2, y2, "item")]=str
							update_tile_tags(x2,y2)
							return
						end
				end

				--mushroom farming
				if tag_grow_mushrooms and not tags.desert and tile_map[index(x2, y2, "temperature")]>1 and not tags.forest and tags.grass_dirt then
					if not count_table.farm_count then
						count_table.farm_count=0
					end
					if math.random()>0.5+count_table.farm_count/5 then
						count_table.farm_count=count_table.farm_count+1
						tile_map[index(x2, y2, "overlay")]="Emf" --Mushroom Farm
						update_tile_tags(x2,y2)
						return
					end
				end

				--grain farming
				if tag_grow_grain and tile_map[index(x2, y2, "temperature")]>1 and not tags.forest and tags.grass_dirt and tags.flatland then
					if not count_table.farm_count then
						count_table.farm_count=0
					end
					if math.random()>(count_table.farm_count/10) then
						count_table.farm_count=count_table.farm_count+1
						tile_map[index(x2, y2, "overlay")]="Gvs" --Farmland
						tile_map[index(x2, y2, "terrain")]="Gll" --Leaf Litter
						local flip_string=""
						if math.random()>0.5 then
							flip_string=flip_string.."~FL(horiz)"
						end
						if not got_scarwcrow and math.random()>0.7 then
							got_scarwcrow=true
							tile_map[index(x2, y2, "item")]="items/scarecrow.png"..flip_string
						elseif is_autumn and math.random()>0.5 then
							if math.random()>0.33 then
								tile_map[index(x2, y2, "item")]="items/straw-bale1.png"..flip_string
							elseif math.random()>0.5 then
								tile_map[index(x2, y2, "item")]="items/straw-bale2.png"..flip_string
							else
								tile_map[index(x2, y2, "item")]="items/grain-sheaf.png"..flip_string
							end
						end
						update_tile_tags(x2,y2)
						return
					end
				end

				--water
				if village_theme=="water" and tags.water and not tags.forest and math.random()>0.8 then
					--Will place a bunch of rocks, with water line depending on water depth and rock height.

					if math.random()>0.5 and not tags.overlay then --do rubble
						local image_string="scenery/rubble.png"
						image_string=image_string..submerge_tile_string(x2,y2)
						if math.random()>0.5 then
							image_string=image_string.."~FL(horiz)"
						end
						--place rubble image
						tile_map[index(x2, y2, "item")]=image_string
						update_tile_tags(x2,y2)
						return

					else --do rock statue

						--pick rock image
						local image_string="scenery/"
						local image_options={"monolith1", "monolith2", "monolith3", "monolith4", "rock1", "rock2", "rock3", "rock4", "rock-cairn", "rock-cairn2"}
						image_string=image_string..image_options[math.random(1,#image_options)]..".png"
						image_string=image_string..submerge_tile_string(x2,y2,true, -2.5, math.random(-5,5))
						if math.random()>0.5 then
							image_string=image_string.."~FL(horiz)"
						end
						--place rock image
						tile_map[index(x2, y2, "item")]=image_string
						update_tile_tags(x2,y2)
						return
					end
				end

				--swamp
				if village_theme=="swamp" and math.random()>0.8 then
					if not count_table.swamp_windmill then
						count_table.swamp_windmill=0
						count_table.swamp_sunken_ship=0
						count_table.swamp_boat=0
						count_table.swamp_platform=0
					end
					if math.random()>0.8 and count_table.swamp_windmill==0 and not tags.overlay and (tags.water or tags.swamp) then
						count_table.swamp_windmill=count_table.swamp_windmill+1
						local image_string="scenery/windmill-derelict.png"
						image_string=image_string..submerge_tile_string(x2,y2,true, -3, 15)
						if math.random()>0.5 then
							image_string=image_string.."~FL(horiz)"
						end
						tile_map[index(x2, y2, "item")]=image_string
						update_tile_tags(x2,y2)
						return
					elseif math.random()>0.8 and count_table.swamp_sunken_ship==0 and not tags.overlay and (tags.water or tags.swamp) then
						count_table.swamp_sunken_ship=count_table.swamp_sunken_ship+1
						local image_string="scenery/wreck.png"
						if math.random()>0.5 then
							image_string="scenery/wreck-2.png"
						end
						if math.random()>0.5 then
							image_string=image_string.."~FL(horiz)"
						end
						tile_map[index(x2, y2, "item")]=image_string
						update_tile_tags(x2,y2)
						return
					elseif math.random()>0.5 and count_table.swamp_boat==0 and not tags.overlay and tags.water then
						count_table.swamp_boat=count_table.swamp_boat+1
						local image_string="data/add-ons/map_generator/images/items/rowboat.png"
						if math.random()>0.5 then
							image_string="units/transport/boat.png"
						end
						if math.random()>0.5 then
							image_string=image_string.."~FL(horiz)"
						end
						tile_map[index(x2, y2, "item")]=image_string
						update_tile_tags(x2,y2)
						return
					elseif math.random()>0.8 and count_table.swamp_platform==0 and not tags.overlay and (tags.water or (tags.swamp and tile_map[index(x2, y2, "terrain")]=="Ss")) then
						count_table.swamp_platform=count_table.swamp_platform+1
						local image_string="data/add-ons/map_generator/images/items/fishing_platform.png"
						if math.random()>0.5 then
							image_string=image_string.."~FL(horiz)"
						end
						tile_map[index(x2, y2, "item")]=image_string
						update_tile_tags(x2,y2)
						return
					end
				end


				--
			end
		end

		--fill inner ring with decorations
		for i,tile in ipairs(get_ring({x=x, y=y},1,1)) do
			pick_decoration(tile)
		end

		--fill outer ring with decorations
		for i,tile in ipairs(get_ring({x=x, y=y},2,2)) do
			pick_decoration(tile)
		end

		if tag_build_desert_water_source then
			local candidates={}
			local water_tile=false
			local dried_out=false
			for i,tile in ipairs(get_ring({x=x, y=y},1,1)) do
				local tags=tile_tags(tile.x,tile.y)
				if tags.water then
					water_tile=tile
					break
				end
				if tags.desert and not tile_tag_has_any(tile.x, tile.y, "mountain","block_change","manmade","item","block_change") then
					table.insert(candidates, tile)
				end
			end
			for i,tile in ipairs(get_ring({x=x, y=y},2,2)) do
				if tile_tag_has_any(tile.x, tile.y, "water") then
					water_tile=tile
					break
				end
			end
			if not water_tile and #candidates>0 then
				water_tile=candidates[math.random(1,#candidates)]
				local x2,y2=water_tile.x,water_tile.y
				if village_theme=="desert_brutal" and math.random()>0.3 then
					dried_out=true
					if math.random()>0.3 then --Todo add ravine?
						set_tile_tag(x2,y2,"block_change",true)
						tile_map[index(x2, y2, "overlay")]=""
						tile_map[index(x2, y2, "terrain")]="Rd" --dry dirt
					else
						set_tile_tag(x2,y2,"block_change",true)
						tile_map[index(x2, y2, "overlay")]=""
						tile_map[index(x2, y2, "terrain")]="Rd" --dry dirt
						tile_map[index(x2, y2, "item")]="scenery/well.png"..(math.random() > 0.5 and "~FL(horiz)" or "").."~SCALE(40%,40%)"
					end
				else
					if math.random()>0.66 then
						set_tile_tag(x2,y2,"block_change",true)
						tile_map[index(x2, y2, "overlay")]=""
						tile_map[index(x2, y2, "terrain")]="Wwf" --ford
					elseif math.random()>0.5 then
						set_tile_tag(x2,y2,"block_change",true)
						tile_map[index(x2, y2, "terrain")]="Dd" --desert
						tile_map[index(x2, y2, "overlay")]="Do" --Oasis
					else
						set_tile_tag(x2,y2,"block_change",true)
						tile_map[index(x2, y2, "overlay")]=""
						tile_map[index(x2, y2, "terrain")]="Rd" --dry dirt
						tile_map[index(x2, y2, "item")]="scenery/well.png"..(math.random() > 0.5 and "~FL(horiz)" or "").."~SCALE(40%,40%)"
					end
				end
				update_tile_tags(x2,y2)
			end
			if water_tile then --decorate ring around water tile
				for i,tile in ipairs(get_ring({x=water_tile.x, y=water_tile.y},1,1)) do
					local x2,y2=tile.x,tile.y
					local tags=tile_tags(x2,y2)
					if tile_tag_has_any(x2, y2, "dirt_grass","desert") and not tile_tag_has_any(x2, y2, "mountain","manmade","item","block_change") then
						if math.random()<0.4 and not tags.forest then --forest
							if dried_out then
								if math.random()>0.8 then
									tile_map[index(x2, y2, "overlay")]="Fetd" --Dead Great Tree
								elseif math.random()>0.3 then
									tile_map[index(x2, y2, "overlay")]="Fdw" --Winter Deciduous Forest
								else
									tile_map[index(x2, y2, "overlay")]="Feth" --Dead Great Oak Tree
								end
							else
								if math.random()>0.66 then
									tile_map[index(x2, y2, "overlay")]="Ftd" --Palm Forest
								elseif math.random()>0.5 then
									tile_map[index(x2, y2, "overlay")]="Ftp" --Dense Palm Forest
								else
									tile_map[index(x2, y2, "overlay")]="Fts" --Savanna
								end
							end
							update_tile_tags(x2,y2)
						elseif math.random()<0.4 then --farm/Trash
							if (dried_out or village_theme=="desert_brutal") then
								if not tags.overlay then
									tile_map[index(x2, y2, "overlay")]="Edt" --Trash
								end
							else
								tile_map[index(x2, y2, "overlay")]="Gvs" --Farmland
								tile_map[index(x2, y2, "terrain")]="Gll" --Leaf Litter
							end
							update_tile_tags(x2,y2)
						elseif math.random()<0.2 and not tags.overlay then--item
							set_tile_tag(x2,y2,"item",true)
							if village_theme=="desert" then
								if math.random()<0.6 then
									tile_map[index(x2, y2, "item")]="scenery/leanto.png"..(math.random() > 0.5 and "~FL(horiz)" or "").."~SCALE(50%,50%)"
								else
									tile_map[index(x2, y2, "item")]="items/box.png"..(math.random() > 0.5 and "~FL(horiz)" or "").."~SCALE(40%,40%)"
								end
							else
								if math.random()<0.6 then
									tile_map[index(x2, y2, "item")]="scenery/tent-ruin-1.png"..(math.random() > 0.5 and "~FL(horiz)" or "").."~SCALE(60%,60%)"
								else
									tile_map[index(x2, y2, "item")]="items/bones.png"..(math.random() > 0.5 and "~FL(horiz)" or "").."~SCALE(40%,40%)"
								end
							end
							update_tile_tags(x2,y2)
						else --nothing

						end
					end
				end
			end
		end

	end

	local function place_village_near(x,y,race)

		local function place_village(x,y)
			local tags=tile_tags(x,y)
			if tags.mountain or tags.manmade or tile_map[index(x, y, "water_height")]>level_water_deep_min or tags.ice then
				return false
			end

			--avoid being too close to any road/bridge
			for i,tile in ipairs(get_ring({x=x, y=y},1,1)) do
				if tile_tag_has_any(tile.x, tile.y, "road","bridge") then
					return false
				end
			end

			local village_theme=false
			local nearby_wood_count=0

			local function get_village_theme() --water, swamp, desert, desert_brutal, farm, town, elven, brutal, mountain
				local tags=tile_tags(x,y)
				local nearby_village_theme=false
				local desert_count=0
				local water_count=0
				local swamp_count=0
				local mountain_count=0
				local farm_land_count=0
				local manmade_area_count=0
				local tile_type=tile_map[index(x, y, "terrain")]
				local village_theme=false
				if tags.desert then
					village_theme="desert"
				elseif tags.water then
					village_theme="water"
				elseif tags.swamp then
					village_theme="swamp"
				end

				local function update_count(x,y)
					tags=tile_tags(x,y)
					tile_type=tile_map[index(x, y, "terrain")]

					if not nearby_village_theme and placed_villages_theme[x..","..y] then
						nearby_village_theme=placed_villages_theme[x..","..y]
					end
					if tags.desert then
						desert_count=desert_count+1
					elseif tags.water then
						water_count=water_count+1
					elseif tags.swamp then
						swamp_count=swamp_count+1
					elseif not tags.manmade and tags.grass_dirt and tags.flatland then
						farm_land_count=farm_land_count+1
					end
					if (tags.mountain or tags.hill) then
						mountain_count=mountain_count+1
					end
					if tags.forest then
						nearby_wood_count=nearby_wood_count+1 -- this is for a wider scope
					end
					if tags.manmade then
						manmade_area_count=manmade_area_count+1
					end
				end

				--get closest adjacant tiles
				for i,tile in ipairs(get_ring({x=x, y=y},1,1)) do
					update_count(tile.x,tile.y)
				end

				--abort if minimum tile count not reached for some village types
				if village_theme=="water" and water_count<5 then
					return false
				elseif village_theme=="swamp" and swamp_count<3 then
					return false
				elseif village_theme=="desert" and desert_count<4 then
					return false
				end

				--get second layer of adjacant tiles
				for i,tile in ipairs(get_ring({x=x, y=y},2,2)) do
					update_count(tile.x,tile.y)
				end

				--abort if minimum tile count not reached for some village types
				if village_theme=="water" and water_count<10 then
					return false
				elseif village_theme=="swamp" and swamp_count<6 then
					return false
				elseif village_theme=="desert" and desert_count<8 then
					return false
				end

				--get village_theme if we dont already have it
				if village_theme==false then
					local max_value_found=0
					local value=0
					max_value_found=mountain_count*random_bell_curve(3)
					village_theme="mountain"
					value=farm_land_count*random_bell_curve(3)
					if value>max_value_found then
						max_value_found=value
						village_theme="farm"
					end
					value=manmade_area_count*random_bell_curve(3)
					if value>max_value_found then
						max_value_found=value
						village_theme="town"
					end
				end

				--scan further for nearby_village
				if not nearby_village_theme then
					for i,tile in ipairs(get_ring({x=x, y=y},3,4)) do
						if placed_villages_theme[tile.x..","..tile.y] then
							nearby_village_theme=placed_villages_theme[tile.x..","..tile.y]
							break
						end
					end
				end

				--decide if elven village
				if nearby_village_theme and nearby_village_theme=="elven" then
					if nearby_wood_count<3 then
						return false
					else
						village_theme="elven"
					end
				elseif nearby_wood_count>=6 and (village_theme=="farm" or village_theme=="mountain") and math.random()<nearby_wood_count/18 then
					village_theme="elven"
				end

				--decide if civil or brutal/ruined
				if village_theme~="water" and village_theme~="swamp" then
					if nearby_village_theme then
						if nearby_village_theme=="brutal" then
							village_theme="brutal"
						end
					elseif math.random()>0.5 then
						if village_theme=="desert" then
							village_theme="desert_brutal"
						else
							village_theme="brutal"
						end
					end
				end

				placed_villages_theme[x..","..y]=village_theme
				return village_theme
			end

			do--place the village, add roads and decorations
				village_theme=get_village_theme()
				if not village_theme then
					return false
				end

				if village_theme then
					local snowy=false
					if tile_map[index(x, y, "temperature")]<-1 then
						snowy=true
					end

					do --pick village
						if snowy and tile_map[index(x, y, "temperature")]<deep_water_freeze_point and math.random(math.floor(tile_map[index(x, y, "temperature")]+0.5),math.floor(tile_map[index(x, y, "temperature")]/2+0.5))<=deep_water_freeze_point then
							tile_map[index(x, y, "overlay")]="Vaa" --Igloo
						elseif tile_map[index(x, y, "is_beach")]==1 and not snowy then
							tile_map[index(x, y, "overlay")]="Vct" --Tent Village
						elseif village_theme=="elven" then
							if snowy then
								tile_map[index(x, y, "overlay")]="Vea" --Snowy Elven Village
							else
								tile_map[index(x, y, "overlay")]="Ve" --Elven Village
							end
						elseif village_theme=="water" then
							tile_map[index(x, y, "overlay")]="Vm" --Merfolk Village
						elseif village_theme=="swamp" then
							tile_map[index(x, y, "overlay")]="Vhs" --Swamp Village
						elseif village_theme=="desert" then
							if math.random()>0.8 then
								tile_map[index(x, y, "overlay")]="Vdt" --Desert Tent Village
							elseif math.random()>0.8 then
								tile_map[index(x, y, "overlay")]="Vc" --Hut
							else
								tile_map[index(x, y, "overlay")]="Vda" --Adobe Village
							end
						elseif village_theme=="desert_brutal" then
							if math.random()>0.8 then
								tile_map[index(x, y, "overlay")]="Vd" --Drake Village
							elseif math.random()>0.8 then
								tile_map[index(x, y, "overlay")]="Vht" --Tropical Village
							else
								tile_map[index(x, y, "overlay")]="Vdr" --Ruined Adobe Village
							end
						elseif village_theme=="farm" then
							if snowy then
								if math.random()>0.3 and math.random(0,nearby_wood_count)>2 then
									tile_map[index(x, y, "overlay")]="Vla" --Snowy Log Cabin
								elseif math.random()>0.7 then
									tile_map[index(x, y, "overlay")]="Vca" --Snowy Hut
								else
									tile_map[index(x, y, "overlay")]="Vha" --Snowy Cottage
								end
							else
								if math.random()>0.5 and math.random(0,nearby_wood_count)>3 then
									tile_map[index(x, y, "overlay")]="Vl" --Log Cabin
								elseif math.random()>0.9 then
									tile_map[index(x, y, "overlay")]="Vc" --Hut
								elseif math.random()>0.7 then
									tile_map[index(x, y, "overlay")]="Vwm" --Windmill Village
								else
									tile_map[index(x, y, "overlay")]="Vh" --Cottage
								end
							end
						elseif village_theme=="town" then
							if snowy then
								if math.random()>0.4 and math.random(0,nearby_wood_count)>0 then
									tile_map[index(x, y, "overlay")]="Vla" --Snowy Log Cabin
								elseif math.random()>0.7 then
									tile_map[index(x, y, "overlay")]="Vha" --Snowy Cottage
								else
									tile_map[index(x, y, "overlay")]="Vhca" --Snowy Human City
								end
							else
								if math.random()>0.5 and math.random(0,nearby_wood_count)>1 then
									tile_map[index(x, y, "overlay")]="Vl" --Log Cabin
								elseif math.random()>0.9 then
									tile_map[index(x, y, "overlay")]="Vct" --Tent Village
								elseif math.random()>0.7 then
									tile_map[index(x, y, "overlay")]="Vhh" --Hill Stone Village
								elseif math.random()>0.7 then
									tile_map[index(x, y, "overlay")]="Vh" --Cottage
								else
									tile_map[index(x, y, "overlay")]="Vhc" --Human City
								end
							end
						elseif village_theme=="brutal" then
							if snowy then
								if math.random()>0.5 then
									tile_map[index(x, y, "overlay")]="Voa" --Snowy Orcish Village
								elseif math.random()>0.7 then
									tile_map[index(x, y, "overlay")]="Vca" --Snowy Hut
								else
									tile_map[index(x, y, "overlay")]="Vka" --Snowy Drake Village
								end
							else
								if math.random()>0.8 then
									tile_map[index(x, y, "overlay")]="Vd" --Drake Village
								elseif math.random()>0.8 then
									tile_map[index(x, y, "overlay")]="Vhr" --Ruined Cottage
								elseif math.random()>0.8 then
									tile_map[index(x, y, "overlay")]="Vu" --Cave Village
								elseif math.random()>0.8 then
									tile_map[index(x, y, "overlay")]="Vhcr" --Ruined Human City
								elseif math.random()>0.8 then
									tile_map[index(x, y, "overlay")]="Vhhr" --Ruined Hill Stone Village
								else
									tile_map[index(x, y, "overlay")]="Vo" --Orcish Village
								end
							end
						elseif village_theme=="mountain" then
							if snowy then
								if math.random()>0.3 and math.random(0,nearby_wood_count)>2 then
									tile_map[index(x, y, "overlay")]="Vla" --Snowy Log Cabin
								elseif math.random()>0.5 then
									tile_map[index(x, y, "overlay")]="Vhha" --Snowy Hill Stone Village
								elseif math.random()>0.7 then
									tile_map[index(x, y, "overlay")]="Vca" --Snowy Hut
								else
									tile_map[index(x, y, "overlay")]="Vha" --Snowy Cottage
								end
							else
								if math.random()>0.5 and math.random(0,nearby_wood_count)>3 then
									tile_map[index(x, y, "overlay")]="Vl" --Log Cabin
								elseif math.random()>0.5 then
									tile_map[index(x, y, "overlay")]="Vud" --Dwarven Village
								elseif math.random()>0.9 then
									tile_map[index(x, y, "overlay")]="Vc" --Hut
								elseif math.random()>0.7 then
									tile_map[index(x, y, "overlay")]="Vct" --Tent Village
								else
									tile_map[index(x, y, "overlay")]="Vh" --Cottage
								end
							end
						end
						update_tile_tags(x,y)
					end

					--road and decorations
					connect_to_nearest_road(x,y,6)
					decorate_around_village(x,y,village_theme)
					road_distort_cost_map[x][y]=100 --prevent new road from passing through villages
				end
			end
			return true
		end

		candidate_list=get_ring({x=x,y=y},2,3)
		while #candidate_list>0 do
			local pick=math.random(1,#candidate_list)
			if is_on_map(candidate_list[pick], true) then
				if place_village(candidate_list[pick].x, candidate_list[pick].y) then
					return true
				end
			end
			table.remove(candidate_list, pick)
		end
		return false
	end

	--get locations near side camps 1/3

	do--get locations near middle of hostile team roads 1/3

		local function is_camp_nearby(x,y)
			for i,tile in ipairs(get_ring({x=x,y=y},0,5)) do
				local tags=tile_tags(tile.x,tile.y)
				if tags.camp then
					return true
				end
			end
			return false
		end

		--get candidate locations
		for i,data in ipairs(road_data) do
			if data.alignment=="hostile" then
				if not is_camp_nearby(data.middle_location.x,data.middle_location.y) then
					table.insert(candidate_list,{x=data.middle_location.x,y=data.middle_location.y})
				end
			end
		end
		shuffle_array(candidate_list)
		middle_of_road_village_goal=math.min(middle_of_road_village_goal, #candidate_list)
		buffer_count=#candidate_list-middle_of_road_village_goal
		unplaced_count=middle_of_road_village_goal

		for i,candidate in pairs(candidate_list) do
			if unplaced_count==0 then
				break
			elseif buffer_count>0 and math.random()<buffer_count/(buffer_count+unplaced_count) then
				buffer_count=buffer_count-1 --leave tile empty
			elseif place_village_near(candidate.x,candidate.y) then
				unplaced_count=unplaced_count-1
			end
		end
		far_away_village_count=far_away_village_count+unplaced_count
	end

	--get random locations far from anything, same amount on each team split side 1/3

	--get a valid tile within a tiny radius of the given location

	--pick and place village type based on nearby terrain

	--scan distance to nearest road tile

	--build a natural road to nearest road if there is one nearby

	--decorate nearby tiles with thematic details

end

local function generate_manmade_scenery()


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
	local new_map=""
	local row = ""
	local overlay
	for y = 0, map_height+1 do
		row = ""
		for x = 0, map_width+1 do
			if tile_map[index(x, y, "height")] then
				overlay = (tile_map[index(x, y, "overlay")] ~= "") and "^"..tile_map[index(x, y, "overlay")] or ""
				row = row .. tile_map[index(x, y, "terrain")]..overlay
				if x ~= map_width+1 then
					row = row .. ", "
				end
			end
		end
		new_map=new_map..row.."\n"
	end

	_G.map = new_map --debug
	wesnoth.wml_actions.replace_map { map_data = new_map, expand = true, shrink = true }
	wesnoth.wml_actions.remove_item({})

	for y = 0, map_height+1 do
		for x = 0, map_width+1 do
			-- wesnoth.map.add_label({x=x,y=y,text=tile_map[index(x, y, "slope_direction")]})
			if tile_map[index(x, y, "item")]~="" and tile_map[index(x, y, "item")] ~= "minor" then
				wesnoth.wml_actions.item({x=x,y=y,image=tile_map[index(x, y, "item")]})

			end
		end
		new_map=new_map..row.."\n"
	end

	wesnoth.wml_actions.redraw({})
end

local function main()
	time=wesnoth.ms_since_init()

	initialize_variables_1()

	randomize_input()

	initialize_variables_2()

	tilt_height_map() --makes the map slope

	create_heights() --mountains and the like

	fill_lakes_and_ocean()

	create_temperature_map()

	create_rain_map()

	update_temperature_map()

	simulate_moving_water() --includes erosion, sediment, rain and evaporation
	--old_simulate_moving_water()

	recalculate_water_thresholds()

	recalculate_mountain_thresholds()

	recalculate_wetland_thresholds()

	generate_soil_moisture()

	recalculate_dryland_thresholds()

	time = os.clock()
	create_forests()
	a = os.clock()-time
	std_print(a,"split_map_in_two_teams")

	generate_natural_scenery()

	assign_standard_terrain()

	populate_overlay_map()

    assign_detailed_terrain()

	split_map_in_two_teams()

	create_camps_and_move_players()

	create_roads()

	place_villages()

	generate_manmade_scenery()

    assign_manmade_terrain()

	redraw_map()

	wesnoth.interface.add_chat_message("Map generation time: " .. wesnoth.ms_since_init()-time)

end

main()

-- Convert map to Wesnoth format string, so it can be saved in a file

-- wesnoth.interface.add_chat_message("Step 1: " .. 1 ..  " value: " ..1)

--wesnoth.wml_actions.set_menu_item({id="generate_map",description="Generate Map",{"command",{{"lua",{code ="wesnoth.dofile '~add-ons/Bandits_from_Brown_Hills/22.3.water(xy-switch).lua'"}}}},{"default_hotkey",{key="G"}}})

--Bluffs wait, maybe add waterfall?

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

--Todo make it easy to move images etc from save file into scenario file for UCM

--Todo beutify the ford lines that comes from natural roads

--Todo add custom natural road for snow/ice.. perhaps make it an overlay and make it connect a path like bridges would .. only do it if it can change the movement cost

--convert seashells to images and submerge them where needed

--todo store adjacant tiles in global table, replace most uses of get_ring

--todo fix an issue with a new bridge merging with and old stright bridge..You would have to build a function that propagates over the old bridge and replaces it with a wood bridge

--todo look at local function update_adjacant(x,y)