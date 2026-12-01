-- WezTerm config mirroring ~/.config/ghostty/config.ghostty and ~/.config/alacritty/alacritty.toml.
-- Where the two disagree, Ghostty (the Hyprland default terminal) wins; the Alacritty value is noted.
local wezterm = require("wezterm")
local act = wezterm.action
-- Plain table, not wezterm.config_builder(): the builder validates every assignment
-- (~10 ms each here, and the config is evaluated several times per launch), which made
-- a cold start ~620 ms instead of ~170 ms. Trade-off: misspelled keys are silently ignored.
local config = {}

---------------------------------------------------------------------------
-- Colours: read the Noctalia-generated Ghostty theme at load time, so a
-- Noctalia theme switch is picked up automatically (the file is watched).
-- Fallback values = the current Tokyo Night palette.
---------------------------------------------------------------------------
local theme_file = wezterm.home_dir .. "/.config/ghostty/themes/noctalia"

local function load_noctalia()
    local c = {
        foreground = "#c0caf5",
        background = "#1a1b26",
        cursor_bg = "#c0caf5",
        cursor_fg = "#1a1b26",
        cursor_border = "#c0caf5",
        selection_fg = "#c0caf5",
        selection_bg = "#283457",
        ansi = { "#15161e", "#f7768e", "#9ece6a", "#e0af68", "#7aa2f7", "#bb9af7", "#7dcfff", "#a9b1d6" },
        brights = { "#414868", "#f7768e", "#9ece6a", "#e0af68", "#7aa2f7", "#bb9af7", "#7dcfff", "#c0caf5" },
    }
    local f = io.open(theme_file, "r")
    if not f then
        return c
    end
    for line in f:lines() do
        local key, val = line:match("^%s*([%w%-]+)%s*=%s*(.-)%s*$")
        if key == "palette" then
            local idx, col = val:match("^(%d+)%s*=%s*(#%x+)")
            idx = tonumber(idx)
            if idx and idx < 8 then
                c.ansi[idx + 1] = col
            elseif idx and idx < 16 then
                c.brights[idx - 7] = col
            end
        elseif key == "background" then
            c.background = val
        elseif key == "foreground" then
            c.foreground = val
        elseif key == "cursor-color" then
            c.cursor_bg, c.cursor_border = val, val
        elseif key == "cursor-text" then
            c.cursor_fg = val
        elseif key == "selection-background" then
            c.selection_bg = val
        elseif key == "selection-foreground" then
            c.selection_fg = val
        end
    end
    f:close()
    return c
end

local colors = load_noctalia()
-- Search-match colours from the Alacritty Noctalia theme.
colors.compose_cursor = colors.brights[5]
colors.copy_mode_active_highlight_bg = { Color = colors.ansi[5] }
colors.copy_mode_active_highlight_fg = { Color = "#24283b" }
colors.copy_mode_inactive_highlight_bg = { Color = colors.ansi[3] }
colors.copy_mode_inactive_highlight_fg = { Color = "#24283b" }
colors.quick_select_label_bg = { Color = colors.ansi[6] }
colors.quick_select_label_fg = { Color = "#24283b" }
-- Tab bar (only shown with 2+ tabs) in theme colours.
colors.tab_bar = {
    background = colors.background,
    active_tab = { bg_color = colors.selection_bg, fg_color = colors.foreground },
    inactive_tab = { bg_color = colors.background, fg_color = colors.brights[1] },
    inactive_tab_hover = { bg_color = colors.ansi[1], fg_color = colors.foreground },
    new_tab = { bg_color = colors.background, fg_color = colors.brights[1] },
    new_tab_hover = { bg_color = colors.ansi[1], fg_color = colors.foreground },
}
config.colors = colors
wezterm.add_to_config_reload_watch_list(theme_file)
config.automatically_reload_config = true -- live_config_reload

---------------------------------------------------------------------------
-- Font: UW Ttyp0 bitmap + Ttyp0 Arabic fallback (same as Ghostty's font-family list).
-- 10pt = 13px Ttyp0 strike (visually matches Ghostty/Alacritty).
--
-- WezTerm rescales bitmap fallback glyphs by primary_cell_height /
-- fallback_cell_height, so the Arabic font (~/Projects/ttyp0-arabic) publishes a
-- strike for every ttyp0 size 11-18 with ttyp0's exact line metrics; 11-14 carry
-- the 15px bitmaps. Result: scale 1.0, native pixels, same as Ghostty/Alacritty.
-- Other variants: "Ttyp0 Arabic {Tall,Curvy Tall,Curvy Tall 2,Unifont}".
---------------------------------------------------------------------------
config.font = wezterm.font_with_fallback({
    "Ttyp0 OTB", -- OTB build of UW Ttyp0
    "Ttyp0 Arabic Unifont Tall",
})
config.font_size = 10.0
config.line_height = 1.1
config.bold_brightens_ansi_colors = "No" -- Ghostty default (Alacritty: bright + regular weight)
config.warn_about_missing_glyphs = false
-- Ghostty adjust-box-thickness / adjust-underline-thickness -2 => 1px lines, like Alacritty.
config.underline_thickness = "1px"
config.cursor_thickness = "2px"

---------------------------------------------------------------------------
-- BiDi: WezTerm's native engine (no bicon; bicon would reorder twice).
-- HarfBuzz does Arabic joining using the font's GSUB table.
---------------------------------------------------------------------------
config.bidi_enabled = true
config.bidi_direction = "LeftToRight" -- detect paragraph direction, LTR if no strong char

---------------------------------------------------------------------------
-- Shell
---------------------------------------------------------------------------
config.default_prog = { "/bin/zsh", "-l" }
config.term = "xterm-256color"

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
config.window_background_opacity = 0.8                               -- background only; text stays opaque
config.window_decorations =
"NONE"                                                               -- Hyprland draws no title bars; avoid WezTerm's own CSD bar
config.window_padding = { left = 2, right = 2, top = 2, bottom = 2 } -- Ghostty default 2px
config.initial_cols = 100
config.initial_rows = 30
config.adjust_window_size_when_changing_font_size = false
config.window_close_confirmation = "NeverPrompt" -- confirm-close-surface = false
config.audible_bell = "Disabled"
config.check_for_updates = false

---------------------------------------------------------------------------
-- Desktop notifications (OSC 9 / OSC 777 -> D-Bus), e.g. from
-- ~/.config/zsh/notify-on-finish.zsh.
-- AlwaysShow because WezTerm doesn't see focus loss under Hyprland, so the
-- Suppress* modes drop every notification; the zsh hook does the focus check.
---------------------------------------------------------------------------
config.notification_handling = "AlwaysShow"

-- Tabs: hidden unless there is more than one (like Ghostty/Alacritty: no tab bar by default).
config.enable_tab_bar = true
config.hide_tab_bar_if_only_one_tab = true
config.use_fancy_tab_bar = false
config.tab_bar_at_bottom = false
config.show_new_tab_button_in_tab_bar = false

-- Inactive panes: don't dim (Hyprland dims the whole unfocused window).
config.inactive_pane_hsb = { saturation = 1.0, brightness = 1.0 }

---------------------------------------------------------------------------
-- Cursor (Ghostty default: blinking block, hollow when unfocused).
-- For Alacritty's look use "SteadyUnderline".
---------------------------------------------------------------------------
config.default_cursor_style = "BlinkingBlock"
config.cursor_blink_rate = 600
config.cursor_blink_ease_in = "Constant"
config.cursor_blink_ease_out = "Constant"
config.animation_fps = 1 -- no blink fade animation

---------------------------------------------------------------------------
-- Scrolling / mouse / selection
---------------------------------------------------------------------------
config.scrollback_lines = 10000
config.hide_mouse_cursor_when_typing = true
config.selection_word_boundary = ",│`|:\"' ()[]{}<>\t"
config.mouse_bindings = {
    -- Middle click pastes PRIMARY (default, kept explicit). Select-to-copy goes to PRIMARY, like Ghostty.
    { event = { Down = { streak = 1, button = "Middle" } }, mods = "NONE", action = act.PasteFrom("PrimarySelection") },
}

---------------------------------------------------------------------------
-- Keys (Alacritty bindings; the rest are WezTerm defaults that already match:
-- Ctrl+Shift+C/V copy/paste, Ctrl+Shift+F search, Shift+PgUp/PgDn scroll,
-- Ctrl+0/+/- font size, Ctrl+Shift+T new tab, Ctrl+Shift+W close tab).
---------------------------------------------------------------------------
config.keys = {
    { key = "Copy",  mods = "NONE",       action = act.CopyTo("Clipboard") },
    { key = "Paste", mods = "NONE",       action = act.PasteFrom("Clipboard") },
    { key = "Home",  mods = "SHIFT",      action = act.ScrollToTop },
    { key = "End",   mods = "SHIFT",      action = act.ScrollToBottom },
    { key = "b",     mods = "CTRL|SHIFT", action = act.Search({ CaseInSensitiveString = "" }) },
    -- Shift+Enter sends ESC CR (newline in Claude Code etc.), as in Alacritty.
    { key = "Enter", mods = "SHIFT",      action = act.SendString("\x1b\r") },
    -- Ctrl+Shift+, reloads config (Ghostty's binding).
    { key = ",",     mods = "CTRL|SHIFT", action = act.ReloadConfiguration },
}

return config
