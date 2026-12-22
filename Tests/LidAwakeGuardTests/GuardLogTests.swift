import Foundation
import Testing
@testable import LidAwakeGuard

@Test func appendsOneTimestampedLinePerMessage() throws {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    let path = directory + "/guard.log"
    let log = GuardLog(path: path)
    log.write("first", now: Date(timeIntervalSince1970: 1_800_000_000))
    log.write("second", now: Date(timeIntervalSince1970: 1_800_000_005))
    let lines = try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n")
    #expect(lines == ["2027-01-15T08:00:00Z first", "2027-01-15T08:00:05Z second"])
}

@Test func keepsOnePreviousFileWhenTheLogIsFull() throws {
    let directory = makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(atPath: directory) }
    let path = directory + "/guard.log"
    let log = GuardLog(path: path, maxBytes: 100)
    for number in 1...10 { log.write("message number \(number) with some padding to fill the file") }
    let current = try String(contentsOfFile: path, encoding: .utf8)
    let previous = try String(contentsOfFile: path + ".1", encoding: .utf8)
    #expect(current.contains("message number 10"))
    #expect(!current.contains("message number 1 "))
    #expect(previous.utf8.count <= 200)
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory).sorted() == ["guard.log", "guard.log.1"])
}
