package com.shipitandrei.remotetvplus.model

import kotlinx.serialization.Serializable

@Serializable
data class SamsungTV(
    val id: String,
    val name: String,
    val host: String
)