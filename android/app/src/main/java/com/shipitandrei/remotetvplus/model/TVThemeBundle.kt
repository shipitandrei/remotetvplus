package com.shipitandrei.remotetvplus.model

import kotlinx.serialization.Serializable

@Serializable
data class TVThemeBundle(
    val version: Int = 1,
    val deviceIcon: String = "tv",
    val trackpadOpacity: Float = 1.0f,
    val trackpadThemeFollowsOpacity: Boolean = false,
    val blurBehindTrackpad: Boolean = true,
    val trackpadThemeScale: Float = 1.0f,
    val trackpadThemeOffsetX: Float = 0.0f,
    val trackpadThemeOffsetY: Float = 0.0f,
    val trackpadThemePNG: String? = null,  // base64 encoded PNG
    val wallpaperScale: Float = 1.0f,
    val wallpaperOffsetX: Float = 0.0f,
    val wallpaperOffsetY: Float = 0.0f,
    val wallpaperBlur: Float = 0.0f,
    val wallpaperPNG: String? = null       // base64 encoded PNG
)