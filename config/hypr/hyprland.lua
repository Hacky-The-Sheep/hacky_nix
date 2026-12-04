MAIN_MOD = "SUPER"
TERMINAL = "ghostty"
FILE_MANAGER = "nautilus"

require("modules.keybinds")
require("modules.window_rules")
require("modules.workspace_rules")
require("modules.look")
require("modules.configs")

hl.monitor({ output = "DP-4", mode = "3440x1440@120", position = "0x0", scale = 1.25 })
-- hl.monitor({ output = "DP-1", mode = "3840x2160@144", position = "auto-right", scale = 1.5 })
-- hl.monitor({ output = "HDMI-A-1", mode = "3840x2160@120", position = "auto-right", scale = 1.25 })
-- hl.monitor({ output = "eDP-1", mode = "2560x1600@165", position = "0x0", scale = "1.25" })

hl.on("hyprland.start", function()
	hl.exec_cmd(TERMINAL)
	hl.exec_cmd("/home/hacky/hacky_nix/scripts/startup.sh")
end)

hl.env("XCURSOR_SIZE", "22")
hl.env("HYPRCURSOR_SIZE", "22")

hl.permission("/usr/(bin|local/bin)/grim", "screencopy", "allow")
hl.permission("/usr/(lib|libexec|lib64)/xdg-desktop-portal-hyprland", "screencopy", "allow")
hl.permission("/usr/(bin|local/bin)/hyprpm", "plugin", "allow")

-- For Noctalia Color templates
-- require("noctalia").apply_theme()
