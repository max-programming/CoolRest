import Foundation

enum DockerScanner {
    private static let candidateBinaries = [
        "/usr/local/bin/docker",
        "/opt/homebrew/bin/docker",
        "/Applications/Docker.app/Contents/Resources/bin/docker"
    ]

    private static let candidateSockets: [String] = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "/var/run/docker.sock",
            "\(home)/.docker/run/docker.sock",
            "\(home)/.orbstack/run/docker.sock",
            "\(home)/.colima/default/docker.sock"
        ]
    }()

    static func dockerBinaryPath() -> String? {
        candidateBinaries.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func hasActiveSocket() -> Bool {
        candidateSockets.contains { FileManager.default.fileExists(atPath: $0) }
    }

    /// Fetches running Docker containers off the main thread. Returns empty quickly if no Docker socket exists.
    static func fetchRunningContainers() async -> [DockerContainer] {
        guard hasActiveSocket(), let docker = dockerBinaryPath() else { return [] }
        return await runOffMain {
            let format = "{{.ID}}\t{{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Label \"com.docker.compose.project\"}}"
            guard let output = runCommand(docker, arguments: ["ps", "--format", format], timeout: 3.0) else {
                return []
            }
            var containers: [DockerContainer] = []
            for line in output.split(separator: "\n") {
                let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard parts.count >= 4 else { continue }
                let id = parts[0]
                let name = parts[1]
                let image = parts[2]
                let status = parts[3]
                let composeProject = parts.count >= 5 ? parts[4].trimmingCharacters(in: .whitespaces) : ""
                let project = composeProject.isEmpty ? inferProject(from: name) : composeProject
                containers.append(DockerContainer(
                    id: id,
                    name: name,
                    image: image,
                    status: status,
                    project: project
                ))
            }
            return containers
        }
    }

    static func groupIntoStacks(_ containers: [DockerContainer]) -> [DockerStack] {
        let grouped = Dictionary(grouping: containers, by: \.project)
        return grouped
            .map { DockerStack(name: $0.key, containers: $0.value.sorted { $0.name < $1.name }) }
            .sorted { lhs, rhs in
                if lhs.containers.count != rhs.containers.count {
                    return lhs.containers.count > rhs.containers.count
                }
                return lhs.name < rhs.name
            }
    }

    static func stopContainers(ids: [String]) async -> Bool {
        guard !ids.isEmpty, let docker = dockerBinaryPath() else { return false }
        return await runOffMain {
            runCommand(docker, arguments: ["stop"] + ids, timeout: 25.0) != nil
        }
    }

    private static func inferProject(from containerName: String) -> String {
        // Supabase naming: supabase_<service>_<project>
        if containerName.hasPrefix("supabase_") {
            let comps = containerName.split(separator: "_", maxSplits: 2)
            if comps.count == 3 {
                // Handle multi-word service names like pg_meta
                let rest = String(comps[2])
                if rest.hasPrefix("meta_") {
                    return String(rest.dropFirst("meta_".count))
                }
                return rest
            }
        }
        // Common prefix-service naming like myapp-pg, myapp-mail
        if let dash = containerName.firstIndex(of: "-") {
            let prefix = String(containerName[..<dash])
            if prefix.count >= 2 { return prefix }
        }
        return "Standalone"
    }

    private static func runOffMain<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: work())
            }
        }
    }

    private static func runCommand(_ path: String, arguments: [String], timeout: TimeInterval) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        process.environment = env

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }

        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
            return nil
        }
        guard process.terminationStatus == 0 else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)
    }
}
