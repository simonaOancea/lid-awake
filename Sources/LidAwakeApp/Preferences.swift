import Foundation

/// The owner's choices, and what the app must remember across restarts. Spec 4.4.
final class Preferences {
    static let installedSuite = "com.simonaoancea.lid-awake"

    private let defaults: UserDefaults

    init(suite: String) {
        if Preferences.usesStandardDefaults(suite: suite, ownIdentifier: Bundle.main.bundleIdentifier) {
            defaults = .standard
        } else {
            defaults = UserDefaults(suiteName: suite) ?? .standard
        }
        defaults.register(defaults: ["modeOn": true, "soundsOn": true, "messageOn": false])
    }

    /// Inside the installed app the suite is the app's own domain. macOS refuses
    /// that as a suite name; it is what `standard` already is.
    static func usesStandardDefaults(suite: String, ownIdentifier: String?) -> Bool {
        suite == ownIdentifier
    }

    var modeOn: Bool {
        get { defaults.bool(forKey: "modeOn") }
        set { defaults.set(newValue, forKey: "modeOn") }
    }

    var soundsOn: Bool {
        get { defaults.bool(forKey: "soundsOn") }
        set { defaults.set(newValue, forKey: "soundsOn") }
    }

    /// "Message my phone" is ticked. Nothing is sent without a recipient.
    var messageOn: Bool {
        get { defaults.bool(forKey: "messageOn") }
        set { defaults.set(newValue, forKey: "messageOn") }
    }

    /// A phone number or an Apple ID email, as the owner typed it.
    var recipient: String {
        get { defaults.string(forKey: "recipient") ?? "" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "recipient") }
    }

    /// The end of the last run whose summary was shown.
    var lastSummaryFor: Date? {
        get { defaults.object(forKey: "lastSummaryFor") as? Date }
        set { defaults.set(newValue, forKey: "lastSummaryFor") }
    }

    /// The menu's "Last lid-shut run" line.
    var lastRunLine: String? {
        get { defaults.string(forKey: "lastRunLine") }
        set { defaults.set(newValue, forKey: "lastRunLine") }
    }

    /// What a recipient must look like before anything is sent to it.
    static func isUsable(recipient: String) -> Bool {
        let trimmed = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= 100 && !trimmed.hasPrefix("-")
            && !trimmed.contains(where: { $0.isNewline })
    }
}
