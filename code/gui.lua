local _ = wesnoth.textdomain "wesnoth"

function slider_and_textbox()
    local dialogDefinition = {
        wml.tag.tooltip { id = "tooltip_large" },
        wml.tag.helptip { id = "tooltip_large" },
        wml.tag.grid {
            wml.tag.row {
                wml.tag.column {
                    wml.tag.label {
                        label = _"How much gold will you pay for this old rusty sword?"
                    }
                }
            },
            wml.tag.row {
                wml.tag.column {
                    wml.tag.text_box {
                        id = "seed",
                        hint_text = _ "Enter gold here",
                        hint_image = "images/gold_pile.png",
                        label = IrdyaMapGen.seed
                    }
                }
            },
            wml.tag.row {
                wml.tag.column {
                    wml.tag.grid {                      -- ← sub-grid
                        wml.tag.row {
                            wml.tag.column {
                                wml.tag.toggle_button {
                                    id = "persistent_seed"
                                }
                            },
                            wml.tag.column {
                                wml.tag.button {
                                    label = "Right"
                                }
                            }
                        }
                    }
                }
            },
            wml.tag.row {
                wml.tag.column {
                    wml.tag.button {
                        id = "ok",
                        label = _"OK"
                    }
                }
            }
        }
    }
    local function preshow(dialog)
        local function evaluate()
            IrdyaMapGen.seed = tostring(dialog.seed.value)
            IrdyaMapGen.persistent_seed = (dialog.persistent_seed.text == 1)
        end

        -- this is a button, so we use on_button_click, not on_left_click
        dialog.ok.on_button_click = evaluate
        dialog.persistent_seed.selected = true
        local env = {temp = 5}
        gui.show_lua_console(env)
        -- dialog.gold_sl.on_modified = function()
        --     dialog.gold_tb.text = tostring(dialog.gold_sl.value)
        -- end
    end
    gui.show_dialog(dialogDefinition,preshow)
end




local _ = wesnoth.textdomain "wesnoth"

local function show_prefs_dialog()

    -- ── Page definitions (one per distinct layout) ────────────────────────

    -- Page type "display": title + one toggle + description
    local page_def_display = wml.tag.page_definition {
        id = "display",
        wml.tag.row {
            wml.tag.column {
                horizontal_grow = true,
                vertical_grow = true,
                border = "all", border_size = 5,
                wml.tag.grid {
                    wml.tag.row {
                        wml.tag.column {
                            horizontal_grow = true,
                            wml.tag.label { id = "page_title", definition = "title" }
                        }
                    },
                    wml.tag.row {
                        wml.tag.column {
                            horizontal_grow = true,
                            wml.tag.toggle_button {
                                id = "display_fullscreen",
                                label = "Fullscreen mode",
                            }
                        }
                    },
                    wml.tag.row {
                        wml.tag.column {
                            horizontal_grow = true,
                            vertical_grow = true,
                            wml.tag.scroll_label {
                                id = "page_desc",
                                use_markup = true,
                            }
                        }
                    },
                }
            }
        }
    }

    -- Page type "audio": title + TWO toggles + description
    local page_def_audio = wml.tag.page_definition {
        id = "audio",
        wml.tag.row {
            wml.tag.column {
                horizontal_grow = true,
                vertical_grow = true,
                border = "all", border_size = 5,
                wml.tag.grid {
                    wml.tag.row {
                        wml.tag.column {
                            horizontal_grow = true,
                            wml.tag.label { id = "page_title", definition = "title" }
                        }
                    },
                    wml.tag.row {
                        wml.tag.column {
                            horizontal_grow = true,
                            wml.tag.toggle_button {
                                id = "audio_music",
                                label = "Enable music",
                            }
                        }
                    },
                    wml.tag.row {
                        wml.tag.column {
                            horizontal_grow = true,
                            wml.tag.toggle_button {
                                id = "audio_sfx",
                                label = "Enable sound effects",
                            }
                        }
                    },
                    wml.tag.row {
                        wml.tag.column {
                            horizontal_grow = true,
                            vertical_grow = true,
                            wml.tag.scroll_label {
                                id = "page_desc",
                                use_markup = true,
                            }
                        }
                    },
                }
            }
        }
    }

    -- Page type "gameplay": title + slider + description
    local page_def_gameplay = wml.tag.page_definition {
        id = "gameplay",
        wml.tag.row {
            wml.tag.column {
                horizontal_grow = true,
                vertical_grow = true,
                border = "all", border_size = 5,
                wml.tag.grid {
                    wml.tag.row {
                        wml.tag.column {
                            horizontal_grow = true,
                            wml.tag.label { id = "page_title", definition = "title" }
                        }
                    },
                    wml.tag.row {
                        wml.tag.column {
                            horizontal_grow = true,
                            wml.tag.label { label = "Difficulty" }
                        }
                    },
                    wml.tag.row {
                        wml.tag.column {
                            horizontal_grow = true,
                            wml.tag.slider {
                                id = "gameplay_difficulty",
                                minimum_value = 1,
                                maximum_value = 5,
                                step_size = 1,
                            }
                        }
                    },
                    wml.tag.row {
                        wml.tag.column {
                            horizontal_grow = true,
                            vertical_grow = true,
                            wml.tag.scroll_label {
                                id = "page_desc",
                                use_markup = true,
                            }
                        }
                    },
                }
            }
        }
    }

    -- ── Left listbox ──────────────────────────────────────────────────────

    local left_listbox = wml.tag.listbox {
        id = "groups",
        wml.tag.list_definition {
            wml.tag.row {
                wml.tag.column {
                    horizontal_grow = true,
                    wml.tag.toggle_panel {
                        wml.tag.grid {
                            wml.tag.row {
                                wml.tag.column {
                                    horizontal_grow = true,
                                    border = "all", border_size = 5,
                                    wml.tag.label { id = "group_name" }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    -- ── Right multi_page (all three page types registered) ────────────────

    local right_multipages = wml.tag.multi_page {
        id = "details",
        page_def_display,
        page_def_audio,
        page_def_gameplay,
    }

    -- ── Dialog definition ─────────────────────────────────────────────────

    local dialogDefinition = {
        wml.tag.tooltip { id = "tooltip_large" },
        wml.tag.helptip { id = "tooltip_large" },
        wml.tag.grid {

            -- Title row (1 column)
            wml.tag.row {
                grow_factor = 0,
                wml.tag.column {
                    horizontal_grow = true,
                    border = "all", border_size = 5,
                    wml.tag.label {
                        definition = "title",
                        label = "Preferences",
                    }
                }
            },

            -- Main row (1 column → sub-grid with left + right columns)
            wml.tag.row {
                grow_factor = 1,
                wml.tag.column {
                    horizontal_grow = true,
                    vertical_grow = true,
                    wml.tag.grid {
                        wml.tag.row {
                            grow_factor = 1,
                            -- Left: natural width, stays fixed
                            wml.tag.column {
                                grow_factor = 0,
                                vertical_grow = true,
                                border = "all", border_size = 5,
                                left_listbox,
                            },
                            -- Right: takes all remaining horizontal space
                            wml.tag.column {
                                grow_factor = 1,
                                horizontal_grow = true,
                                vertical_grow = true,
                                border = "all", border_size = 5,
                                right_multipages,
                            },
                        }
                    }
                }
            },

            -- Footer row (1 column → sub-grid for buttons)
            wml.tag.row {
                grow_factor = 0,
                wml.tag.column {
                    horizontal_alignment = "right",
                    wml.tag.grid {
                        wml.tag.row {
                            wml.tag.column {
                                border = "all", border_size = 5,
                                wml.tag.button { id = "ok",     label = _"OK"     }
                            },
                            wml.tag.column {
                                border = "all", border_size = 5,
                                wml.tag.button { id = "cancel", label = _"Cancel" }
                            }
                        }
                    }
                }
            },
        }
    }

    -- ── Data ──────────────────────────────────────────────────────────────
    -- Each group declares which page_definition type it uses and its defaults.

    local groups = {
        {
            name      = "Display",
            page_type = "display",
            title     = "Display Settings",
            desc      = "Configure <b>resolution</b> and fullscreen options.",
            defaults  = { display_fullscreen = false },
        },
        {
            name      = "Audio",
            page_type = "audio",
            title     = "Audio Settings",
            desc      = "Configure <b>music</b> and sound effects independently.",
            defaults  = { audio_music = true, audio_sfx = true },
        },
        {
            name      = "Gameplay",
            page_type = "gameplay",
            title     = "Gameplay Settings",
            desc      = "Set the <b>difficulty</b> level from 1 (easiest) to 5 (hardest).",
            defaults  = { gameplay_difficulty = 3 },
        },
    }

    local index_map = {}  -- listbox row index → multi_page page index

    -- ── preshow ───────────────────────────────────────────────────────────

    local function preshow(dialog)
        local lb      = dialog.groups
        local details = dialog.details

        for i, group in ipairs(groups) do
            -- Add left-side listbox row
            local item = lb:add_item()
            item.group_name.label = group.name

            -- Add right-side page of the matching type
            local page = details:add_item_of_type(group.page_type)
            page.page_title.label = group.title
            page.page_desc.label  = group.desc

            -- Set page-type-specific widget defaults
            local d = group.defaults
            if group.page_type == "display" then
                page.display_fullscreen.selected = d.display_fullscreen
            elseif group.page_type == "audio" then
                page.audio_music.selected = d.audio_music
                page.audio_sfx.selected   = d.audio_sfx
            elseif group.page_type == "gameplay" then
                page.gameplay_difficulty.value = d.gameplay_difficulty
            end

            -- Remember which page number belongs to this listbox row
            index_map[i] = details.item_count
        end

        -- Start on first group
        lb.selected_index      = 1
        details.selected_index = index_map[1]

        -- Switch page whenever the user clicks a different group
        lb.on_modified = function()
            local page_num = index_map[lb.selected_index]
            if page_num then
                details.selected_index = page_num
            end
        end
    end

    -- ── postshow ──────────────────────────────────────────────────────────

    local result = {}

    local function postshow(dialog)
        local details = dialog.details

        -- Walk every page to read back its widget values
        for i, group in ipairs(groups) do
            details.selected_index = index_map[i]
            local r = {}

            if group.page_type == "display" then
                r.fullscreen = details.display_fullscreen.selected
            elseif group.page_type == "audio" then
                r.music = details.audio_music.selected
                r.sfx   = details.audio_sfx.selected
            elseif group.page_type == "gameplay" then
                r.difficulty = details.gameplay_difficulty.value
            end

            result[group.name] = r
        end
    end

    -- ── Show ──────────────────────────────────────────────────────────────

    local retval = gui.show_dialog(dialogDefinition, preshow, postshow)

    if retval == -1 then
        -- result["Display"].fullscreen  → bool
        -- result["Audio"].music         → bool
        -- result["Audio"].sfx           → bool
        -- result["Gameplay"].difficulty → number 1–5
        return result
    else
        return nil
    end
end

show_prefs_dialog()