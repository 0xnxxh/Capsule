import Foundation
import CapsuleCore

enum TerminalBridgeEvent: Equatable, Sendable {
    case ready
    case acknowledged(UInt64)
    case input(Data)
    case resize(TerminalSize)
    case paste(TerminalPasteCandidate)
    case scrollbackTruncated
}

struct TerminalBridgeMessageDecoder: Sendable {
    let sessionID: UUID
    let maximumPayloadBytes: Int

    func decode(_ body: Any) throws -> TerminalBridgeEvent {
        guard let value = body as? [String: Any],
              let type = value["type"] as? String,
              let session = value["sessionID"] as? String,
              session == sessionID.uuidString else {
            throw CapsuleError.invalidTerminalBridgeMessage
        }
        switch type {
        case "ready":
            try requireKeys(value, ["type", "sessionID"])
            return .ready
        case "ack":
            try requireKeys(value, ["type", "sessionID", "token"])
            guard let token = value["token"] as? String,
                  let parsed = UInt64(token) else {
                throw CapsuleError.invalidTerminalBridgeMessage
            }
            return .acknowledged(parsed)
        case "input", "paste":
            try requireKeys(value, ["type", "sessionID", "base64"])
            guard let encoded = value["base64"] as? String,
                  encoded.utf8.count <= encodedLimit,
                  let bytes = Data(base64Encoded: encoded),
                  bytes.count <= maximumPayloadBytes else {
                throw CapsuleError.invalidTerminalBridgeMessage
            }
            if type == "input" { return .input(bytes) }
            return .paste(try TerminalPasteSafetyPolicy.makeCandidate(bytes: bytes))
        case "resize":
            try requireKeys(value, ["type", "sessionID", "columns", "rows"])
            guard let columns = exactInteger(value["columns"]),
                  let rows = exactInteger(value["rows"]) else {
                throw CapsuleError.invalidTerminalBridgeMessage
            }
            do {
                return .resize(try TerminalSize(columns: columns, rows: rows))
            } catch {
                throw CapsuleError.invalidTerminalBridgeMessage
            }
        case "truncated":
            try requireKeys(value, ["type", "sessionID"])
            return .scrollbackTruncated
        default:
            throw CapsuleError.invalidTerminalBridgeMessage
        }
    }

    private var encodedLimit: Int {
        ((maximumPayloadBytes + 2) / 3) * 4
    }

    private func requireKeys(
        _ value: [String: Any],
        _ expected: Set<String>
    ) throws {
        guard Set(value.keys) == expected else {
            throw CapsuleError.invalidTerminalBridgeMessage
        }
    }

    private func exactInteger(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let double = number.doubleValue
        guard double.rounded() == double,
              double >= Double(Int.min),
              double <= Double(Int.max) else { return nil }
        return Int(double)
    }
}

struct TerminalEmulatorOutputGate: Equatable, Sendable {
    let maximumChunkBytes: Int
    private(set) var pendingToken: UInt64?

    init(maximumChunkBytes: Int) {
        self.maximumChunkBytes = maximumChunkBytes
    }

    mutating func begin(token: UInt64, byteCount: Int) throws {
        guard byteCount <= maximumChunkBytes else {
            throw CapsuleError.terminalEmulatorChunkTooLarge
        }
        guard pendingToken == nil else {
            throw CapsuleError.terminalEmulatorBusy
        }
        pendingToken = token
    }

    mutating func acknowledge(token: UInt64) throws {
        guard pendingToken == token else {
            throw CapsuleError.invalidTerminalOutputAcknowledgement
        }
        pendingToken = nil
    }
}
