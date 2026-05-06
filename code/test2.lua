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
            i=i+1
            tile_map[i]=""--forest_type
        end
    end

    for key,index in pairs(tile_tags_indices) do
        tile_tags_numbered[index]=key
    end
    index_tag_count=#tile_tags_numbered

    smooth_tile_map("rubble", 1)
    mode_smooth_tile_map("stone",30,5)--bigger numbers, bigger areas with same rock

end