import Foundation

/// The house style applied to every PlantUML render, picked in Settings > General.
public enum DiagramStyle: String, CaseIterable, Sendable {
    case standard = "default", calm, pastel, bold

    /// Reads the stored setting; anything unknown is stock PlantUML.
    public init(stored: String?) {
        self = stored.flatMap(DiagramStyle.init(rawValue:)) ?? .standard
    }

    public var title: String {
        switch self {
        case .standard: "Default"
        case .calm: "Calm"
        case .pastel: "Pastel"
        case .bold: "Bold"
        }
    }

    /// The skinparam lines PlantUML reads through `-config`, or nil for stock PlantUML.
    public var config: String? {
        switch self {
        case .standard: nil
        case .calm: """
        skinparam NoteBackgroundColor #FFF8F1
        skinparam NoteBorderColor #EFD2B8
        skinparam NoteFontColor #2E2E33
        skinparam SequenceDividerBackgroundColor #F2F2F4
        skinparam SequenceDividerBorderColor #E4E4E8
        skinparam SequenceDividerFontColor #65656E
        skinparam defaultFontName "Helvetica Neue"
        skinparam defaultFontSize 13
        skinparam SequenceMessageAlignment left
        skinparam TitleFontSize 16
        skinparam TitleFontStyle bold
        hide footbox
        skinparam shadowing false
        skinparam roundCorner 8
        skinparam TitleFontColor #18181B
        skinparam ArrowColor #6B6B75
        skinparam ArrowFontColor #2E2E33
        skinparam SequenceLifeLineBorderColor #D4D4DA
        skinparam ParticipantBackgroundColor #FFFFFF
        skinparam ParticipantBorderColor #C9C9D1
        skinparam ParticipantFontColor #18181B
        skinparam ActorBackgroundColor #FFFFFF
        skinparam ActorBorderColor #8A8A93
        skinparam ActorFontColor #18181B
        skinparam DatabaseBackgroundColor #FFFFFF
        skinparam DatabaseBorderColor #C9C9D1
        skinparam DatabaseFontColor #18181B
        skinparam QueueBackgroundColor #FFFFFF
        skinparam QueueBorderColor #C9C9D1
        skinparam QueueFontColor #18181B
        skinparam SequenceGroupBorderColor #E4E4E8
        skinparam SequenceGroupBorderThickness 1
        skinparam SequenceGroupBodyBackgroundColor #FAFAFB
        skinparam SequenceGroupBackgroundColor #FBE9DC
        skinparam SequenceGroupHeaderFontColor #B4541A
        skinparam SequenceGroupFontColor #65656E
        """
        case .pastel: """
        skinparam NoteBackgroundColor #FFF8C5
        skinparam NoteBorderColor #E3C770
        skinparam NoteFontColor #3D3000
        skinparam SequenceDividerBackgroundColor #EDEDF0
        skinparam SequenceDividerBorderColor #D4D4DA
        skinparam SequenceDividerFontColor #2E2E33
        skinparam defaultFontName "Helvetica Neue"
        skinparam defaultFontSize 13
        skinparam SequenceMessageAlignment left
        skinparam TitleFontSize 16
        skinparam TitleFontStyle bold
        hide footbox
        skinparam shadowing false
        skinparam roundCorner 8
        skinparam TitleFontColor #18181B
        skinparam ArrowColor #5E5E68
        skinparam SequenceLifeLineBorderColor #D4D4DA
        skinparam ParticipantBackgroundColor #E8F1FB
        skinparam ParticipantBorderColor #8DB4E2
        skinparam ParticipantFontColor #1F4E79
        skinparam ActorBackgroundColor #F2F2F4
        skinparam ActorBorderColor #8A8A93
        skinparam DatabaseBackgroundColor #E6F4EA
        skinparam DatabaseBorderColor #7FBF91
        skinparam DatabaseFontColor #1A5E2C
        skinparam QueueBackgroundColor #F1EAFB
        skinparam QueueBorderColor #B49AE0
        skinparam QueueFontColor #4C2A85
        skinparam SequenceGroupBorderColor #D4D4DA
        skinparam SequenceGroupBorderThickness 1
        skinparam SequenceGroupBodyBackgroundColor #FAFAFB
        skinparam SequenceGroupBackgroundColor #EDEDF0
        skinparam SequenceGroupHeaderFontColor #2E2E33
        skinparam SequenceGroupFontColor #65656E
        """
        case .bold: """
        skinparam NoteBackgroundColor #FFF4EC
        skinparam NoteBorderColor #E2702A
        skinparam NoteBorderThickness 1.5
        skinparam NoteFontColor #18181B
        skinparam SequenceDividerBackgroundColor #2E2E33
        skinparam SequenceDividerBorderColor #2E2E33
        skinparam SequenceDividerFontColor #FFFFFF
        skinparam SequenceDividerFontStyle bold
        skinparam defaultFontName "Helvetica Neue"
        skinparam defaultFontSize 13
        skinparam SequenceMessageAlignment left
        skinparam TitleFontSize 16
        skinparam TitleFontStyle bold
        hide footbox
        skinparam shadowing true
        skinparam roundCorner 14
        skinparam TitleFontColor #18181B
        skinparam ArrowColor #2E2E33
        skinparam ArrowThickness 1.6
        skinparam SequenceLifeLineBorderColor #9A9AA3
        skinparam ParticipantBackgroundColor #2E2E33
        skinparam ParticipantBorderColor #2E2E33
        skinparam ParticipantFontColor #FFFFFF
        skinparam ParticipantFontStyle bold
        skinparam ActorBackgroundColor #E2702A
        skinparam ActorBorderColor #B4541A
        skinparam DatabaseBackgroundColor #1A7F37
        skinparam DatabaseBorderColor #1A7F37
        skinparam DatabaseFontColor #18181B
        skinparam QueueBackgroundColor #7C3AED
        skinparam QueueBorderColor #7C3AED
        skinparam QueueFontColor #FFFFFF
        skinparam SequenceGroupBorderColor #E2702A
        skinparam SequenceGroupBorderThickness 2
        skinparam SequenceGroupBackgroundColor #E2702A
        skinparam SequenceGroupHeaderFontColor #FFFFFF
        skinparam SequenceGroupBodyBackgroundColor #FFF4EC
        """
        }
    }

    /// Writes the config to `directory` and returns its URL, or nil for stock PlantUML.
    public func writeConfig(in directory: URL) throws -> URL? {
        guard let config else { return nil }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("diagram-style-\(rawValue).config")
        try config.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
