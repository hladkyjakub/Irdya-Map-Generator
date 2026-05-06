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
						if tile_tag_has_any(x, y, "manmade","water","swamp","ice","mountain","forest","block_change") then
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
					if not tile_tag_has_any(x, y, "manmade","water","swamp","ice","mountain","forest","block_change") then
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
							local str="scenery/tree_stumps_"
							local nr=math.random(1,3)
							str=str..nr
							if tile_map[index(x2, y2, "temperature")]<freeze_point-0.4 then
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
							local str="scenery/log_pile.png"
							if math.random()>0.5 then
								str=str.."~FL(horiz)"
							end
							tile_map[index(x2, y2, "item")]=str
							update_tile_tags(x2,y2)
							return
						end
				end

				--mushroom farming
				if tag_grow_mushrooms and not tags.desert and tile_map[index(x2, y2, "temperature")]>freeze_point + 1 and not tags.forest and tags.grass_dirt then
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
				if tag_grow_grain and tile_map[index(x2, y2, "temperature")]>freeze_point + 1 and not tags.forest and tags.grass_dirt and tags.flatland then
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
						local image_string="scenery/rowboat.png"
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
						local image_string="scenery/fishing_platform.png"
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
				if tile_tag_has_any(tile.x, tile.y, "water","ice") then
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
					if tile_tag_has_any(x2, y2, "grass_dirt","desert") and not tile_tag_has_any(x2, y2, "mountain","manmade","item","block_change") then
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
					if tile_map[index(x, y, "temperature")]< freeze_point -1 then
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