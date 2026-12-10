// Puts a release on the App Store (D25, docs/APP-STORE.md "Build and upload"): waits for the uploaded build to be
// processed, makes or reuses the version in App Store Connect, sets What's New from CHANGELOG.md, picks the build, sets
// "release once approved", and submits it for review. With the App Store Connect API key the release workflow already
// uploads with (it needs the App Manager or Admin role); no Apple ID, no packages.
//
//   swift scripts/app_store_submit.swift <version> <build> [--dry-run]
//   swift scripts/app_store_submit.swift <version> --whats-new
//
// <version> is MARKETING_VERSION (1.11), <build> the uploaded build number (CURRENT_PROJECT_VERSION). --dry-run reads
// and reports, changing nothing; --whats-new prints the text it would send. The key comes from ASC_KEY_ID,
// ASC_ISSUER_ID and ASC_KEY_PATH (the .p8 file). Run from the repo's root.
import CryptoKit
import Foundation

let bundleID = "com.luisten.ferry-messenger"
let args = Array(CommandLine.arguments.dropFirst())
let dryRun = args.contains("--dry-run")
let positional = args.filter { !$0.hasPrefix("--") }
guard let version = positional.first else {
    fail("usage: swift scripts/app_store_submit.swift <version> <build> [--dry-run] | <version> --whats-new")
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("app_store_submit: \(message)\n".utf8))
    exit(1)
}

// MARK: What's New: the version's CHANGELOG section as plain text, one "• " line per entry (headings dropped).

func whatsNew(for version: String) -> String {
    guard let changelog = try? String(contentsOfFile: "CHANGELOG.md", encoding: .utf8) else { fail("no CHANGELOG.md here") }
    let lines = changelog.components(separatedBy: "\n")
    guard let start = lines.firstIndex(where: { $0.hasPrefix("## [\(version)] - ") }) else {
        fail("CHANGELOG.md has no '## [\(version)] - YYYY-MM-DD' section")
    }
    var entries: [String] = []
    var prefix = ""  // Added and Changed read as they are; a fix says it's one ("Fixed: …")
    for line in lines[(start + 1)...] {
        if line.hasPrefix("## [") || line.hasPrefix("[") { break }  // the next version, or the links at the end
        if line.hasPrefix("### ") {
            let heading = line.dropFirst(4).trimmingCharacters(in: .whitespaces)
            prefix = ["Fixed", "Removed", "Security"].contains(heading) ? heading + ": " : ""
        } else if line.hasPrefix("- ") {
            entries.append(prefix + line.dropFirst(2))
        } else if line.hasPrefix("  "), !entries.isEmpty {
            entries[entries.count - 1] += " " + line.trimmingCharacters(in: .whitespaces)
        }
    }
    guard !entries.isEmpty else { fail("CHANGELOG.md's \(version) section has no entries") }
    let plain = entries.map { entry in
        var text = entry.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        for mark in ["**", "`"] { text = text.replacingOccurrences(of: mark, with: "") }
        return "• " + text
    }.joined(separator: "\n")
    guard plain.count <= 4000 else { fail("What's New is \(plain.count) characters; the App Store takes 4000") }
    return plain
}

let notes = whatsNew(for: version)
if args.contains("--whats-new") { print(notes); exit(0) }
guard positional.count == 2 else { fail("give the build number too") }
let build = positional[1]

// MARK: The API: a JWT signed with the key (ES256), renewed every 10 minutes (they may last 20).

let env = ProcessInfo.processInfo.environment
guard let keyID = env["ASC_KEY_ID"], let issuer = env["ASC_ISSUER_ID"], let keyPath = env["ASC_KEY_PATH"],
      let pem = try? String(contentsOfFile: keyPath, encoding: .utf8) else {
    fail("set ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH (the .p8 file)")
}
guard let key = try? P256.Signing.PrivateKey(pemRepresentation: pem) else { fail("\(keyPath) isn't an App Store Connect .p8 key") }

func base64URL(_ data: Data) -> String {
    data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

var token = ""
var tokenMade = Date.distantPast
func currentToken() throws -> String {
    if Date().timeIntervalSince(tokenMade) < 600 { return token }
    let now = Int(Date().timeIntervalSince1970)
    let header = #"{"alg":"ES256","kid":"\#(keyID)","typ":"JWT"}"#
    let claims = #"{"iss":"\#(issuer)","iat":\#(now),"exp":\#(now + 900),"aud":"appstoreconnect-v1"}"#
    let input = base64URL(Data(header.utf8)) + "." + base64URL(Data(claims.utf8))
    token = input + "." + base64URL(try key.signature(for: Data(input.utf8)).rawRepresentation)
    tokenMade = Date()
    return token
}

typealias JSON = [String: Any]

@discardableResult
func api(_ method: String, _ path: String, _ body: JSON? = nil, allow: Set<Int> = []) async throws -> (Int, JSON) {
    var request = URLRequest(url: URL(string: "https://api.appstoreconnect.apple.com" + path)!)
    request.httpMethod = method
    request.setValue("Bearer \(try currentToken())", forHTTPHeaderField: "Authorization")
    if let body {
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
    }
    let (data, response) = try await URLSession.shared.data(for: request)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    let json = (try? JSONSerialization.jsonObject(with: data)) as? JSON ?? [:]
    if status >= 400, !allow.contains(status) {
        let errors = (json["errors"] as? [JSON] ?? []).map { "\($0["title"] ?? "") \($0["detail"] ?? "")" }
        fail("\(method) \(path): HTTP \(status) \(errors.joined(separator: "; "))")
    }
    return (status, json)
}

func items(_ json: JSON) -> [JSON] { json["data"] as? [JSON] ?? [] }
func attributes(_ item: JSON) -> JSON { item["attributes"] as? JSON ?? [:] }
func id(_ item: JSON) -> String { item["id"] as? String ?? "" }
func say(_ line: String) { print(line); fflush(stdout) }

// MARK: The app and its build

let (_, apps) = try await api("GET", "/v1/apps?filter[bundleId]=\(bundleID)&fields[apps]=bundleId,name")
guard let app = items(apps).first else { fail("no app with bundle ID \(bundleID) for this key") }
let appID = id(app)
say("App: \(attributes(app)["name"] ?? bundleID) (\(appID))")

// Apple processes an upload for a few minutes to half an hour; poll up to an hour.
var buildID = ""
let buildQuery = "/v1/builds?filter[app]=\(appID)&filter[version]=\(build)&filter[preReleaseVersion.version]=\(version)"
    + "&fields[builds]=version,processingState&limit=1"
for attempt in 0..<60 {
    let (_, builds) = try await api("GET", buildQuery)
    let state = items(builds).first.map { attributes($0)["processingState"] as? String ?? "?" }
    switch state {
    case "VALID":
        buildID = id(items(builds)[0])
    case "FAILED", "INVALID":
        fail("build \(version) (\(build)) is \(state!) in App Store Connect")
    default:
        if dryRun { say("Build \(version) (\(build)): \(state ?? "not in App Store Connect yet") (dry run: not waiting)") }
        else if attempt % 5 == 0 { say("Build \(version) (\(build)): \(state ?? "not there yet"), waiting…") }
    }
    if !buildID.isEmpty || dryRun { break }
    try await Task.sleep(for: .seconds(60))
}
if buildID.isEmpty, !dryRun { fail("build \(version) (\(build)) wasn't processed within an hour: re-run this job") }
if !buildID.isEmpty { say("Build \(version) (\(build)): processed") }

// MARK: The version: this one if it exists, else one being prepared (renamed), else a new one

let editable: Set<String> = ["PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"]
let (_, versions) = try await api("GET", "/v1/apps/\(appID)/appStoreVersions?filter[platform]=IOS"
    + "&fields[appStoreVersions]=versionString,appStoreState,releaseType&limit=20")
func storeState(_ item: JSON) -> String { attributes(item)["appStoreState"] as? String ?? "?" }
if dryRun {
    let recent = items(versions).prefix(3).map { "\(attributes($0)["versionString"] ?? "?") \(storeState($0))" }
    say("Recent versions: \(recent.joined(separator: ", "))")
}
var versionID = ""
if let same = items(versions).first(where: { attributes($0)["versionString"] as? String == version }) {
    guard editable.contains(storeState(same)) else {
        if ["WAITING_FOR_REVIEW", "IN_REVIEW", "PENDING_DEVELOPER_RELEASE", "PROCESSING_FOR_APP_STORE", "READY_FOR_SALE"].contains(storeState(same)) {
            say("Version \(version) is already \(storeState(same)): nothing to do"); exit(0)
        }
        fail("version \(version) is \(storeState(same)), which can't be edited")
    }
    versionID = id(same)
    say("Version \(version): exists (\(storeState(same)))")
} else if let open = items(versions).first(where: { editable.contains(storeState($0)) }) {
    say("Version \(attributes(open)["versionString"] ?? "?") (\(storeState(open))) is being prepared: \(dryRun ? "would rename" : "renaming") it \(version)")
    if !dryRun {
        try await api("PATCH", "/v1/appStoreVersions/\(id(open))",
                      ["data": ["type": "appStoreVersions", "id": id(open), "attributes": ["versionString": version]]])
    }
    versionID = id(open)
} else {
    say("Version \(version): \(dryRun ? "would be created" : "creating")")
    if !dryRun {
        let (_, made) = try await api("POST", "/v1/appStoreVersions", ["data": [
            "type": "appStoreVersions",
            "attributes": ["platform": "IOS", "versionString": version, "releaseType": "AFTER_APPROVAL"],
            "relationships": ["app": ["data": ["type": "apps", "id": appID]]]]])
        versionID = id(made["data"] as? JSON ?? [:])
    }
}

if dryRun {
    say("What's New:\n\(notes)")
    say("Dry run: would set What's New, pick the build, release once approved, and submit for review.")
    exit(0)
}

// MARK: What's New, the build, "release once approved", then the submission

try await api("PATCH", "/v1/appStoreVersions/\(versionID)",
              ["data": ["type": "appStoreVersions", "id": versionID, "attributes": ["releaseType": "AFTER_APPROVAL"]]])
let (_, localizations) = try await api("GET", "/v1/appStoreVersions/\(versionID)/appStoreVersionLocalizations?fields[appStoreVersionLocalizations]=locale")
guard !items(localizations).isEmpty else { fail("version \(version) has no localizations to put What's New in") }
for localization in items(localizations) {
    try await api("PATCH", "/v1/appStoreVersionLocalizations/\(id(localization))",
                  ["data": ["type": "appStoreVersionLocalizations", "id": id(localization), "attributes": ["whatsNew": notes]]])
    say("What's New (\(attributes(localization)["locale"] ?? "?")): set")
}
try await api("PATCH", "/v1/appStoreVersions/\(versionID)/relationships/build", ["data": ["type": "builds", "id": buildID]])
say("Build \(build): picked")

// A submission not yet sent is reused; the version is added to it (409 if it's there already), then it's sent.
let (_, open) = try await api("GET", "/v1/reviewSubmissions?filter[app]=\(appID)&filter[platform]=IOS&filter[state]=READY_FOR_REVIEW")
var submissionID = items(open).first.map(id) ?? ""
if submissionID.isEmpty {
    let (_, made) = try await api("POST", "/v1/reviewSubmissions", ["data": [
        "type": "reviewSubmissions", "attributes": ["platform": "IOS"],
        "relationships": ["app": ["data": ["type": "apps", "id": appID]]]]])
    submissionID = id(made["data"] as? JSON ?? [:])
}
try await api("POST", "/v1/reviewSubmissionItems", ["data": [
    "type": "reviewSubmissionItems",
    "relationships": ["reviewSubmission": ["data": ["type": "reviewSubmissions", "id": submissionID]],
                      "appStoreVersion": ["data": ["type": "appStoreVersions", "id": versionID]]]]], allow: [409])
try await api("PATCH", "/v1/reviewSubmissions/\(submissionID)",
              ["data": ["type": "reviewSubmissions", "id": submissionID, "attributes": ["submitted": true]]])
say("Ferry Messenger \(version) (\(build)) submitted for review; Apple releases it once approved.")
