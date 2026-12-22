import Foundation
import Testing
import LidAwakeCore
@testable import LidAwakeGuard

@Test func theInstalledFormNeedsOnlyTheUserID() throws {
    let arguments = try Arguments.parse(["--uid", "501"], currentUID: 0)
    #expect(arguments.ownerUID == 501)
    #expect(!arguments.dryRun)
    #expect(arguments.runDirectory == "/var/run/lid-awake")
    #expect(arguments.limits == Limits())
    #expect(arguments.fake == nil)
}

@Test func limitsCanBeSetFromTheLaunchFile() throws {
    let arguments = try Arguments.parse(
        ["--uid", "501", "--battery-floor", "30", "--time-limit", "120", "--heat-window", "60"], currentUID: 0)
    #expect(arguments.limits.batteryFloorPercent == 30)
    #expect(arguments.limits.timeLimit == 120)
    #expect(arguments.limits.heatOnBatteryWindow == 60)
    #expect(arguments.limits.noticePeriod == 15)
}

@Test func aDryRunDefaultsToTheCurrentUserAndATemporaryFolder() throws {
    let arguments = try Arguments.parse(["--dry-run"], currentUID: 501)
    #expect(arguments.dryRun)
    #expect(arguments.ownerUID == 501)
    #expect(arguments.runDirectory.hasSuffix("lid-awake-dry-run"))
    #expect(arguments.runDirectory != Arguments.installedRunDirectory)
}

@Test func aDryRunAcceptsFakeReadingsInAnyOrder() throws {
    let arguments = try Arguments.parse(
        ["--fake", "battery=15,heat=2,lid=shut,charger=on", "--run-dir", "/tmp/x", "--dry-run"], currentUID: 501)
    #expect(arguments.fake == FakeReadings(lidClosed: true, onCharger: true, batteryPercent: 15, heatLevel: 2))
    #expect(arguments.runDirectory == "/tmp/x")
}

@Test func fakeReadingsDefaultToAnOpenLidOnBattery() throws {
    #expect(try Arguments.parseFake("heat=1") == FakeReadings(lidClosed: false, onCharger: false, batteryPercent: 80, heatLevel: 1))
}

@Test(arguments: [
    [],                                              // no user id
    ["--uid"],                                       // missing value
    ["--uid", "abc"],
    ["--uid", "-1"],
    ["--uid", "0"],                                  // root may not be the request owner
    ["--uid", "501", "--fake", "battery=15"],        // simulated readings need --dry-run
    ["--uid", "501", "--run-dir", "/tmp/x"],         // so does a different folder
    ["--uid", "501", "--verbose"],
    ["--uid", "501", "--battery-floor", "4"],
    ["--uid", "501", "--battery-floor", "96"],
    ["--uid", "501", "--battery-floor", "twenty"],
    ["--uid", "501", "--time-limit", "59"],
    ["--uid", "501", "--time-limit", "86401"],
    ["--uid", "501", "--heat-window", "-1"],
    ["--dry-run", "--fake", "battery=101"],
    ["--dry-run", "--fake", "heat=4"],
    ["--dry-run", "--fake", "lid=ajar"],
    ["--dry-run", "--fake", "battery"],
    ["--dry-run", "--fake", "volume=3"],
    ["--dry-run", "--fake"],
])
func refusesBadArguments(_ arguments: [String]) {
    #expect(throws: ArgumentError.self) {
        try Arguments.parse(arguments, currentUID: 501)
    }
}
