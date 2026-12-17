# dmgbuild settings for Dorynth release image.
# Path tokens are substituted by package.sh via environment variables.
import os

app_path = os.environ["DMG_APP_PATH"]
vol_name = os.environ.get("DMG_VOLNAME", "Dorynth")

files = [app_path]
symlinks = {"Applications": "/Applications"}
icon_locations = {
    "Dorynth.app": (150, 235),
    "Applications": (500, 235),
}
background = os.environ["DMG_BACKGROUND"]
window_rect = ((120, 100), (660, 420))
view = "icon-view"
show_icon_preview = False
include_icon_view_settings = "auto"
include_list_view_settings = "auto"

icon_size = 96
text_size = 13
label_pos = "bottom"
grid_x = 180
grid_y = 140
auto_open = False

format = "UDBZ"
compression = 9
