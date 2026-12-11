from pathlib import Path

app = Path(defines["app"])
files = [str(app)]
icon = str(app / "Contents/Resources/AppIcon.icns")
symlinks = {"Applications": "/Applications"}
background = defines["background"]
window_rect = ((200, 180), (560, 380))
icon_locations = {app.name: (150, 180), "Applications": (410, 180)}
icon_size = 112
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
