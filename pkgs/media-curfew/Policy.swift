import Foundation

enum MediaGroup: CaseIterable, Hashable {
    case players, previews

    var curfew: Curfew { Curfew(startHour: self == .previews ? 20 : 22) }
    var notice: String {
        let apps = self == .previews ? "Preview and Quick Look" : "mpv and VLC"
        return "\(apps) are unavailable until \(curfew.endLabel)."
    }

    static func matching(executable: String, bundleID: String? = nil) -> MediaGroup? {
        if ["com.apple.Preview", "com.apple.quicklook.QuickLookUIService",
            "com.apple.quicklook.ui.helper"].contains(bundleID ?? "") {
            return .previews
        }
        let name = URL(fileURLWithPath: executable).lastPathComponent
        if ["Preview", "QuickLookUIService", "QuickLookUIHelper"].contains(name) {
            return .previews
        }
        return Curfew.isPlayer(executable: executable, bundleID: bundleID) ? .players : nil
    }
}

struct Curfew {
    let startHour: Int
    let endHour: Int

    init(startHour: Int = 22, endHour: Int = 5) {
        precondition((0...23).contains(startHour) && (0...23).contains(endHour))
        precondition(startHour != endHour)
        self.startHour = startHour
        self.endHour = endHour
    }

    func isBlocked(at date: Date, calendar: Calendar = .autoupdatingCurrent) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return startHour > endHour
            ? hour >= startHour || hour < endHour
            : hour >= startHour && hour < endHour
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
