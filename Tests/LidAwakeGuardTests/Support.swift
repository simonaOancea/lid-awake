import Foundation

/// A fresh folder under the system temporary directory. The caller removes it.
func makeTemporaryDirectory() -> String {
    let path = NSTemporaryDirectory() + "lid-awake-tests-" + UUID().uuidString
    try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    return path
}

func write(_ text: String, to path: String, modified: Date = Date()) {
    FileManager.default.createFile(atPath: path, contents: Data(text.utf8))
    try? FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: path)
}
