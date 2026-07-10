import Foundation

public enum LinuxProbeDefinition {
    public static let maximumOutputBytes = 16 * 1_024

    public static let command = #"""
LC_ALL=C sh -c 'read _ u1 n1 s1 i1 w1 q1 z1 t1 g1 gn1 < /proc/stat; sleep 0.2; read _ u2 n2 s2 i2 w2 q2 z2 t2 g2 gn2 < /proc/stat; total1=$((u1+n1+s1+i1+w1+q1+z1+t1)); total2=$((u2+n2+s2+i2+w2+q2+z2+t2)); dt=$((total2-total1)); di=$(((i2+w2)-(i1+w1))); awk -v dt="$dt" -v di="$di" "BEGIN { if (dt > 0) printf \"cpu_percent=%.2f\\n\", ((dt-di)*100)/dt; else print \"cpu_percent=unknown\" }"; awk "/^MemTotal:/ { total=\$2 } /^MemAvailable:/ { available=\$2 } END { if (total > 0) printf \"memory_percent=%.2f\\n\", ((total-available)*100)/total; else print \"memory_percent=unknown\" }" /proc/meminfo; df -P / | awk "NR==2 { gsub(/%/, \"\", \$5); print \"disk_percent=\" \$5 }"; awk "{ printf \"uptime_seconds=%.0f\\n\", \$1 }" /proc/uptime'
"""#
}

public enum LinuxProbeParser {
    private static let allowedKeys: Set<String> = [
        "cpu_percent", "memory_percent", "disk_percent", "uptime_seconds"
    ]
    private static let maximumValueLength = 128

    public static func parse(
        _ data: Data,
        hostID: UUID,
        sampledAt: Date = Date(),
        latencyMilliseconds: Double
    ) throws -> HostSnapshot {
        guard data.count <= LinuxProbeDefinition.maximumOutputBytes else {
            throw CapsuleError.probeOutputTooLarge
        }
        guard let output = String(data: data, encoding: .utf8) else {
            throw CapsuleError.probeParseFailed
        }
        guard !output.unicodeScalars.contains(where: { scalar in
            scalar.value == 0 || (scalar.value < 0x20 && scalar.value != 0x0A && scalar.value != 0x0D)
        }) else {
            throw CapsuleError.probeParseFailed
        }

        var values: [String: String] = [:]
        for line in output.split(whereSeparator: \Character.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { throw CapsuleError.probeParseFailed }
            let key = String(parts[0])
            let value = String(parts[1])
            guard allowedKeys.contains(key),
                  values[key] == nil,
                  value.count <= maximumValueLength else {
                throw CapsuleError.probeParseFailed
            }
            values[key] = value
        }

        var errors: [String: String] = [:]
        let cpu = percentage(for: "cpu_percent", values: values, errors: &errors)
        let memory = percentage(for: "memory_percent", values: values, errors: &errors)
        let disk = percentage(for: "disk_percent", values: values, errors: &errors)
        let uptime = nonnegativeNumber(for: "uptime_seconds", values: values, errors: &errors)

        guard cpu != nil || memory != nil || disk != nil || uptime != nil else {
            throw CapsuleError.probeParseFailed
        }

        return HostSnapshot(
            hostID: hostID,
            sampledAt: sampledAt,
            latencyMilliseconds: latencyMilliseconds,
            cpuPercent: cpu,
            memoryPercent: memory,
            diskPercent: disk,
            uptimeSeconds: uptime,
            fieldErrors: errors
        )
    }

    private static func percentage(
        for key: String,
        values: [String: String],
        errors: inout [String: String]
    ) -> Double? {
        guard let value = values[key], let number = Double(value), number.isFinite,
              (0...100).contains(number) else {
            errors[key] = values[key] == nil ? "Missing from probe output" : "Invalid percentage"
            return nil
        }
        return number
    }

    private static func nonnegativeNumber(
        for key: String,
        values: [String: String],
        errors: inout [String: String]
    ) -> Double? {
        guard let value = values[key], let number = Double(value), number.isFinite, number >= 0 else {
            errors[key] = values[key] == nil ? "Missing from probe output" : "Invalid nonnegative number"
            return nil
        }
        return number
    }
}
