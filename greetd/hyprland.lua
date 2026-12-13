-- The compositor the caelestia login screen runs in, started by greetd as the greeter user (see
-- greetd/README.md). It shows the greeter and nothing else, and exits as soon as the greeter does:
-- after a sign-in, greetd then starts the session that was picked.
--
-- install-greeter.sh copies this to /etc/greetd/caelestia/hyprland.lua, and writes the system's
-- keyboard layout (localectl) to keyboard.lua beside it, so a password is typed the same way it is
-- everywhere else. Anything else wanted at the login screen (a monitor's mode, say) can go in
-- local.lua there, which is loaded last and never overwritten.

local dir = "/etc/greetd/caelestia"

local function load(name)
    local path = dir .. "/" .. name
    local f = io.open(path, "r")
    if f then
        f:close()
        dofile(path)
    end
end

hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = "auto",
})

hl.config({
    misc = {
        disable_hyprland_logo    = true,
        disable_splash_rendering = true,
        force_default_wallpaper  = 0,
        -- the greeter is all there is; nothing should take focus from it
        focus_on_activate        = false,
    },

    animations = {
        enabled = false,
    },

    decoration = {
        shadow = { enabled = false },
        blur   = { enabled = false },
    },

    ecosystem = {
        no_update_news   = true,
        no_donation_nag  = true,
    },
})

load("keyboard.lua")
load("local.lua")

-- greetd only starts the picked session once this compositor has gone, so it has to exit with the
-- greeter. Under a Lua config hyprctl takes a Lua dispatcher, not the old "dispatch exit" (which it
-- refuses); the pkill is the last resort, and can only reach the greeter account's own Hyprland
hl.on("hyprland.start", function()
    hl.exec_cmd([[/usr/lib/caelestia-greeter/greetd-greeter.sh; hyprctl dispatch 'hl.dsp.exit()' || hyprctl dispatch exit || pkill -x -u "$(id -u)" Hyprland]])
end)
