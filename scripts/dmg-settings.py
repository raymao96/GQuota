from pathlib import Path

app = Path(defines["app"])
files = [str(app)]
icon = str(app / "Contents/Resources/AppIcon.icns")
symlinks = {"Applications": "/Applications"}
background = defines["background"]
window_rect = ((200, 180), (560, 320))
icon_locations = {app.name: (150, 175), "Applications": (410, 175)}
icon_size = 112
show_status_bar = False
