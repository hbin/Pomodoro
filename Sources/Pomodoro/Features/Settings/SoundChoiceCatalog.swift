import Foundation
import PomodoroCore

extension TickSound {
    /// The String Catalog key for the user-facing voice name. The menu never
    /// shows the enum's raw value.
    var localizationKey: String {
        switch self {
        case .none: "settings.sound.tick_sound.none"
        case .synthetic: "settings.sound.tick_sound.synthetic"
        case .wood: "settings.sound.tick_sound.wood"
        case .pixabayClock: "settings.sound.tick_sound.pixabay"
        }
    }

    var displayName: String {
        L10n.string(String.LocalizationValue(localizationKey))
    }
}

extension ChimeSound {
    var localizationKey: String {
        switch self {
        case .none: "settings.sound.chime_sound.none"
        case .synthetic: "settings.sound.chime_sound.synthetic"
        case .wood: "settings.sound.chime_sound.wood"
        case .clockAlarm: "settings.sound.chime_sound.clock_alarm"
        }
    }

    var displayName: String {
        L10n.string(String.LocalizationValue(localizationKey))
    }
}
