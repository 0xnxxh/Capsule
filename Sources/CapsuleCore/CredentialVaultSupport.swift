import Clibsodium
import Foundation

extension Data {
    mutating func appendInteger(_ value: Int) {
        var integer = Int64(value).bigEndian
        Swift.withUnsafeBytes(of: &integer) { append(contentsOf: $0) }
    }
}

func zeroize(_ bytes: inout [UInt8]) {
    bytes.withUnsafeMutableBytes { buffer in
        guard let baseAddress = buffer.baseAddress else { return }
        sodium_memzero(baseAddress, buffer.count)
    }
    bytes.removeAll(keepingCapacity: false)
}
