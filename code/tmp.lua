local function assign_standard_terrain(i)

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

    local tags=itile_tags(i)
    local moisture = tile_map[iindex(i, "soil_moisture")]
    local water_height=tile_map[iindex(i, "water_height")]
    local steepness = tile_map[iindex(i, "steepness")]
    local temp=tile_map[iindex(i, "temperature")]
    local height=tile_map[iindex(i, "height")]

    if tile_map[iindex(i, "is_beach")]==1 then
        tile_map[iindex(i, "terrain")]="Ds" --Beach Sands
        --MERGE seashells ?
    elseif water_height>level_water_ford_min then
        if water_height>level_water_deep_min then
            if temp>deep_water_freeze_point then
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
            if temp>shallow_water_freeze_point then
                if steepness>level_steepness_reef_min and math.random()<reef_placement_chance and water_height<(level_water_deep_min-(level_water_deep_min-level_water_shallow_min)/2) then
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
            if temp>ford_freeze_point then
                tile_map[iindex(i, "terrain")] = "Wwf" --Ford
            else
                --MERGE seasheels
                tile_map[iindex(i, "terrain")] = "Ai" --Ice
            end
        end
    elseif steepness>level_steepness_hills_min then
        if steepness>level_steepness_impassable_mountains_min  then
            if math.random()>0.5 then
                tile_map[iindex(i, "overlay")] = "Xm" --Impassable mountains
            end
            if desert_mountains_chosen then
                tile_map[iindex(i, "terrain")] = "Mdd" --Desert mountain
            else
                if temp<freeze_point then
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
                if temp<freeze_point then
                    tile_map[iindex(i, "terrain")] = "Ms" --Snowy mountain
                elseif moisture<level_moisture_semi_dry_grass_max then
                    tile_map[iindex(i, "terrain")] = "Md" --Dry mountain
                else
                    tile_map[iindex(i, "terrain")] = "Mm" --Regular mountain
                end
            end
        else
            if temp<freeze_point then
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
    elseif water_height>level_water_reed_min then
        if temp>freeze_point then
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
            else
                tile_map[iindex(i, "terrain")] = "Wwf" --Ford instead of reed close to sea
            end
        else
            tile_map[iindex(i, "terrain")] = "Ai" --Ice if frozen
        end
    elseif tile_map[iindex(i, "steepness")]<level_steepness_hills_min and temp>freeze_point then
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
    else
        if temp<freeze_point then
            tile_map[iindex(i, "terrain")] = "Aa" --Snow
        else
            if tags.forest and tile_map[iindex(i, "overlay")]~="Fp" then
                tile_map[iindex(i, "terrain")] = "Gll" --Leaf Litter
            else
                tile_map[iindex(i, "terrain")] = "Gg" --Grass
            end
        end
    end
	iupdate_tile_tags(i)
end


local volcano_disabled_chance = 0.8
	local volcano_frequency = 2.5
	local volcano_amount_randomness = 1

	--Volcano
	if math.random() > volcano_disabled_chance then
		local candidates = {}
		local adjacent_locs = {}
		local volcanic_center = math.random(1,all_tiles_count)
		local volcano_goal = randomize_whole_number(volcano_frequency*map_area_scale,volcano_amount_randomness)
		if volcano_goal > 0 then
			for i = 1, all_tiles_count do
				if tile_map[iindex(i, "steepness")]>level_steepness_mountains_min then
					for iter,i2 in pairs(get_bottom_adjacent_hexes(i)) do
						if tile_map[iindex(i2, "steepness")] < level_steepness_mountains_min then
							break
						end
						if iter == 3 then
							table.insert(candidates,{ihex_distance(i,volcanic_center) *math.random(),i})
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
					for unused2,i2 in pairs(get_bottom_adjacent_hexes(i)) do
						tile_map[iindex(i2, "terrain")] = "Md" --Dry mountains (only with these it's Volcano working (also works with Regular, but not as good as with dry ones :/ )
						tile_map[iindex(i2, "overlay")] = ""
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