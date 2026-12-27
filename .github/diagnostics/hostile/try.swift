// Temporary: which client goes on reading endless headers, and what stops it.
import Foundation
import Network
func megabytes() -> Int {
    var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
    _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
    return Int(info.phys_footprint) >> 20
}
let how = CommandLine.arguments[1], url = URL(string: "http://127.0.0.1:8081\(CommandLine.arguments[2])")!
let c = URLSessionConfiguration.ephemeral
c.timeoutIntervalForRequest = 8; c.timeoutIntervalForResource = 15
let session = URLSession(configuration: c)
let start = Date()
let watch = Task.detached { while true { try? await Task.sleep(for: .seconds(1)); print(how, Int(-start.timeIntervalSinceNow), "s", megabytes(), "MB"); fflush(stdout) } }
let task = Task { () -> String in
    do {
        if how == "data" { return "\(try await session.data(from: url).0.count)" }
        let (b, _) = try await session.bytes(from: url); b.task.cancel(); return "headers"
    } catch { return "\((error as? URLError)?.code.rawValue ?? 0)" }
}
if how == "cancel" || how == "both" { try? await Task.sleep(for: .seconds(2)); task.cancel(); print("task cancelled") }
print(how, "ended", await task.value, Int(-start.timeIntervalSinceNow), "s")
if how == "invalidate" || how == "both" { session.invalidateAndCancel(); print("invalidated") }
try? await Task.sleep(for: .seconds(6))
