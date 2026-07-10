# Gate 0 SSH Foundation Benchmark Evidence

## Status

Verified; production concurrency and numeric threshold confirmed on 2026-07-10, and the final implementation passed all Gate 0 checks.

## Measurement contract

Command:

```sh
scripts/test-integration.sh --benchmark
```

The command:

1. starts the existing Apple `container` controlled OpenSSH fixture;
2. captures the real SSH host-key presentation;
3. publishes the controlled OpenSSH container through 20 loopback ports and creates 20 valid, unique Host endpoint tuples;
4. uses the real password authentication and fixed read-only Linux probe;
5. measures concurrency candidates 1, 2, 4, and 8;
6. runs one unrecorded warm-up and ten measured rounds per candidate;
7. records round and per-Host p50/p95 using `ContinuousClock`;
8. asserts 200/200 successful probes per candidate and zero active operation, transport channel, or session channel after each candidate;
9. prints one deterministic JSON report plus a compact human summary;
10. runs the existing secret canary scan over integration state.

The controlled OpenSSH container is published through 20 distinct loopback ports, so all 20 benchmark Hosts satisfy the production uniqueness rule without bypassing product validation.

## Environment

- Date: 2026-07-10
- Product-code baseline: `7ac8829`
- Measured worktree: `34f093d-dirty` (Gate 0 implementation under test)
- macOS: 27.0
- Architecture: arm64
- Xcode: 27.0, build 27A5209h
- Swift: 6.4, swiftlang-6.4.0.25.4, clang-2100.3.25.1
- Apple `container`: CLI 1.1.0, commit 5973b9c
- Authentication: password
- Probe timeout: 8 seconds
- Host count: 20
- Fixture: one controlled OpenSSH container published through 20 loopback ports

## Results

### Run 1 — completed 2026-07-10 19:55:29 +08

| Concurrency | Round p50 | Round p95 | Host p95 | Success | Failure | Cancel | Peak | Resources after |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| 1 | 5341.13 ms | 5500.89 ms | 5176.71 ms | 200 | 0 | 0 | 1 | 0/0/0 |
| 2 | 2702.40 ms | 2842.65 ms | 2702.35 ms | 200 | 0 | 0 | 2 | 0/0/0 |
| 4 | 1514.16 ms | 1593.24 ms | 1543.61 ms | 200 | 0 | 0 | 4 | 0/0/0 |
| 8 | 966.06 ms | 1077.67 ms | 1019.34 ms | 200 | 0 | 0 | 8 | 0/0/0 |

### Run 2 — completed 2026-07-10 19:57:49 +08

| Concurrency | Round p50 | Round p95 | Host p95 | Success | Failure | Cancel | Peak | Resources after |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| 1 | 5357.96 ms | 5538.28 ms | 5263.37 ms | 200 | 0 | 0 | 1 | 0/0/0 |
| 2 | 2737.19 ms | 2843.89 ms | 2737.13 ms | 200 | 0 | 0 | 2 | 0/0/0 |
| 4 | 1477.47 ms | 1623.73 ms | 1533.33 ms | 200 | 0 | 0 | 4 | 0/0/0 |
| 8 | 965.51 ms | 1082.31 ms | 1011.67 ms | 200 | 0 | 0 | 8 | 0/0/0 |

`Resources after` is active operations / transport channels / session channels.

## Interpretation

- Concurrency 8 reduced the worst observed round p95 from concurrency 4 by about 33%.
- Concurrency 8 repeated within 0.5% at p95: 1077.67 ms and 1082.31 ms.
- No candidate produced a failure, cancellation, or leaked tracked SSH resource.
- The result supports a production concurrency limit of 8 for Gate 0.
- A 1500 ms round-p95 threshold leaves about 28% headroom over the worst measured concurrency-8 result.

## Proposed performance gate

Confirmed on 2026-07-10:

- Production concurrency limit: **8**
- Reference threshold: **20 Host round p95 <= 1500 ms**
- Repeatability: **two consecutive benchmark runs must each pass**
- Applicability: the hard threshold applies to the recorded arm64/macOS/Xcode/Apple-`container` fixture class. Results from materially different machines or runtimes are recorded and compared but need a new confirmed baseline before serving as a hard release gate.
- Correctness remains absolute on every environment: 200/200 success per candidate, zero unexpected cancellations, and zero active operation/transport/session resources after each candidate.

## Final verification

| Check | Command | Result |
| --- | --- | --- |
| Clean build | `scripts/build.sh --clean` | PASS, 114.04 s |
| Unit tests | `scripts/test.sh` | PASS, 63 tests, 0 failures, 4 controlled-fixture skips |
| Real SSH integration | `scripts/test-integration.sh` | PASS: password/key/protected-key, trust, auth failure, timeout/cancel, changed key, Last-Known, secret isolation |
| Performance repeatability | `scripts/test-integration.sh --benchmark` twice | PASS: 1077.67 ms and 1082.31 ms concurrency-8 round p95 |
| Secret scan | `scripts/secret-scan.sh` | PASS: source policy and git diff scans |
| Package | `scripts/package-app.sh` | PASS, release build 153.68 s, `build/Capsule.app` created |
| Bundle metadata | `plutil -lint build/Capsule.app/Contents/Info.plist` | PASS |
| Signature verification | `codesign --verify --deep --strict build/Capsule.app` | PASS |
| Launch | `scripts/launch.sh --verify` | PASS |
| Diff formatting | `git diff --check` | PASS |
| Scope scan | Gate 1/runtime symbol scan across `Sources`, `Tests`, `Package.swift` | PASS, no Gate 1 implementation/dependency |

Dependency builds emitted the existing `swift-sodium` installation suggestion and a transitive BigInt watchOS deprecation warning; neither affected build or test results.

## Limitations

- Twenty Hosts share one local OpenSSH container through distinct loopback ports; this measures Capsule scheduling, connection/session lifecycle, parsing, and persistence overhead, not WAN diversity or independent-server load.
- The fixture uses password authentication. The normal real integration suite separately covers password, private key, and passphrase-protected private key.
- A local benchmark cannot predict remote server throttling or variable network latency; timeout/cancellation correctness is verified independently.
