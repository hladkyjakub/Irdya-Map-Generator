local function simulate_moving_water()
	local TAG_HEIGHT = tile_tags_indices["height"]
	local TAG_WH = tile_tags_indices["water_height"]
	local TAG_WHCHANGE = tile_tags_indices["water_height_change"]
	local TAG_SEDIMENT = tile_tags_indices["water_sediment"]
	local TAG_SDCHANGE = tile_tags_indices["water_sediment_change"]
	local TAG_FLOW = tile_tags_indices["water_flow"]
	local TAG_RAIN = tile_tags_indices["rain"]

	--local river_extra_depth = level_water_deep_min - (level_water_deep_min - level_water_shallow_min) / 2
	local old_max_flow, new_max_flow_found = 0, 0 --just for the river assignment
	river_tiles = {}
	local river_water_height_sum, river_count = 0, 0
	local river_depth_max = 0

	for iter = 1, water_simulation_iterations do
		old_max_flow = new_max_flow_found
		new_max_flow_found = 0

		shuffle_array(all_tiles)
		for i = 1, all_tiles_count do
			local idx = all_tiles[i]
			local base = iindex(idx)

			local height = tile_map[base + TAG_HEIGHT]
			local water_height = tile_map[base + TAG_WH] or 0
			if water_height <= 0 then goto continue end

			local own_height = height + water_height
			local adj_list = adjacent_locations[idx]
			local num_edges = 6 - #adj_list
			local height_fall_sum = 0
			local adjacent_falls = {}
			local sediment = tile_map[base + TAG_SEDIMENT] or 0

			if num_edges > 0 then
				local edge_loss = pour_over_edge * num_edges * (own_height - math.max(height, level_sea_surface)) --TODO rework, not sure how tho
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



		if river_water_height_sum > 0 and river_count > 0 then
			river_depth_max = (river_water_height_sum / river_count) * 0.1 * (all_tiles_count / river_count)
			river_water_height_sum = 0
		end

		for i = 1, all_tiles_count do --while the change is low
			local base = iindex(i)
			local sediment = (tile_map[base + TAG_SEDIMENT] or 0) + (tile_map[base + TAG_SDCHANGE] or 0)
			local wh = tile_map[base + TAG_WH] or 0
			local rain = tile_map[base + TAG_RAIN] or 0

			local mult = math.max(1, 10 - iter)*30/water_simulation_iterations --TODO too strong rain, should be stronger just at the start (first ~5 iterations should be stronger)
			tile_map[base + TAG_WHCHANGE] = tile_map[base + TAG_WHCHANGE] + (rain * mult)

			local whc = tile_map[base + TAG_WHCHANGE] or 0
			local total_wh = wh + whc
			if total_wh <= 0 then goto continue end

			local flow = tile_map[base + TAG_FLOW] or 0
			local velocity = flow / math.max(wh, 1e-5)
			local sediment_carry_capacity = sediment_carry_factor * total_wh * velocity
			local sediment_change = sediment_carry_capacity - sediment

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