function isubmerge_tile_string(i,do_partial_submerge, x_offset, y_offset) --TODO remove
    local x_offset=x_offset or 0
    local y_offset=y_offset or 0
    local terrain = tile_map[iindex(i, "terrain")]
    local red,green,blue,fade_speed,fade_offset,total_submerge_opacity = 0,0,0,0,0,0
    local water_height

    if terrain == "Chw" or terrain == "Cm" or terrain == "Km" or terrain == "Cme" or terrain == "Kme" or terrain == "Wwf" then --Ford water
        water_height="0.2"
        red,green,blue = -60,-60,-50
        fade_speed = 2.0
        fade_offset = 0.3
        total_submerge_opacity = 50
    elseif terrain == "Wwr" or terrain == "Wwrt" or terrain == "Wwrg" then --(Coastal) Reef
        water_height="0.3"
        red,green,blue = -60,-60,-50
        fade_speed = 2.0
        fade_offset = 0.3
        total_submerge_opacity = 50
    elseif terrain == "Ww" or terrain == "Wwt" or terrain == "Wwg" then --Shallow water
        water_height="0.4"
        red,green,blue = -60,-60,-50
        fade_speed = 2.0
        fade_offset = 0.3
        total_submerge_opacity = 50
    elseif terrain == "Wo" or terrain == "Wot" or terrain == "Wog" then --Depp water
        water_height="0.8"
        red,green,blue = -60,-60,-50
        fade_speed = 2.0
        fade_offset = 0.3
        total_submerge_opacity = 50
    elseif terrain == "Sm" then --Mud
        water_height="0.2"
        red,green,blue = 20,-5,-30
        fade_speed = 4.0
        fade_offset = 0.6
        total_submerge_opacity = 25
    elseif terrain == "Chs" or terrain == "Ss" then --Reed
        water_height="0.3"
        red,green,blue = -60,0,-20
        fade_speed = 5.0
        fade_offset = 0.2
        total_submerge_opacity = 25
    elseif terrain == "Ai" then --Ice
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