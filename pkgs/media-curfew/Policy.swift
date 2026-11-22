import Foundation

enum MediaGroup: CaseIterable, Hashable {
    case players, previews, chatgpt

    var curfew: Curfew {
        switch self {
        case .players: return Curfew(startHour: 22)
        case .previews: return Curfew(startHour: 20)
        case .chatgpt: return Curfew(startHour: 22, startMinute: 20)
        }
    }
    var notice: String {
        if self == .chatgpt {
            return "ChatGPT is hidden until \(curfew.endLabel). Its process stays running."
        }
        let apps = self == .previews ? "Preview and Quick Look" : "mpv and VLC"
        return "\(apps) are unavailable until \(curfew.endLabel)."
    }

    static func matching(executable: String, bundleID: String? = nil) -> MediaGroup? {
        let name = URL(fileURLWithPath: executable).lastPathComponent
        // This Mac's ChatGPT.app shares a bundle ID with Codex; match its
        // executable, plus the standalone ChatGPT app's usual bundle ID.
        if name == "ChatGPT" || bundleID == "com.openai.chat" { return .chatgpt }
        if ["com.apple.Preview", "com.apple.quicklook.QuickLookUIService",
            "com.apple.quicklook.ui.helper"].contains(bundleID ?? "") {
            return .previews
        }
        if ["Preview", "QuickLookUIService", "QuickLookUIHelper"].contains(name) {
            return .previews
        }
        return Curfew.isPlayer(executable: executable, bundleID: bundleID) ? .players : nil
    }
}

struct Curfew {
    let startHour: Int
    let startMinute: Int
    let endHour: Int

    init(startHour: Int = 22, startMinute: Int = 0, endHour: Int = 5) {
        precondition((0...23).contains(startHour) && (0...23).contains(endHour))
        precondition((0...59).contains(startMinute))
        precondition(startHour * 60 + startMinute != endHour * 60)
        self.startHour = startHour
        self.startMinute = startMinute
        self.endHour = endHour
    }

    func isBlocked(at date: Date, calendar: Calendar = .autoupdatingCurrent) -> Bool {
        let minute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        let start = startHour * 60 + startMinute
        let end = endHour * 60
        return start > end ? minute >= start || minute < end : minute >= start && minute < end
    }

    var endLabel: String { String(format: "%02d:00", endHour) }

    static func isPlayer(executable: String, bundleID: String? = nil) -> Bool {
        if ["io.mpv", "org.videolan.vlc"].contains(bundleID ?? "") { return true }
        var name = URL(fileURLWithPath: executable).lastPathComponent.lowercased()
        if name.hasPrefix(".") { name.removeFirst() }
        if name.hasSuffix("-wrapped") { name.removeLast("-wrapped".count) }
        return ["mpv", "mpv-unwrapped", "vlc"].contains(name)
    }
}
