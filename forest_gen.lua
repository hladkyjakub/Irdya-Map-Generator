local function create_forests()
    local candidates = {}

    local highest_moisture_found = 0
    for i = 1, all_tiles_count do --TMP
		if tile_map[iindex(i, "soil_moisture")]>highest_moisture_found then
			highest_moisture_found=tile_map[iindex(i, "soil_moisture")]
		end
	end

    local sea_dist_max=forest_avoid_sea_factor*30
    local wanted_moisture_desert = level_moisture_dry_grass_max
    local wanted_moisture_savanna = level_moisture_semi_dry_grass_max
    local wanted_moisture_jungle = 1 + (highest_moisture_found-1)/1.5 --TODO not sure about that at all >,<
    local wanted_moisture_deciduous = 1 - (1 - level_moisture_semi_dry_grass_max)/2
    local wanted_temp_deciduous = 15
    local wanted_moisture_pine = level_moisture_dry_grass_max + (level_moisture_semi_dry_grass_max - level_moisture_dry_grass_max)/2
    local wanted_temp_pine = 0

    for i = 1, all_tiles_count do
        local m=tile_map[iindex(i, "soil_moisture")]
		local sea=tile_map[iindex(i, "height")]-level_sea_surface
        local sea_penalty = (sea_dist_max-math.min(sea_dist_max,sea))/sea_dist_max
		local temp=tile_map[iindex(i, "temperature")]
        local b = tile_map[iindex(i, "is_beach")]

        local wa = false
		for unused,i2 in ipairs(iget_ring(i,0,1)) do
			if tile_map[iindex(i2, "water_height")]>level_water_regular_dirt_min then
				wa=true
                break
			end
		end

        local values = {
            (wanted_moisture_desert-math.abs(m-wanted_moisture_desert)) + (wa and 1),--desert
            (wanted_moisture_savanna-math.abs(m-wanted_moisture_savanna)) - b,--savanna
            (wanted_moisture_jungle-math.abs(m-wanted_moisture_jungle)) - b,--jungle
            (wanted_moisture_pine-math.abs(m-wanted_moisture_pine))+(1/25)*(wanted_temp_pine-math.abs(wanted_temp_pine-temp)) - b,--pine
            (wanted_moisture_deciduous-math.abs(m-wanted_moisture_deciduous))+(1/25)*(wanted_temp_deciduous-math.abs(wanted_temp_deciduous-temp)) - b--deciduous
        }
        local max_val = values[1]
        local best_type = 1
        for type = 2, #values do
            if values[type] > max_val then
                max_val = values[type]
                best_type = type
            end
        end
        max_val = max_val - sea_penalty
        table.insert(candidates,{max_val,i,best_type})
    end
    table.sort(candidates,function(a, b) return a[1] > b[2] end)
    for iter = 1, forest_terrain_goal do
        local i = candidates[iter][2]
        local type = candidates[iter][3]
        wesnoth.map.add_label({x= (i-1)%map_width2, y = math.floor((i-1)/map_width2),text = type})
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

    --Vars
    total_buffer_sum=math.min((candidate_count-forest_terrain_goal)*0.3, water_free_count-forest_terrain_goal)
    if candidate_count<forest_terrain_goal then
        forest_terrain_goal=candidate_count
    end

    local desert_share = desert_terrain_factor
    local savanna_share =
    local jungle_share =
    local pine_share =
    local deciduous_share =


    local desert_forest_goal=math.floor(forest_terrain_goal*(desert_terrain_factor/(desert_terrain_factor+dry_terrain_factor+freshwater_terrain_factor+swamp_terrain_factor))+0.5)
    local savanna_goal=math.floor(forest_terrain_goal*(dry_terrain_factor/(dry_terrain_factor+desert_terrain_factor+freshwater_terrain_factor+swamp_terrain_factor))+0.5)
    local jungle_goal=forest_terrain_goal-desert_forest_goal-savanna_goal

    local pine_goal=math.floor(forest_terrain_goal*factor+0.5)
    local deciduous_goal=forest_terrain_goal-pine_goal-jungle_goal-savanna_goal-desert_forest_goal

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
                else
                    if math.random()<0.01 then --Great tree
                        tile_map[iindex(t.i, "overlay")]="Fetd" --Dead Great Tree
                    else --Normal forest
                        if math.random()>(placed_tree_count/desert_forest_goal) then
                            tile_map[iindex(t.i, "overlay")]="Ftp" --Dense Palm Forest
                        else
                            tile_map[iindex(t.i, "overlay")]="Ftd" --Palm Forest
                        end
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
                else
                    if math.random()<0.05 then --Great tree
                        if math.random()<0.3 then
                            tile_map[iindex(t.i, "overlay")]="Fetd" --Dead Great Tree
                        else
                            tile_map[iindex(t.i, "overlay")]="Fet" --Great Tree
                        end
                    else --Normal forest
                        tile_map[iindex(t.i, "overlay")]="Fts" --Savanna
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
                else
                    if math.random()<0.01 and tile_map[iindex(t.i, "water_height")]<level_water_ford_min then --Great tree
                        tile_map[iindex(t.i, "overlay")]="Fetd" --Dead Great Tree
                    else --Normal forest
                        if t.m>1.5 then
                            tile_map[iindex(t.i, "overlay")]="Ftr" --Rainforest
                        elseif math.random()>(placed_tree_count/jungle_goal) then
                            tile_map[iindex(t.i, "overlay")]="Ft" --Tropical Forest
                        else
                            tile_map[iindex(t.i, "overlay")]="Ftp" --Dense Palm Forest
                        end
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
                else
                    if math.random()<0.01 then --Great tree
                        if t.t<-0.5 then
                            tile_map[iindex(t.i, "overlay")]="Feta" --Snowy Great Tree
                        elseif math.random()>0.3 and t.t>1 then
                            tile_map[iindex(t.i, "overlay")]="Fet" --Great Tree
                        else
                            tile_map[iindex(t.i, "overlay")]="Feth" --Dead Great Oak Tree
                        end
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
                        end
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
                else
                    if math.random()<0.01 then --Great tree
                        if t.t<-0.5 then
                            tile_map[iindex(t.i, "overlay")]="Feta" --Snowy Great Tree
                        elseif math.random()>0.3 and t.t>1 then
                            tile_map[iindex(t.i, "overlay")]="Fet" --Great Tree
                        else
                            tile_map[iindex(t.i, "overlay")]="Feth" --Dead Great Oak Tree
                        end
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
                        end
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