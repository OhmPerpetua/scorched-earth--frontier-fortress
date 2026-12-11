extends Node

# PlatformManager - Global Autoload Singleton
# Add to Project > Project Settings > Globals (Autoload) as "PlatformManager".
# It doesn't depend on any other autoload, so its place in the list doesn't matter.
#
# Usage anywhere:
#     if PlatformManager.is_mobile(): ...
#     if PlatformManager.is_touch: ...
#     match PlatformManager.current:
#         PlatformManager.Platform.ANDROID: ...
#
# Testing mobile code on your PC: run the game with the user argument
#     -- --platform=android        (or linux / windows)
# (in the editor: Project Settings > Run > Main Run Args  ->  "-- --platform=android")
# Pretending to be Android also makes is_touch true.

enum Platform { ANDROID, LINUX, WINDOWS, OTHER }

## The platform the game is running on (or the one forced from the command line).
var current: Platform = Platform.OTHER
## True when the player most likely uses a touchscreen: Android, or a device that reports one.
var is_touch: bool = false
## True when the platform was forced with --platform=..., so it is not the real one.
var is_forced: bool = false


func _ready() -> void:
	var forced := _get_forced_platform()
	if forced != Platform.OTHER:
		current = forced
		is_forced = true
	else:
		current = _detect()
	is_touch = current == Platform.ANDROID or DisplayServer.is_touchscreen_available()
	print("PlatformManager: running on %s%s (touch: %s)" % [
		get_platform_name(), " (forced)" if is_forced else "", str(is_touch)])


func _detect() -> Platform:
	# Check Android first: it is Linux underneath, so has_feature("linux") is true there too.
	if OS.has_feature("android"):
		return Platform.ANDROID
	match OS.get_name():
		"Android":
			return Platform.ANDROID
		"Windows":
			return Platform.WINDOWS
		"Linux", "FreeBSD", "NetBSD", "OpenBSD", "BSD":
			return Platform.LINUX
	if OS.has_feature("windows"):
		return Platform.WINDOWS
	if OS.has_feature("linux"):
		return Platform.LINUX
	return Platform.OTHER


## Reads "--platform=android|linux|windows" from the user arguments (after "--").
func _get_forced_platform() -> Platform:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--platform="):
			match arg.get_slice("=", 1).to_lower():
				"android":
					return Platform.ANDROID
				"linux":
					return Platform.LINUX
				"windows":
					return Platform.WINDOWS
	return Platform.OTHER


func is_android() -> bool:
	return current == Platform.ANDROID


func is_linux() -> bool:
	return current == Platform.LINUX


func is_windows() -> bool:
	return current == Platform.WINDOWS


## Phone/tablet: right now that means Android.
func is_mobile() -> bool:
	return current == Platform.ANDROID


## Windows or Linux.
func is_desktop() -> bool:
	return current == Platform.WINDOWS or current == Platform.LINUX


func get_platform_name() -> String:
	match current:
		Platform.ANDROID:
			return "Android"
		Platform.LINUX:
			return "Linux"
		Platform.WINDOWS:
			return "Windows"
	return OS.get_name()
