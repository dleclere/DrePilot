from pathlib import Path

root = Path.cwd()
app = root / "dist/DrePilot.app"
files = [str(app)]
symlinks = {"Applications": "/Applications"}
icon = str(app / "Contents/Resources/DrePilot.icns")
background = str(root / ".build/Installer.png")
format = "UDZO"
filesystem = "HFS+"
window_rect = ((200, 140), (640, 400))
default_view = "icon-view"
show_status_bar = show_tab_view = show_toolbar = show_pathbar = show_sidebar = False
icon_size = 104
text_size = 13
icon_locations = {"DrePilot.app": (164, 200), "Applications": (476, 200)}
