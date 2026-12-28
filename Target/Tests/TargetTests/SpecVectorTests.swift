import BlinkengraphsCore
import Foundation
import Testing
@testable import Target

/// The spec's check-up vectors against this code. With GEN=1, writes `expected` instead.
private typealias J = [String: Any]
private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../spec/vectors").standardized
private func eachFile(_ dir: String, _ f: (inout J) throws -> Void) throws {
    let files = try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent(dir), includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
    #expect(!files.isEmpty)
    for u in files {
        let before = try JSONSerialization.jsonObject(with: Data(contentsOf: u)) as! J
        var after = before
        try f(&after)
        if ProcessInfo.processInfo.environment["GEN"] != nil {
            var d = try JSONSerialization.data(withJSONObject: after, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]); d.append(10)
            try d.write(to: u)
        } else { #expect(NSDictionary(dictionary: before).isEqual(to: after), "\(dir)/\(u.lastPathComponent)") }
    }
}
private func cases(_ j: inout J, _ f: (J) throws -> Any) rethrows {
    j["cases"] = try (j["cases"] as! [J]).map { c in var c = c; c["expected"] = try f(c); return c }
}
private func or(_ x: Any?) -> Any { x ?? NSNull() }
private func num(_ x: Any?) -> Double? { (x as? NSNumber)?.doubleValue }
private func options(_ o: J?) -> TargetOptions {
    var r = TargetOptions()
    guard let o else { return r }
    if let v = o["via"] as? String { r.via = v }
    if let v = o["interval_ms"] as? Int { r.intervalMs = v }
    if let v = o["ip_version"] as? String { r.ipVersion = .init(rawValue: v)! }
    if let v = o["off"] as? [String] { r.off = Set(v.map { Check(rawValue: $0)! }) }
    if let v = o["port"] as? Int { r.port = v }
    return r
}
private func find(_ f: J) -> Finding {
    Finding(rule: (f["rule"] as? String).flatMap(Rule.init), domain: FaultDomain(rawValue: f["domain"] as! String)!, severity: Severity(rawValue: f["severity"] as! String)!, headline: f["headline"] as! String)
}
private func out(_ f: Finding) -> J { ["domain": f.domain.rawValue, "severity": f.severity.rawValue, "headline": f.headline] }
private func stat(_ v: Any?) -> ProbeStats? {
    guard let d = v as? J else { return nil }
    return ProbeStats(loss: num(d["loss"])!, rttMs: num(d["rtt_ms"]), baselineMs: num(d["rtt_ms"]), jitterMs: nil)
}
/// `checks` is by label: stats, "waiting", or why it sent nothing.
private func reading(_ text: String, _ checks: J, _ o: J? = nil) -> TargetReading {
    let p = TargetPlan(PingTarget(text)!, options: options(o), defaults: defaults.probeConfig)
    #expect(Set(p.items.map(\.label)) == Set(checks.keys))
    var s: [Probe: ProbeStats] = [:], n: [Probe: Measurements.NotSent] = [:]
    for i in p.items {
        s[i.probe] = stat(checks[i.label])
        if let w = checks[i.label] as? String, w != "waiting" { n[i.probe] = .init(rawValue: w)! }
    }
    return TargetReading(p, stats: s, notSent: n, answered: { s[$0] != nil })
}
private func shownJSON(_ s: TargetJudge.Shown) -> J {
    switch s {
    case .network: ["shows": "network"]
    case .waiting: ["shows": "waiting"]
    case .fine: ["shows": "fine"]
    case .fault(let f): ["shows": "fault", "finding": out(f)]
    }
}
private func vstate(_ s: String) -> VerdictState {
    switch s { case "Off": .off; case "Paused": .paused; case "Offline": .offline("No network connection"); case "Checking": .checking; default: .judged }
}

@Suite(.serialized) struct SpecVectorTests {
    @Test func target() throws {
        try eachFile("target") { j in try cases(&j) { c in
            guard let t = PingTarget(c["text"] as! String) else { return NSNull() }
            return ["host": t.host, "port": or(t.port), "scheme": or(t.web?.rawValue), "name": t.name, "text": t.text, "local": t.isLocal] as J
        } }
    }
    @Test func checks() throws {
        try eachFile("target-checks") { j in
            let p = TargetPlan(PingTarget(j["target"] as! String)!, options: options(j["options"] as? J), defaults: defaults.probeConfig)
            var refs: J = [:]
            for m in p.config.diagnostics.members where m.role.isInternet && m.entry.enabled != false { refs[m.role.rawValue] = p.config.references[m.role]!.map(\.url.url) }
            j["expected"] = ["checks": p.items.map { ["label": $0.label, "url": $0.probe.url] }, "traces": p.traces.map(\.url), "reference_hosts": refs,
                             "diagnostics_via": p.config.diagnostics.via] as J
        }
    }
    @Test func verdict() throws {
        try eachFile("target-verdict") { j in
            var judge = TargetJudge()
            let timing = SettlingTiming(sustainS: num(j["sustain_s"])!, holdS: num(j["hold_s"])!)
            j["steps"] = (j["steps"] as! [J]).map { s in
                var s = s
                let r = reading(s["target"] as? String ?? j["target"] as! String, s["checks"] as! J, j["options"] as? J)
                s["expected"] = shownJSON(judge.judge(r, state: vstate(s["state"] as? String ?? "Judged"), findings: (s["network"] as! [J]).map(find), clock: num(s["at"])!, timing: timing))
                return s
            }
        }
    }
    @Test func answers() throws {
        try eachFile("answer") { j in
            let i = j["input"] as! J, d = i["diagnostics"] as? J ?? [:]
            let by = Dictionary(uniqueKeysWithValues: d.map { (Role(rawValue: $0.key)!, stat($0.value)!) })
            let r = reading(i["target"] as! String, i["checks"] as! J, ["ip_version": "ip4"])
            let state = vstate(i["state"] as? String ?? "Judged")
            var findings: [Finding] = []
            if state == .judged {
                let members = defaults.probeConfig.diagnostics.members.compactMap { m in by[m.role].map { VerdictInput.Member(role: m.role, url: m.entry.url, stat: $0) } }
                findings = Verdict.evaluate(VerdictInput(diagnostics: members, viaVPN: i["via_vpn"] as? Bool ?? false, captivePortal: i["captive_portal"] as? Bool ?? false))
            }
            var judge = TargetJudge()
            _ = judge.judge(r, state: state, findings: findings, clock: 0, timing: defaults.verdict)
            let shown = judge.judge(r, state: state, findings: findings, clock: 60, timing: defaults.verdict)
            if case .fault(let f) = shown { findings = [f] + findings.filter { $0.rule != nil } }
            let c: Answer.Connection = switch i["connection"] as! String { case "wifi": .wifi; case "ethernet": .ethernet; default: .other }
            var a = Answer(state: state, findings: findings, shown: shown, reading: r, device: i["device"] as! String, connection: c, provider: i["provider"] as? String) { by[$0] }
            if let s = i["speed"] as? J {
                a = a.with(Speed(mbps: num(s["down_mbps"])!, upload: num(s["up_mbps"]), began: 0, at: 8, link: Link(interface: "x", gateway: nil), pings: []), device: i["device"] as! String, connection: c)
            }
            j["expected"] = ["severity": or(a.severity?.rawValue), "headline": a.headline, "reason": a.reason, "also": or(a.also)] as J
        }
    }
    @Test func speed() throws {
        try eachFile("speed-test") { j in try cases(&j) { c in
            if let s = c["samples"] as? [[NSNumber]] {
                var m = SpeedMeter(); for x in s { m.add(bytes: x[1].intValue, at: x[0].doubleValue) }
                return or(m.mbps.map { ($0 * 100).rounded() / 100 })
            }
            let s = Speed(mbps: num(c["down_mbps"])!, began: 0, at: 8, link: Link(interface: "x", gateway: nil), pings: [])
            return ["grade": s.grade, "text": s.text, "slow": s.isSlow] as J
        } }
    }
    @Test func address() throws {
        try eachFile("address-line") { j in try cases(&j) { c in
            let r = c["reading"] as? J
            let reading = try r.map { try JSONDecoder().decode(PublicAddressReading.self, from: JSONSerialization.data(withJSONObject: $0)) }
            let b: AddressField.Blocked? = switch c["blocked"] as? String { case "offline": .offline; case "sign-in": .signIn; case "pinned": .pinned; default: nil }
            let f = AddressField(reading, supported: c["supported"] as! Bool, blocked: b)
            return ["text": f.text, "note": or(f.note)] as J
        } }
    }
}
