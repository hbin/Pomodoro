import Foundation
import PomodoroCore

extension TickSound {
    /// The String Catalog key for the user-facing voice name. The menu never
    /// shows the enum's raw value.
    var localizationKey: String {
        switch self {
        case .synthetic: "settings.sound.tick_sound.synthetic"
        case .wood: "settings.sound.tick_sound.wood"
        case .drop: "settings.sound.tick_sound.drop"
        case .soft: "settings.sound.tick_sound.soft"
        case .mechanical: "settings.sound.tick_sound.mechanical"
        case .ticktock: "settings.sound.tick_sound.ticktock"
        case .pixabayClock: "settings.sound.tick_sound.pixabay"
        }
    }

    var displayName: String {
        switch self {
        case .synthetic: L10n.string("settings.sound.tick_sound.synthetic")
        case .wood: L10n.string("settings.sound.tick_sound.wood")
        case .drop: L10n.string("settings.sound.tick_sound.drop")
        case .soft: L10n.string("settings.sound.tick_sound.soft")
        case .mechanical: L10n.string("settings.sound.tick_sound.mechanical")
        case .ticktock: L10n.string("settings.sound.tick_sound.ticktock")
        case .pixabayClock: L10n.string("settings.sound.tick_sound.pixabay")
        }
    }
}

extension ChimeSound {
    var localizationKey: String {
        switch self {
        case .synthetic: "settings.sound.chime_sound.synthetic"
        case .wood: "settings.sound.chime_sound.wood"
        case .glass: "settings.sound.chime_sound.glass"
        case .lowMallet: "settings.sound.chime_sound.low_mallet"
        case .breath: "settings.sound.chime_sound.breath"
        }
    }

    var displayName: String {
        switch self {
        case .synthetic: L10n.string("settings.sound.chime_sound.synthetic")
        case .wood: L10n.string("settings.sound.chime_sound.wood")
        case .glass: L10n.string("settings.sound.chime_sound.glass")
        case .lowMallet: L10n.string("settings.sound.chime_sound.low_mallet")
        case .breath: L10n.string("settings.sound.chime_sound.breath")
        }
    }
}
