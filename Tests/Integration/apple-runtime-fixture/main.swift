import Darwin
import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())
let executableURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let rootURL = executableURL.deletingLastPathComponent().deletingLastPathComponent()

func emit(_ name: String) -> Never {
    let fileURL = rootURL.appendingPathComponent(name)
    guard let data = try? Data(contentsOf: fileURL) else {
        FileHandle.standardError.write(Data("missing fixture state: \(name)\n".utf8))
        exit(66)
    }
    FileHandle.standardOutput.write(data)
    exit(0)
}

switch arguments {
case ["system", "version", "--format", "json"]:
    emit("version.json")
case ["system", "status", "--format", "json"]:
    let statusURL = rootURL.appendingPathComponent("status.json")
    guard let data = try? Data(contentsOf: statusURL),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let status = object["status"] as? String else {
        FileHandle.standardError.write(Data("invalid fixture status\n".utf8))
        exit(65)
    }
    FileHandle.standardOutput.write(data)
    exit(status == "unregistered" ? 1 : 0)
case ["list", "--format", "json"]:
    emit("containers.json")
case ["list", "--help"]:
    print("USAGE: container list [--format <format>]\n--format <format> (values: json)")
case ["system", "version", "--help"]:
    print("USAGE: container system version [--format <format>]\n--format <format> (values: json)")
case ["system", "status", "--help"]:
    print("USAGE: container system status [--format <format>]\n--format <format> (values: json)")
default:
    FileHandle.standardError.write(Data("unsupported fixture arguments\n".utf8))
    exit(64)
}
