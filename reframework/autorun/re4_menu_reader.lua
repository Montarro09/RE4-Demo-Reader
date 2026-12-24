-- re4_menu_reader.lua  v4.3, 23 de diciembre de 2026
-- Primer prototipo hablado de menus para RE4 Remake / Chainsaw Demo.
-- Basado en los volcados reales de Enrique: el texto interno se lee con
-- get_Message y la seleccion con get_Selected / get_SelectedIndex.
--
-- Este script NO habla por si solo: escribe cada anuncio en
-- reframework/data/re4_speech.txt y el programa acompanante
-- re4_voice.py lo lee y lo dice con la voz de Windows.
-- Solo observa; no pulsa botones ni cambia valores.

local sdk = sdk
local re = re
local fs = fs
local log = log
local reframework = reframework

local TAG = "[RE4 Lector Menus] "
local SPEECH_FILE = "re4_speech.txt"
local seq = (os and os.time and os.time()) or 0
local last_signature = ""
local pending_signature = ""
local pending_count = 0
local last_screen = ""
local last_by_screen = {}
local known_elements = {}
local frame_count = 0

local function now()
    if os and os.clock then
        local ok, t = pcall(os.clock)
        if ok and type(t) == "number" then return t end
    end
    return 0
end

local function safe_call(obj, method, ...)
    if obj == nil then return false, nil end
    local ok, result = pcall(obj.call, obj, method, ...)
    return ok, result
end

local function type_name_of(obj)
    if obj == nil then return "" end
    local ok, td = pcall(function() return obj:get_type_definition() end)
    if ok and td ~= nil then
        local ok2, name = pcall(function() return td:get_full_name() end)
        if ok2 and name ~= nil then return tostring(name) end
    end
    return ""
end

-- Etiquetas de respaldo para claves <REF ...> conocidas en los volcados.
local REF_LABELS = {
    ["Dev1_Term_Menu_StartMenu_Options"] = "Opciones",
    ["Dev1_Term_StoreAndDLC_StoreName_PC"] = "Tienda",
    ["Dev1_Term_StoreAndDLC_GoStoreConfirm_PC"] = "¿Ir a la tienda?",
    ["Dev1_Term_HUD_HowTo_OK_01"] = "Aceptar",
    ["Dev1_Term_Menu_GameSetting_AimAssist"] = "Asistencia al apuntar",
    ["Dev1_Term_Menu_Controls_ControllerVibration_XB1"] = "Vibración del mando",
    ["Dev1_Term_Menu_Controls_MouseClickInvert"] = "Invertir clic del ratón",
    ["Dev1_Term_Menu_Controls_MouseWheelInvert"] = "Invertir rueda del ratón",
    ["Dev1_Term_Menu_Controls_FixMouseCursor"] = "Fijar cursor del ratón",
    ["Dev1_Term_Menu_ControllerSetting_ControlType"] = "Tipo de control",
    ["Dev1_Term_Menu_ControllerSetting_RunType"] = "Tipo de carrera",
}

local msg_type = nil
local msg_get = nil
local msg_guid_by_name = nil
pcall(function()
    msg_type = sdk.find_type_definition("via.gui.message")
    msg_get = msg_type:get_method("get(System.Guid)")
    msg_guid_by_name = msg_type:get_method("getGuidByName(System.String)")
end)

local function resolve_message_id(id)
    if id == nil or msg_get == nil then return nil end
    local ok, result = pcall(function() return msg_get:call(nil, id) end)
    if ok and result ~= nil and tostring(result) ~= "" then return tostring(result) end
    return nil
end

local function clean_text(text)
    if text == nil then return nil end
    text = tostring(text)
    -- Resolver claves <REF clave> conocidas; las desconocidas se quitan.
    for _ = 1, 3 do
        local replaced
        text, replaced = text:gsub("<REF%s+([%w_]+)>", function(key)
            if msg_guid_by_name ~= nil then
                local ok_g, guid = pcall(function() return msg_guid_by_name:call(nil, key) end)
                if ok_g and guid ~= nil then
                    local resolved = resolve_message_id(guid)
                    if resolved ~= nil then return resolved end
                end
            end
            if REF_LABELS[key] then return REF_LABELS[key] end
            return key:match("([^_]+)$") or key
        end)
        if replaced == 0 then break end
    end
    -- Quitar etiquetas de iconos y cualquier otra etiqueta <...>.
    text = text:gsub("<[^>]*>", " ")
    text = text:gsub("%s+", " ")
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    if text == "はい" then return "Sí" end
    if text == "いいえ" then return "No" end
    if text == "" then return nil end
    return text
end

local function speak(text)
    text = clean_text(text)
    if text == nil then return end
    seq = seq + 1
    local ok = pcall(function()
        fs.write(SPEECH_FILE, tostring(seq) .. "|" .. text)
        return true
    end)
    log.info(TAG .. "anuncio " .. seq .. ": " .. text .. " ok=" .. tostring(ok))
end

-- Recoge controles del arbol en una lista plana con su padre.
local function collect(control, parent, acc, seen, budget)
    if control == nil or budget.count <= 0 then return end
    local ok_addr, addr = pcall(function() return control:get_address() end)
    local key = ok_addr and tostring(addr) or tostring(control)
    if seen[key] then return end
    seen[key] = true
    budget.count = budget.count - 1
    table.insert(acc, { control = control, parent = parent })
    local ok_child, child = safe_call(control, "get_Child")
    if ok_child and child ~= nil then
        collect(child, control, acc, seen, budget)
    end
    local ok_next, nxt = safe_call(control, "get_Next")
    if ok_next and nxt ~= nil then
        collect(nxt, parent, acc, seen, budget)
    end
end

local function control_name(control)
    local ok, name = safe_call(control, "get_Name")
    if ok and name ~= nil then return tostring(name) end
    return ""
end

local function control_message(control)
    local ok_id, mid = safe_call(control, "get_MessageId")
    if ok_id and mid ~= nil then
        local resolved = resolve_message_id(mid)
        if resolved ~= nil then return clean_text(resolved) end
    end
    local ok, msg = safe_call(control, "get_Message")
    if ok and msg ~= nil then return clean_text(msg) end
    return nil
end

local function is_visible(control)
    local ok, vis = safe_call(control, "get_Visible")
    if ok and vis ~= nil then return vis and true or false end
    return true
end

-- Busca el primer texto legible dentro de un subarbol.
local function first_text_in(control)
    local acc = {}
    collect(control, nil, acc, {}, { count = 200 })
    for _, item in ipairs(acc) do
        local t = type_name_of(item.control)
        if t == "via.gui.Text" or t == "via.gui.MaterialText" then
            local msg = control_message(item.control)
            if msg ~= nil then return msg end
        end
    end
    return nil
end

local SCREEN_NAMES = {
    InitLanguageSettingGuiBehavior = "Selección de idioma",
    ScreenAreaSettingGuiBehavior = "Área de pantalla",
    RENETConfirmGuiBehavior = "Confirmación de RE NET",
    TitleAnimGuiBehavior = "Pantalla de título",
    MainMenuGuiBehavior = "Menú principal",
    StoryMenuGuiBehavior = "Menú de historia",
    OptionBehavior = "Opciones",
    GeneralDialogGuiBehavior = "Diálogo",
}

local function analyze_element(game_object)
    -- Nombre de pantalla segun la clase de comportamiento.
    local screen = nil
    local option_tab = nil
    local option_value = nil
    local option_behavior = nil
    local ok_comps, comps = safe_call(game_object, "get_Components")
    if ok_comps and comps ~= nil then
        local ok_elems, elems = pcall(function() return comps:get_elements() end)
        if ok_elems and elems ~= nil then
            for _, comp in ipairs(elems) do
                local t = type_name_of(comp)
                local short = t:match("([^%.]+)$") or t
                if SCREEN_NAMES[short] then
                    screen = SCREEN_NAMES[short]
                end
                if short == "OptionBehavior" then
                    option_behavior = comp
                    local ok_f, tab_ctrl = pcall(function()
                        return comp:get_field("<MainTabControl>k__BackingField")
                    end)
                    if ok_f and tab_ctrl ~= nil then
                        local ok_i, tab_idx = safe_call(tab_ctrl, "get_SelectedTabIndex")
                        local tabs = { "Controles", "Cámara", "Pantalla", "Gráficos",
                                       "Idioma", "Sonido", "Accesibilidad", "Servidor" }
                        if ok_i and tab_idx ~= nil then
                            option_tab = tabs[tonumber(tab_idx) + 1]
                        end
                    end
                end
            end
        end
    end
    if screen == nil then
        -- Guias de botones, cursor y fondos no se anuncian.
        local ok_comps2, comps2 = safe_call(game_object, "get_Components")
        if ok_comps2 and comps2 ~= nil then
            local ok_e2, elems2 = pcall(function() return comps2:get_elements() end)
            if ok_e2 and elems2 ~= nil then
                for _, comp in ipairs(elems2) do
                    local short = (type_name_of(comp):match("([^%.]+)$") or "")
                    if short == "GeneralGuideGuiBehavior"
                        or short == "MouseCursorGuiBehavior"
                        or short == "InGameMenuBackgroundGuiBehavior"
                        or short == "DemoAnnounceGuiBehavior" then
                        return nil
                    end
                end
            end
        end
        screen = "Ventana"
    end

    local ok_type, gui_type = pcall(function() return sdk.typeof("via.gui.GUI") end)
    if not ok_type or gui_type == nil then return nil end
    local ok_gui, gui = safe_call(game_object, "getComponent(System.Type)", gui_type)
    if not ok_gui or gui == nil then return nil end
    local ok_view, view = safe_call(gui, "get_View")
    if not ok_view or view == nil then return nil end

    local acc = {}
    collect(view, nil, acc, {}, { count = 800 })

    local header = nil
    local option_item_texts = {}
    local detail_text = nil
    local selected_text = nil
    local selected_index = nil
    local dialog_text = nil

    for _, item in ipairs(acc) do
        local control = item.control
        local name = control_name(control)
        local t = type_name_of(control)
        if name == "m_detail" or name == "m_guide_text" then
            local m = control_message(control)
            if m ~= nil and #m > 10 then detail_text = m end
        end
        if name == "m_header" then
            header = control_message(control) or header
        end
        if name == "sl_option1" then
            local ok_si, sel_item = safe_call(control, "get_SelectedItem")
            if ok_si and sel_item ~= nil then
                local sub_acc = {}
                collect(sel_item, nil, sub_acc, {}, { count = 200 })
                for _, sub in ipairs(sub_acc) do
                    local st = type_name_of(sub.control)
                    if st == "via.gui.Text" or st == "via.gui.MaterialText" then
                        local m = control_message(sub.control)
                        if m ~= nil then table.insert(option_item_texts, m) end
                    end
                end
            end
        end
        if name == "sl_tab" then
            local ok_t, tab_idx = safe_call(control, "get_SelectedIndex")
            local tabs = { "Controles", "Cámara", "Pantalla", "Gráficos",
                           "Idioma", "Sonido", "Accesibilidad", "Servidor" }
            if ok_t and tab_idx ~= nil then
                option_tab = tabs[tonumber(tab_idx) + 1] or option_tab
            end
        end
        if t == "via.gui.ScrollList" or t == "via.gui.SimpleList" then
            local ok_idx, idx = safe_call(control, "get_SelectedIndex")
            if ok_idx and idx ~= nil and is_visible(control) then
                if name == "sl_btn" or name == "sl_option1" or name == "sl_content" then
                    selected_index = tostring(idx)
                elseif selected_index == nil then
                    selected_index = tostring(idx)
                end
            end
        end
        if t == "via.gui.SelectItem" then
            local ok_sel, sel = safe_call(control, "get_Selected")
            if ok_sel and sel then
                local txt = first_text_in(control)
                if txt ~= nil then selected_text = txt end
            end
        end
        if screen == "Diálogo" and dialog_text == nil then
            if t == "via.gui.Text" or t == "via.gui.MaterialText" then
                local msg = control_message(control)
                if msg ~= nil and #msg > 3 then dialog_text = msg end
            end
        end
    end

    local announcement = nil
    if screen == "Pantalla de título" then
        local has_pad = false
        for _, singleton_name in ipairs({ "via.hid.GamePadManager", "via.hid.PadManager" }) do
            local ok_s, mgr = pcall(function() return sdk.get_managed_singleton(singleton_name) end)
            if ok_s and mgr ~= nil then
                for _, method in ipairs({ "get_PadCount", "get_Count", "get_ConnectedCount" }) do
                    local ok_c, count = safe_call(mgr, method)
                    if ok_c and tonumber(count) ~= nil and tonumber(count) > 0 then
                        has_pad = true
                    end
                end
            end
        end
        if has_pad then
            announcement = "Resident Evil 4. Chainsaw Demo. Pulsa A o X en el mando para iniciar el juego"
        else
            announcement = "Resident Evil 4. Chainsaw Demo. Pulsa Enter o Espacio para iniciar el juego"
        end
    end
    if screen:sub(1, 8) == "Opciones" and header ~= nil then
        announcement = header
        if option_value ~= nil then
            announcement = announcement .. ": " .. option_value
        end
    elseif screen == "Diálogo" and dialog_text ~= nil then
        local choice = selected_text
        if selected_index == "0" then choice = "Sí"
        elseif selected_index == "1" then choice = "No" end
        announcement = dialog_text
        if choice ~= nil then announcement = announcement .. " " .. choice end
    elseif selected_text ~= nil then
        announcement = selected_text
    elseif dialog_text ~= nil then
        announcement = dialog_text
    elseif header ~= nil then
        announcement = header
    end
    if announcement == nil then
        for _, item in ipairs(acc) do
            local t = type_name_of(item.control)
            if (t == "via.gui.Text" or t == "via.gui.MaterialText")
                and is_visible(item.control) then
                local msg = control_message(item.control)
                if msg ~= nil and #msg > 2 then
                    announcement = msg
                    break
                end
            end
        end
    end
    if announcement == nil then return nil end

    if option_behavior ~= nil then
        local stage = "inicio"
        local sel_debug = nil
        local msgs_debug = nil
        local ok_o, caption, value, real_idx = pcall(function()
            stage = "sub"
            local sub = option_behavior:get_field("<SubMenuControl>k__BackingField")
            stage = "list"
            local list = sub:get_field("CurrMenuList")
            stage = "idx"
            local idx = tonumber(selected_index)
            if list == nil or idx == nil or idx < 0 then return nil end
            stage = "row"
            local items = list:get_field("_items")
            local elems = items:get_elements()
            stage = "row elems=" .. tostring(elems and #elems or nil)
            local row = nil
            pcall(function() row = list:call("get_Item", idx) end)
            if row == nil and elems ~= nil then
                for i = idx + 1, #elems do
                    if elems[i] ~= nil then row = elems[i] break end
                end
            end
            if row == nil then return nil end
            if row == nil then return nil end
            local cap = nil
            local ok_c, cap_id = pcall(function() return row:call("get_CaptionMsgID") end)
            if ok_c and cap_id ~= nil then cap = clean_text(resolve_message_id(cap_id)) end
            local val = nil
            local row_type = type_name_of(row)
            if row_type:find("Slider") then
                local cur = tonumber(row:get_field("CurrentStep"))
                local max = tonumber(row:get_field("MaxStep"))
                if cur ~= nil and max ~= nil and max > 0 then
                    val = tostring(math.floor(cur * 100 / max + 0.5)) .. " por ciento"
                elseif cur ~= nil then
                    val = tostring(cur)
                end
            else
                local sel = nil
                pcall(function() sel = row:call("get_SelectedIdx") end)
                if sel == nil then
                    pcall(function() sel = row:get_field("<SelectedIdx>k__BackingField") end)
                end
                sel_debug = sel
                if sel ~= nil then
                    pcall(function()
                        local ids = row:call("get_MessageIDs")
                        if ids ~= nil then
                            val = clean_text(resolve_message_id(ids:get_elements()[sel + 1]))
                        end
                    end)
                    if val == nil then
                        pcall(function()
                            local ms = row:get_field("<Messages>k__BackingField")
                            if ms ~= nil then
                                local elems_ms = ms:get_elements()
                                msgs_debug = tostring(elems_ms and #elems_ms or nil)
                                    .. "/" .. type(elems_ms and elems_ms[sel + 1])
                                local elem = elems_ms[sel + 1]
                                if type(elem) == "string" then
                                    val = clean_text(elem)
                                elseif elem ~= nil then
                                    local ok_ts, ts = pcall(function() return elem:call("ToString") end)
                                    if ok_ts and type(ts) == "string" then
                                        val = clean_text(ts)
                                    else
                                        val = clean_text(tostring(elem))
                                    end
                                end
                            end
                        end)
                    end
                    if val == nil then
                        pcall(function()
                            local ids = row:get_field("<MessageIDs>k__BackingField")
                            if ids ~= nil then
                                val = clean_text(resolve_message_id(ids:get_elements()[sel + 1]))
                            end
                        end)
                    end
                end
            end
            if val == nil then
                pcall(function()
                    local v = option_behavior:call("get_CurrSelectOptionValue")
                    if v ~= nil and tonumber(v) == nil then
                        val = clean_text(v) or tostring(v)
                    end
                end)
            end
            stage = row_type .. " sel=" .. tostring(sel_debug)
                .. " msgs=" .. tostring(msgs_debug)
            return cap, val, idx
        end)
        if not ok_o then
            pcall(function() fs.write("re4_reader_error.txt", tostring(caption)) end)
        end
        if ok_o then
            if caption ~= nil and caption ~= "" then header = caption end
            option_value = value
            if real_idx ~= nil then selected_index = tostring(real_idx) end
        end
        pcall(function()
            local prev = ""
            local ok_r, old = pcall(function() return fs.read("re4_reader_debug.txt") end)
            if ok_r and old ~= nil then prev = tostring(old) .. "\n" end
            if #prev > 4000 then prev = prev:sub(-2000) end
            fs.write("re4_reader_debug.txt", prev
                .. "indice=" .. tostring(selected_index)
                .. " encabezado=" .. tostring(header)
                .. " valor=" .. tostring(option_value)
                .. " textos=" .. table.concat(option_item_texts, " | ")
                .. " ok=" .. tostring(ok_o)
                .. " etapa=" .. tostring(stage))
        end)
    end
    if option_tab ~= nil then screen = "Opciones, " .. option_tab end
    if option_value ~= nil and header ~= nil
        and (option_value == "Sí" or option_value == "No")
        and (header:find("Resolución") or header:find("Frecuencia")
            or header:find("Configuraciones") or header:find("Modo de pantalla")
            or header:find("Fotogramas")) then
        option_value = nil
    end
    if option_value ~= nil and header ~= nil
        and not header:lower():find("idioma")
        and (option_value:find("Español") or option_value:find("English")
            or option_value:find("Latino")) then
        option_value = nil
    end
    if header == "Normal" or header == "Al apuntar"
        or header == "Vista en detalle" then
        for i = 1, #option_item_texts do
            local t = option_item_texts[i]
            if t:find("%(control%)") or t:find("%(ratón%)")
                or t:find("Invertir") or t:find("Velocidad")
                or t:find("Aceleración") then
                announcement = t .. ", " .. announcement
                break
            end
        end
    end
    if option_value ~= nil and announcement ~= nil
        and not announcement:find(": " .. option_value, 1, true) then
        announcement = announcement .. ": " .. option_value
    end
    if detail_text ~= nil and announcement ~= nil then
        announcement = announcement .. ". " .. detail_text
    end
    local signature = screen .. "|" .. tostring(selected_index)
        .. "|" .. announcement .. "|" .. tostring(option_value)
    local priority = 0
    if screen == "Diálogo" then priority = 3
    elseif screen == "Menú principal" or screen == "Menú de historia" then priority = 2
    elseif screen:sub(1, 8) == "Opciones" then priority = 1 end
    return signature, screen, announcement, priority
end

re.on_pre_gui_draw_element(function(element, context)
    local ok, game_object = safe_call(element, "get_GameObject")
    if ok and game_object ~= nil then
        known_elements[game_object] = now()
    end
    return true
end)

re.on_frame(function()
    frame_count = frame_count + 1
    -- Revisar unas 10 veces por segundo basta para menus.
    if frame_count % 6 ~= 0 then return end
    local t = now()
    local best = nil
    for game_object, seen_at in pairs(known_elements) do
        if t - seen_at > 2 then
            known_elements[game_object] = nil
        else
            local ok, signature, screen, announcement, priority = pcall(analyze_element, game_object)
            if ok and signature ~= nil and signature ~= last_by_screen[screen] then
                if best == nil or priority > best.priority then
                    best = { signature = signature, screen = screen,
                             announcement = announcement, priority = priority }
                end
            end
        end
    end
    local present = {}
    for game_object, seen_at in pairs(known_elements) do
        if t - seen_at <= 2 then
            local ok2, sig2, screen2 = pcall(analyze_element, game_object)
            if ok2 and screen2 ~= nil then present[screen2] = true end
        end
    end
    for screen_name in pairs(last_by_screen) do
        if not present[screen_name] then
            last_by_screen[screen_name] = nil
            if last_screen == screen_name then last_screen = "" end
        end
    end
    if best ~= nil then
        last_by_screen[best.screen] = best.signature
        last_signature = best.signature
        if best.screen ~= last_screen then
            last_screen = best.screen
            speak(best.screen .. ". " .. best.announcement)
        else
            speak(best.announcement)
        end
    end
end)

re.on_draw_ui(function()
    if imgui.tree_node("RE4 Lector de Menús v4.3") then
        imgui.text("Anuncia la opcion seleccionada en re4_speech.txt")
        imgui.text("Ultima firma: " .. last_signature)
        if imgui.button("Repetir anuncio") then
            last_signature = ""
        end
        imgui.tree_pop()
    end
end)

speak("Lector de menús listo")
log.info(TAG .. "cargado")
