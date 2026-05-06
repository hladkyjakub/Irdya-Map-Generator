local function simulate_moving_water()
	local TAG_HEIGHT = tile_tags_indices["height"]
	local TAG_WH = tile_tags_indices["water_height"]
	local TAG_WHCHANGE = tile_tags_indices["water_height_change"]
	local TAG_SEDIMENT = tile_tags_indices["water_sediment"]
	local TAG_SDCHANGE = tile_tags_indices["water_sediment_change"]
	local TAG_HCHANGE = tile_tags_indices["height_change"]
	local TAG_FLOW = tile_tags_indices["water_flow"]
	local TAG_RAIN = tile_tags_indices["rain"]

	for iter = 1, water_simulation_iterations do

		for idx = 1, all_tiles_count do
			local base = iindex(idx)

			local height = tile_map[base + TAG_HEIGHT]
			local water_height = tile_map[base + TAG_WH]
			local sediment = tile_map[base + TAG_SEDIMENT]

			local own_height = height + water_height
			local num_edges = 6 - #adjacent_locations[idx]
			local height_fall_sum = 0
			local adjacent_falls = {}

			if num_edges > 0 then
				local edge_loss = pour_over_edge * num_edges * (own_height - math.max(height, level_sea_surface)) * (border_drain_map[idx] or 1) --TODO rework, not sure how tho
				height_fall_sum = math.max(0, height_fall_sum + edge_loss)
			end

			for unused, i in ipairs(adjacent_locations[idx]) do
				local ab = iindex(i)
				local adj_height = tile_map[ab + TAG_HEIGHT]
				local adj_wh = tile_map[ab + TAG_WH]
				local adj_whc = tile_map[ab + TAG_WHCHANGE]
				local fall = own_height - (adj_height + adj_wh + adj_whc)

				if fall > 0 then
					height_fall_sum = height_fall_sum + fall
					adjacent_falls[#adjacent_falls + 1] = {i = i, h = fall}
				end
			end

			if height_fall_sum > 0 then
				local flow = math.min(water_height, height_fall_sum / 6) --2 (obvisouly, never give more than you end up with) * 3 --arbitary value, to prevent there&back waves on lakes
				if water_height == 0 then std_print("ROROORORROOR") end

				tile_map[base + TAG_WHCHANGE] = tile_map[base + TAG_WHCHANGE] - flow
				tile_map[base + TAG_FLOW] = flow
				if flow < 0 then std_print("flow less than 0, ",flow,water_height,height_fall_sum) end

				local total_sed = 0
				--TODO add rain erosion (inflow)
				for unused, f in ipairs(adjacent_falls) do
					local share = f.h / height_fall_sum
					local stream_power = (flow * share)^0.5 * f.h^1 / (8 * map_area_scale) --+ math.min(0.1,(flow * share) * flow * share)
					local sediment_capacity = f.h^0.75 * (flow * share)*6
					local sediment_flow = flow > 0 and math.min(flow * share * sediment / water_height, sediment_capacity) or 0
					local erosion = math.min(stream_power, sediment_capacity - sediment_flow)
					tile_map[iindex(f.i) + TAG_WHCHANGE] = tile_map[iindex(f.i) + TAG_WHCHANGE] + flow * share
					tile_map[base + TAG_HCHANGE] = tile_map[base + TAG_HCHANGE] - erosion

					tile_map[iindex(f.i) + TAG_SDCHANGE] = tile_map[iindex(f.i) + TAG_SDCHANGE] + erosion + sediment_flow
					tile_map[base + TAG_SEDIMENT] = tile_map[base + TAG_SEDIMENT] - sediment_flow

					-- for u,i2 in ipairs(pair_adjacent(idx,f.i)) do
					-- 	if height > tile_map[iindex(f.i) + TAG_HEIGHT] then
					-- 		tile_map[iindex(i2) + TAG_HCHANGE] = tile_map[iindex(i2) + TAG_HCHANGE] + erosion * 1
					-- 	end
					-- end
				end

			end

		end

		for i = 1, all_tiles_count do --while the change is low
			local base = iindex(i)
			wh = tile_map[base + TAG_WH]
			whc = tile_map[base + TAG_WHCHANGE]
			rain = tile_map[base + TAG_RAIN]

			tile_map[base + TAG_WH] = math.max(wh + whc + rain,0)--evaporation is in rain, don't want egative water level
			tile_map[base + TAG_HEIGHT] = tile_map[base + TAG_HEIGHT] + tile_map[base + TAG_HCHANGE] --+ tile_map[base + TAG_SEDIMENT] * 0.01 --this may not be idea way to deposit?
			tile_map[base + TAG_SEDIMENT] = tile_map[base + TAG_SEDIMENT] + tile_map[base + TAG_SDCHANGE]

			if iter ~= water_simulation_iterations then
				tile_map[base + TAG_WHCHANGE] = 0
				tile_map[base + TAG_SDCHANGE] = 0
				tile_map[base + TAG_HCHANGE] = 0
				tile_map[base + TAG_FLOW] = 0
			end

			::continue::
		end
	end
end



-- local share = f.h / height_fall_sum
-- 					local tmp = 0.001
-- 					local channel_width = math.min(1,water_height^2/tmp)
-- 					local stream_power = 1/channel_width * (flow * share)^0.5 * f.h^1 / (8 * map_area_scale) --+ math.min(0.1,(flow * share) * flow * share)
-- 					local sediment_capacity = f.h^0.75 * (flow * share)*6 * 1/channel_width