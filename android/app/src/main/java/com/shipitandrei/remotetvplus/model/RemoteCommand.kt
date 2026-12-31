package com.shipitandrei.remotetvplus.model

enum class RemoteCommand(val samsungKey: String) {
    UP("KEY_UP"),
    DOWN("KEY_DOWN"),
    LEFT("KEY_LEFT"),
    RIGHT("KEY_RIGHT"),
    SELECT("KEY_ENTER"),
    BACK("KEY_RETURN"),
    TV("KEY_HOME"),
    MENU("KEY_MENU"),
    PLAY_PAUSE("KEY_PLAYPAUSE"),
    REWIND("KEY_REWIND"),
    FAST_FORWARD("KEY_FF"),
    VOLUME_UP("KEY_VOLUP"),
    VOLUME_DOWN("KEY_VOLDOWN"),
    MUTE("KEY_MUTE"),
    INPUT("KEY_SOURCE"),
    POWER("KEY_POWER")
}