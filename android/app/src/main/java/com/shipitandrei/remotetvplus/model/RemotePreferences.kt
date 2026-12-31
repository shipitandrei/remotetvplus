package com.shipitandrei.remotetvplus.model

import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.floatPreferencesKey
import androidx.datastore.preferences.core.intPreferencesKey

object RemotePreferences {
    val HAPTICS_ENABLED = booleanPreferencesKey("hapticsEnabled")
    val RECONNECT_ON_RETURN = booleanPreferencesKey("reconnectOnReturn")
    val LIVE_KEYBOARD = booleanPreferencesKey("liveKeyboard")
    val AIR_MOUSE_FEATURE_ENABLED = booleanPreferencesKey("airMouseFeatureEnabled")
    val AIR_MOUSE_SENSITIVITY = floatPreferencesKey("airMouseSensitivity")
    val MYSTERY_MODE_ENABLED = booleanPreferencesKey("mysteryModeEnabled")
    val DEVICE_ICON = stringPreferencesKey("deviceIcon")
    val TRACKPAD_THEME_SCALE = floatPreferencesKey("trackpadThemeScale")
    val TRACKPAD_THEME_OFFSET_X = floatPreferencesKey("trackpadThemeOffsetX")
    val TRACKPAD_THEME_OFFSET_Y = floatPreferencesKey("trackpadThemeOffsetY")
    val TRACKPAD_THEME_VERSION = intPreferencesKey("trackpadThemeVersion")
    val WALLPAPER_SCALE = floatPreferencesKey("wallpaperScale")
    val WALLPAPER_OFFSET_X = floatPreferencesKey("wallpaperOffsetX")
    val WALLPAPER_OFFSET_Y = floatPreferencesKey("wallpaperOffsetY")
    val WALLPAPER_BLUR = floatPreferencesKey("wallpaperBlur")
    val WALLPAPER_VERSION = intPreferencesKey("wallpaperVersion")
    val TRACKPAD_OPACITY = floatPreferencesKey("trackpadOpacity")
    val TRACKPAD_THEME_FOLLOWS_OPACITY = booleanPreferencesKey("trackpadThemeFollowsOpacity")
    val BLUR_BEHIND_TRACKPAD = booleanPreferencesKey("blurBehindTrackpad")
    val SAVED_TV_HOST = stringPreferencesKey("savedTvHost")
    val SAVED_TV_NAME = stringPreferencesKey("savedTvName")
    val SAVED_TV_TOKEN = stringPreferencesKey("savedTvToken")
}