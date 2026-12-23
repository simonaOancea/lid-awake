import Foundation

/// Where preferences are kept. The app keeps them in the owner's defaults;
/// tests keep them in memory.
protocol PreferenceStore: AnyObject {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
}

extension UserDefaults: PreferenceStore {}

/// The owner's choices, and what the app must remember across restarts. Spec 4.4.
final class Preferences {
    static let installedSuite = "com.simonaoancea.lid-awake"

    private let store: PreferenceStore

    init(store: PreferenceStore) {
        self.store = store
    }

    convenience init(suite: String) {
        if Preferences.usesStandardDefaults(suite: suite, ownIdentifier: Bundle.main.bundleIdentifier) {
            self.init(store: UserDefaults.standard)
        } else {
            self.init(store: UserDefaults(suiteName: suite) ?? .standard)
        }
    }

    /// Inside the installed app the suite is the app's own domain. macOS refuses
    /// that as a suite name; it is what `standard` already is.
    static func usesStandardDefaults(suite: String, ownIdentifier: String?) -> Bool {
        suite == ownIdentifier
    }

    var modeOn: Bool {
        get { store.object(forKey: "modeOn") as? Bool ?? true }
        set { store.set(newValue, forKey: "modeOn") }
    }

    var soundsOn: Bool {
        get { store.object(forKey: "soundsOn") as? Bool ?? true }
        set { store.set(newValue, forKey: "soundsOn") }
    }

    /// "Message my phone" is ticked. Nothing is sent without a recipient.
    var messageOn: Bool {
        get { store.object(forKey: "messageOn") as? Bool ?? false }
        set { store.set(newValue, forKey: "messageOn") }
    }

    /// A phone number or an Apple ID email, as the owner typed it.
    var recipient: String {
        get { store.object(forKey: "recipient") as? String ?? "" }
        set { store.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "recipient") }
    }

    /// The end of the last run whose summary was shown.
    var lastSummaryFor: Date? {
        get { store.object(forKey: "lastSummaryFor") as? Date }
        set { store.set(newValue, forKey: "lastSummaryFor") }
    }

    /// The menu's "Last lid-shut run" line.
    var lastRunLine: String? {
        get { store.object(forKey: "lastRunLine") as? String }
        set { store.set(newValue, forKey: "lastRunLine") }
    }

    /// What a recipient must look like before anything is sent to it.
    static func isUsable(recipient: String) -> Bool {
        let trimmed = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= 100 && !trimmed.hasPrefix("-")
            && !trimmed.contains(where: { $0.isNewline })
    }
}
