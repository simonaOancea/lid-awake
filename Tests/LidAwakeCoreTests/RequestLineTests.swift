import Foundation
import Testing
@testable import LidAwakeCore

@Test func parsesAHold() {
    #expect(RequestLine.parse("v1 hold 2") == .hold(count: 2, externalDisplay: false))
    #expect(RequestLine.parse("v1 hold 2 ext") == .hold(count: 2, externalDisplay: true))
}

@Test func parsesEveryRelease() {
    for reason in ReleaseReason.allCases {
        #expect(RequestLine.parse("v1 release \(reason.rawValue)") == .release(reason: reason, externalDisplay: false))
        #expect(RequestLine.parse("v1 release \(reason.rawValue) ext") == .release(reason: reason, externalDisplay: true))
    }
}

@Test func ignoresSurroundingWhitespace() {
    #expect(RequestLine.parse("v1 hold 1\n") == .hold(count: 1, externalDisplay: false))
    #expect(RequestLine.parse("  v1 hold 1  \r\n") == .hold(count: 1, externalDisplay: false))
}

@Test(arguments: [
    "", " ", "\n", "hold 1", "v2 hold 1", "v1", "v1 hold", "v1 hold 0", "v1 hold -1", "v1 hold 1000",
    "v1 hold 01", "v1 hold +1", "v1 hold one", "v1 hold 1.0", "v1  hold 1", "v1 hold  1",
    "v1 hold 1 extra", "v1 hold 1 ext ext", "v1 hold 1 EXT", "V1 hold 1", "v1 HOLD 1",
    "v1 release", "v1 release done", "v1 release finished now", "v1 sleep 1",
    "v1 hold 1\nv1 hold 2", "\u{0}\u{1}\u{2}",
])
func rejectsAnythingElse(_ text: String) {
    #expect(RequestLine.parse(text) == .none)
}

@Test func formatsWhatItParses() {
    let requests: [Request] = [
        .hold(count: 1, externalDisplay: false), .hold(count: 12, externalDisplay: true),
        .release(reason: .finished, externalDisplay: false), .release(reason: .off, externalDisplay: true),
    ]
    for request in requests {
        let line = RequestLine.format(request)
        #expect(line != nil)
        #expect(RequestLine.parse(line ?? "") == request)
    }
    #expect(RequestLine.format(.none) == nil)
}

@Test func everyLineFitsTheReadLimit() {
    let longest = RequestLine.format(.release(reason: .finished, externalDisplay: true)) ?? ""
    #expect(longest.utf8.count < RequestLine.maxBytes)
    #expect((RequestLine.format(.hold(count: 999, externalDisplay: true)) ?? "").utf8.count < RequestLine.maxBytes)
}
