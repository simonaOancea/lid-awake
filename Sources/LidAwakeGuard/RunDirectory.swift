import Foundation

/// The folder the guard and the app meet in. Spec 4.4.
///
///     <directory>/              owned by root: the guard writes status.json here
///     <directory>/request/      owned by the user: the app writes `hold` here
enum RunDirectory {
    struct Paths: Equatable {
        let request: String
        let status: String
    }

    struct SetupError: Error, CustomStringConvertible {
        let description: String
    }

    static func prepare(_ directory: String, ownerUID: uid_t, changeOwner: Bool) throws -> Paths {
        let requestDirectory = directory + "/request"
        try makeDirectory(directory)
        try makeDirectory(requestDirectory)
        if changeOwner {
            guard chown(directory, 0, 0) == 0 else {
                throw SetupError(description: "cannot make root the owner of \(directory)")
            }
            // gid -1 leaves the group as it is.
            guard chown(requestDirectory, ownerUID, gid_t.max) == 0 else {
                throw SetupError(description: "cannot give \(requestDirectory) to user \(ownerUID)")
            }
        }
        return Paths(request: requestDirectory + "/hold", status: directory + "/status.json")
    }

    private static func makeDirectory(_ path: String) throws {
        if mkdir(path, 0o755) != 0 && errno != EEXIST {
            throw SetupError(description: "cannot create \(path): \(String(cString: strerror(errno)))")
        }
        var info = stat()
        guard lstat(path, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR else {
            throw SetupError(description: "\(path) exists and is not a folder")
        }
        guard chmod(path, 0o755) == 0 else {
            throw SetupError(description: "cannot set permissions on \(path)")
        }
    }
}
