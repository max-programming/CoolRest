import AppKit
import Darwin
import Foundation

/// Lightweight, subprocess-free process sampler using `libproc` (`proc_pid_rusage`).
/// Computes accurate delta CPU% and Activity Monitor-style physical memory footprint.
final class ProcessScanner {
    private struct PriorSample {
        let cpuNanoseconds: UInt64
        let timestamp: TimeInterval
    }

    private var previous: [Int32: PriorSample] = [:]
    private let timebaseNumer: UInt64
    private let timebaseDenom: UInt64
    private let selfPID = getpid()

    init() {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        self.timebaseNumer = UInt64(info.numer == 0 ? 1 : info.numer)
        self.timebaseDenom = UInt64(info.denom == 0 ? 1 : info.denom)
    }

    /// Snapshots top processes by CPU (and includes any user app using > 1.5 GB RAM).
    @MainActor
    func sampleTopProcesses(limit: Int = 6) -> [ProcessSample] {
        // Build lookup of running GUI/user apps on MainActor for friendly names, icons, and safe-quit flags
        var appByPID: [Int32: (name: String, bundlePath: String?, isRegular: Bool)] = [:]
        for app in NSWorkspace.shared.runningApplications {
            guard app.processIdentifier > 0 else { continue }
            let name = app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent ?? ""
            appByPID[app.processIdentifier] = (
                name: name,
                bundlePath: app.bundleURL?.path,
                isRegular: app.activationPolicy == .regular || app.activationPolicy == .accessory
            )
        }

        let now = ProcessInfo.processInfo.systemUptime
        let pids = listAllPIDs()
        var nextPrevious: [Int32: PriorSample] = [:]
        nextPrevious.reserveCapacity(pids.count)

        var results: [ProcessSample] = []
        results.reserveCapacity(32)

        for pid in pids {
            guard pid > 0, pid != selfPID else { continue }
            var rusage = rusage_info_v4()
            let rc = withUnsafeMutablePointer(to: &rusage) { ptr in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rusagePtr in
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, rusagePtr)
                }
            }
            guard rc == 0 else { continue }

            let totalMach = rusage.ri_user_time &+ rusage.ri_system_time
            let cpuNanos = (totalMach / timebaseDenom) &* timebaseNumer
            nextPrevious[pid] = PriorSample(cpuNanoseconds: cpuNanos, timestamp: now)

            var cpuPercent: Double = 0
            if let prior = previous[pid] {
                let dt = now - prior.timestamp
                if dt > 0.25 && cpuNanos >= prior.cpuNanoseconds {
                    let deltaSec = Double(cpuNanos - prior.cpuNanoseconds) / 1_000_000_000.0
                    cpuPercent = (deltaSec / dt) * 100.0
                }
            }

            let footprint = rusage.ri_phys_footprint
            // Only construct sample objects for processes with meaningful CPU or memory
            guard cpuPercent >= 1.5 || footprint >= 1_200_000_000 else { continue }

            let appInfo = appByPID[pid]
            let rawName = processName(pid: pid)
            let displayName = (appInfo?.name.isEmpty == false ? appInfo?.name : nil) ?? rawName
            guard !displayName.isEmpty else { continue }

            // Never allow quitting critical system daemons or CoolRest itself
            let isProtected = Self.protectedNames.contains(displayName) || pid < 100
            let isUserApp = (appInfo?.isRegular == true) && !isProtected && appInfo?.bundlePath != nil

            results.append(ProcessSample(
                pid: pid,
                name: displayName,
                cpuPercent: cpuPercent,
                memoryBytes: footprint,
                bundlePath: appInfo?.bundlePath,
                isUserApp: isUserApp
            ))
        }

        previous = nextPrevious

        // Rank by heat impact: CPU% dominates, with heavy RAM (>1.5GB) as secondary tie-breaker
        results.sort { lhs, rhs in
            let lScore = lhs.cpuPercent + (Double(lhs.memoryBytes) / 1_073_741_824.0) * 1.5
            let rScore = rhs.cpuPercent + (Double(rhs.memoryBytes) / 1_073_741_824.0) * 1.5
            return lScore > rScore
        }

        return Array(results.prefix(limit))
    }

    private func listAllPIDs() -> [Int32] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = Array<Int32>(repeating: 0, count: Int(count) + 64)
        let bytes = Int32(pids.count * MemoryLayout<Int32>.stride)
        let actual = proc_listallpids(&pids, bytes)
        guard actual > 0 else { return [] }
        return Array(pids.prefix(Int(actual)))
    }

    private func processName(pid: Int32) -> String {
        var buffer = Array<CChar>(repeating: 0, count: Int(MAXPATHLEN))
        let len = proc_name(pid, &buffer, UInt32(buffer.count))
        if len > 0 {
            let bytes = buffer.prefix(Int(len)).map { UInt8(bitPattern: $0) }
            if let str = String(bytes: bytes, encoding: .utf8), !str.isEmpty {
                return str
            }
        }
        return ""
    }

    private static let protectedNames: Set<String> = [
        "WindowServer", "kernel_task", "launchd", "Finder", "Dock",
        "ControlCenter", "SystemUIServer", "loginwindow", "CoolRest",
        "coreaudiod", "mds", "mds_stores", "bluetoothd"
    ]
}
