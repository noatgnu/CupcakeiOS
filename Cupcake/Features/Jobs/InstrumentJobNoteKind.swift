import Foundation

enum InstrumentJobNoteKind {
    static func label(for annotationType: String) -> String {
        switch annotationType {
        case "audio": "Audio recording"
        case "video": "Video recording"
        case "image": "Photo"
        case "sketch": "Sketch"
        case "file": "File"
        default: "Note"
        }
    }

    static func systemImage(for annotationType: String) -> String {
        switch annotationType {
        case "audio": "waveform"
        case "video": "video"
        case "image": "photo"
        case "sketch": "scribble"
        case "file": "doc"
        default: "text.alignleft"
        }
    }
}
