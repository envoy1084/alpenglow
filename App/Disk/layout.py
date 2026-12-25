"""How the window of the downloaded disk looks. dmgbuild reads it: see `disk` in the Makefile."""

app = defines["app"]  # noqa: F821, given by dmgbuild

format = "ULFO"
filesystem = "APFS"
# Room to copy into. The finished file only holds what is used.
size = "6g"
files = [app]
symlinks = {"Applications": "/Applications"}
icon_locations = {"Alpenglow.app": (118, 292), "Applications": (542, 292)}
background = "App/Disk/Background.tiff"
window_rect = ((240, 200), (660, 420))
default_view = "icon-view"
icon_size = 128
text_size = 14
show_icon_preview = False
show_status_bar = show_toolbar = show_pathbar = show_sidebar = show_tab_view = False
