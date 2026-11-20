import Foundation
import Darwin
import ServiceManagement

let service = SMAppService.agent(plistName: "com.local.codex-monitor-agent.plist")

func statusName(_ status: SMAppService.Status) -> String {
    switch status {
    case .notRegistered: "notRegistered"
    case .enabled: "enabled"
    case .requiresApproval: "requiresApproval"
    case .notFound: "notFound"
    @unknown default: "unknown"
    }
}

func runAgent(arguments: [String]) throws {
    guard let script = Bundle.main.url(forResource: "monitor-agent", withExtension: "sh") else {
        throw CocoaError(.fileNoSuchFile)
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = [script.path] + arguments
    try process.run()
    process.waitUntilExit()
    exit(process.terminationStatus)
}

do {
    switch Array(CommandLine.arguments.dropFirst()) {
    case ["--agent"]:
        try runAgent(arguments: [])
    case ["--check"]:
        try runAgent(arguments: ["--check"])
    case ["--register"]:
        let status = service.status
        if status == .notRegistered || status == .notFound {
            try service.register()
        }
        print(statusName(service.status))
    case ["--unregister"]:
        try service.unregister()
        print(statusName(service.status))
    case ["--status"]:
        print(statusName(service.status))
    default:
        exit(EXIT_SUCCESS)
    }
} catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(EXIT_FAILURE)
}
