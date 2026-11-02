import Foundation
import Darwin

/// Investigation aid (2026-11): the keyboard extension's own memory
/// footprint, logged to `Library/memlog.tsv` in the App Group container (devicectl
/// may only read Library, Documents and tmp there) so it can
/// be pulled off the device with `devicectl device copy from --domain-type
/// appGroupDataContainer`. Instruments cannot attach while Xcode lags the
/// device's iOS, and a device report once caught the extension at 81 MB.
///
/// `footprint` is phys_footprint — the number jetsam compares against the
/// extension's limit. Lines: unix time, footprint MB, event.
/// Remove once the memory work is done.
public enum MemoryProbe {

    /// Current phys_footprint in MB, or nil if the kernel call fails.
    public static func footprintMB() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size
        )
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Double(info.phys_footprint) / 1_048_576
    }

    /// Log the footprint with what just happened. Cheap: one syscall and a
    /// short append; the file is cut back when it passes 512 KB.
    public static func mark(_ event: String) {
        guard let footprint = footprintMB(),
              let url = AppGroup.containerURL?.appendingPathComponent("Library/memlog.tsv") else { return }
        let line = String(format: "%.3f\t%.1f\t%@\n", Date().timeIntervalSince1970, footprint, event)
        guard let data = line.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            if let size = try? handle.seekToEnd(), size > 512 * 1024 {
                try? handle.truncate(atOffset: 0)
            }
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }
}
