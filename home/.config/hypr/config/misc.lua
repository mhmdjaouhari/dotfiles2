hl.config({
    dwindle = {
        preserve_split = true,
    },
    master = {
        mfact = 0.55,
        new_status = "slave",
        new_on_top = true,
        orientation = "left",
    },
    ecosystem = {
        no_update_news = true,
        no_donation_nag = true,
    },
    misc = {
        col = {
            splash = CACHYLGREEN,
        },
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        force_default_wallpaper = 0,      -- no random anime wall0-2.png
        background_color = "rgb(101417)", -- plain dark fill instead of the logo until the wallpaper loads
        middle_click_paste = false,
        enable_swallow = true,
        swallow_regex = "(kitty|ghostty|wezterm|[Kk]onsole|Alacritty|gnome-terminal|xfce[0-9]?-terminal)",
        vrr = 3,
        allow_session_lock_restore = true, -- let a restarted noctalia take over a lock whose client died
    },
    render = {
        direct_scanout = 2,
    },
    xwayland = {
        force_zero_scaling = false
    },
})
