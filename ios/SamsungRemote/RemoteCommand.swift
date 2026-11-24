import Foundation

enum RemoteCommand: String, CaseIterable {
    case up, down, left, right, select, back, tv, menu
    case playPause, rewind, fastForward, volumeUp, volumeDown, mute, input, power

    var samsungKey: String {
        switch self {
        case .up: "KEY_UP"
        case .down: "KEY_DOWN"
        case .left: "KEY_LEFT"
        case .right: "KEY_RIGHT"
        case .select: "KEY_ENTER"
        case .back: "KEY_RETURN"
        case .tv: "KEY_HOME"
        case .menu: "KEY_MENU"
        case .playPause: "KEY_PLAYPAUSE"
        case .rewind: "KEY_REWIND"
        case .fastForward: "KEY_FF"
        case .volumeUp: "KEY_VOLUP"
        case .volumeDown: "KEY_VOLDOWN"
        case .mute: "KEY_MUTE"
        case .input: "KEY_SOURCE"
        case .power: "KEY_POWER"
        }
    }
}
