import Darwin
import Foundation
import LidAwakeCore

/// The running processes, read from the kernel. A process that cannot be read
/// (another user's, or one that exited meanwhile) is left out.
enum ProcessList {
    static func current() -> [ProcessEntry] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
        let filled = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        guard filled > 0 else { return [] }

        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        var entries: [ProcessEntry] = []
        for pid in pids.prefix(Int(filled)) where pid > 0 {
            var info = proc_bsdinfo()
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { continue }
            let long = text(&info.pbi_name)
            let started = Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec)
                               + TimeInterval(info.pbi_start_tvusec) / 1_000_000)
            entries.append(ProcessEntry(pid: pid, parent: Int32(bitPattern: info.pbi_ppid),
                                        name: long.isEmpty ? text(&info.pbi_comm) : long, startedAt: started))
        }
        return entries
    }

    /// A fixed-size C character field as a string.
    private static func text<Field>(_ field: inout Field) -> String {
        withUnsafeBytes(of: &field) { bytes in
            String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
    }
}
