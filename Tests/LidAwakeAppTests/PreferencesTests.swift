import Foundation
import Testing
@testable import LidAwakeApp

@Test func aFreshInstallIsOnWithSoundsAndNoMessages() {
    let temporary = TemporaryPreferences()
    let preferences = temporary.preferences
    #expect(preferences.modeOn)
    #expect(preferences.soundsOn)
    #expect(preferences.messageOn == false)
    #expect(preferences.recipient == "")
    #expect(preferences.lastSummaryFor == nil)
    #expect(preferences.lastRunLine == nil)
}

@Test func choicesSurviveARestart() {
    let temporary = TemporaryPreferences()
    temporary.preferences.modeOn = false
    temporary.preferences.soundsOn = false
    temporary.preferences.messageOn = true
    temporary.preferences.recipient = "  +40 700 000 000\n"
    temporary.preferences.lastSummaryFor = testStart
    temporary.preferences.lastRunLine = "43 min, Claude finished 14:10"

    let again = Preferences(store: temporary.store)
    #expect(again.modeOn == false)
    #expect(again.soundsOn == false)
    #expect(again.messageOn)
    #expect(again.recipient == "+40 700 000 000")
    #expect(again.lastSummaryFor == testStart)
    #expect(again.lastRunLine == "43 min, Claude finished 14:10")
}

@Test(arguments: [("+40700000000", true), ("someone@example.com", true), ("", false), ("   ", false),
                  ("-e evil", false), ("a\nb", false), (String(repeating: "9", count: 101), false)])
func onlyAPlainRecipientIsUsable(recipient: String, usable: Bool) {
    #expect(Preferences.isUsable(recipient: recipient) == usable)
}

@Test func theAppsOwnDomainIsReachedThroughTheStandardDefaults() {
    // macOS refuses an app's own identifier as a suite name: "does not make sense and will not work".
    let own = "com.simonaoancea.lid-awake"
    #expect(Preferences.usesStandardDefaults(suite: own, ownIdentifier: own))
    #expect(!Preferences.usesStandardDefaults(suite: own + ".dry-run", ownIdentifier: own))
    #expect(!Preferences.usesStandardDefaults(suite: own, ownIdentifier: nil))
}

@Test func aStoreWithOtherThingsInItFallsBackToTheDefaults() {
    // `defaults write` by hand can leave a value of the wrong kind behind.
    let store = MemoryStore()
    store.set("yes", forKey: "modeOn")
    store.set(7, forKey: "recipient")
    store.set("soon", forKey: "lastSummaryFor")
    let preferences = Preferences(store: store)
    #expect(preferences.modeOn)
    #expect(preferences.recipient == "")
    #expect(preferences.lastSummaryFor == nil)
}
