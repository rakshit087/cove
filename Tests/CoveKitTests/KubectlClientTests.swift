import Testing
import Foundation
@testable import CoveKit

/// A fake `kubectl` shell script in a temp dir. Records argv (one line per call).
final class FakeKubectl {
    let dir: URL
    let script: URL
    let argvLog: URL
    var path: String { script.path }

    init(podsJSON: String = #"{"items":[]}"#) throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("fake-kubectl-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        script = dir.appendingPathComponent("kubectl")
        argvLog = dir.appendingPathComponent("argv.log")
        try podsJSON.write(to: dir.appendingPathComponent("pods.json"), atomically: true, encoding: .utf8)
        // $1 $2 are "--context <ctx>"; the command starts at $3.
        let body = """
        #!/bin/sh
        echo "$@" >> "\(argvLog.path)"
        if [ "$2" = "missing" ]; then echo 'error: context "missing" does not exist' >&2; exit 1; fi
        case "$3" in
          get)
            case "$4" in
              --raw) echo ok ;;
              pods) cat "\(dir.path)/pods.json" ;;
              *) echo '{"items":[]}' ;;
            esac ;;
          logs)
            echo "line one"; echo "line two" >&2; echo "line three" ;;
          *) exit 0 ;;
        esac
        """
        try body.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    }

    deinit { try? FileManager.default.removeItem(at: dir) }

    func calls() -> [String] {
        ((try? String(contentsOf: argvLog, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }
}

@Suite struct KubectlClientTests {
    @Test func missingKubectl() async {
        let k = KubectlClient(context: "colima", discoveryCandidates: [], discoveryPATH: "/nonexistent")
        #expect(!k.isInstalled())
        #expect(await k.isReachable() == false)
        await #expect(throws: KubernetesError.kubectlNotFound) { try await k.namespaces() }
    }

    @Test func discoveryFindsKubectlOnPATH() throws {
        let fake = try FakeKubectl()
        let k = KubectlClient(context: "colima", discoveryCandidates: [], discoveryPATH: "/nonexistent:" + fake.dir.path)
        #expect(k.binaryPath() == fake.path)
    }

    @Test func colimaProfileContext() {
        #expect(KubectlClient(colimaProfile: "default").context == "colima")
        #expect(KubectlClient(colimaProfile: "dev").context == "colima-dev")
    }

    @Test func listCallsPassContextAndScope() async throws {
        let json = #"{"items":[{"metadata":{"name":"p","namespace":"web"},"spec":{"containers":[{"name":"c","image":"i"}]},"status":{"phase":"Running"}}]}"#
        let fake = try FakeKubectl(podsJSON: json)
        let k = KubectlClient(context: "colima-dev", binaryPath: fake.path)
        let pods = try await k.pods(namespace: nil)
        #expect(pods.map(\.name) == ["p"])
        _ = try await k.pods(namespace: "web")
        _ = try await k.deployments(namespace: nil)
        _ = try await k.services(namespace: "web")
        _ = try await k.namespaces()
        #expect(fake.calls() == [
            "--context colima-dev get pods -A -o json",
            "--context colima-dev get pods -n web -o json",
            "--context colima-dev get deployments -A -o json",
            "--context colima-dev get services -n web -o json",
            "--context colima-dev get namespaces -o json",
        ])
    }

    @Test func actions() async throws {
        let fake = try FakeKubectl()
        let k = KubectlClient(context: "colima", binaryPath: fake.path)
        try await k.deletePod(namespace: "web", name: "p1")
        try await k.restartDeployment(namespace: "web", name: "api")
        try await k.scaleDeployment(namespace: "web", name: "api", replicas: 3)
        try await k.scaleDeployment(namespace: "web", name: "api", replicas: -1)
        try await k.deleteDeployment(namespace: "web", name: "api")
        try await k.deleteService(namespace: "web", name: "api")
        #expect(fake.calls() == [
            "--context colima delete pod p1 -n web --wait=false",
            "--context colima rollout restart deployment/api -n web",
            "--context colima scale deployment/api --replicas=3 -n web",
            "--context colima scale deployment/api --replicas=0 -n web",
            "--context colima delete deployment api -n web --wait=false",
            "--context colima delete service api -n web --wait=false",
        ])
    }

    @Test func reachability() async throws {
        let fake = try FakeKubectl()
        #expect(await KubectlClient(context: "colima", binaryPath: fake.path).isReachable())
        #expect(await KubectlClient(context: "missing", binaryPath: fake.path).isReachable() == false)
    }

    @Test func failureCarriesStderr() async throws {
        let fake = try FakeKubectl()
        let k = KubectlClient(context: "missing", binaryPath: fake.path)
        do {
            _ = try await k.pods(namespace: nil)
            Issue.record("expected failure")
        } catch let KubernetesError.commandFailed(command, code, stderr) {
            #expect(command == "kubectl --context missing get pods -A -o json")
            #expect(code == 1)
            #expect(stderr.contains("does not exist"))
        }
    }

    @Test func logArguments() {
        #expect(KubectlClient.logArguments(namespace: "web", name: "p", container: nil, tail: 200, follow: false)
                == ["logs", "p", "-n", "web", "--tail=200"])
        #expect(KubectlClient.logArguments(namespace: "web", name: "p", container: "c", tail: 50, follow: true)
                == ["logs", "p", "-n", "web", "--tail=50", "-c", "c", "-f"])
    }

    @Test func logsStream() async throws {
        let fake = try FakeKubectl()
        let k = KubectlClient(context: "colima", binaryPath: fake.path)
        var lines: [String] = []
        for try await l in k.podLogs(namespace: "web", name: "p", container: "c", tail: 10, follow: false) {
            lines.append(l)
        }
        #expect(Set(lines) == ["line one", "line two", "line three"])
        #expect(fake.calls() == ["--context colima logs p -n web --tail=10 -c c"])
    }
}

@Suite struct ColimaKubernetesTests {
    @Test func kubernetesArguments() {
        #expect(ColimaCLI.kubernetesArguments("start", profile: "work") == ["kubernetes", "start", "--profile", "work"])
    }

    @Test func startAndStopKubernetes() async throws {
        let fake = try FakeColima()
        let cli = ColimaCLI(binaryPath: fake.path)
        for try await _ in cli.startKubernetes(profile: "default") {}
        try await cli.stopKubernetes(profile: "default")
        #expect(fake.calls() == ["kubernetes start --profile default", "kubernetes stop --profile default"])
    }

    @Test func mockColimaTracksKubernetes() async throws {
        let mock = MockColima()
        #expect(try await mock.status(profile: "default").kubernetes == false)
        for try await _ in mock.startKubernetes(profile: "default") {}
        #expect(try await mock.status(profile: "default").kubernetes == true)
        try await mock.stopKubernetes(profile: "default")
        #expect(try await mock.status(profile: "default").kubernetes == false)
    }
}

@Suite struct MockKubernetesTests {
    @Test func filtersByNamespace() async throws {
        let k = MockKubernetes()
        let all = try await k.pods(namespace: nil)
        let web = try await k.pods(namespace: "web")
        #expect(all.count > web.count)
        #expect(web.allSatisfy { $0.namespace == "web" })
    }

    @Test func deletingManagedPodReplacesIt() async throws {
        let k = MockKubernetes()
        let before = try await k.pods(namespace: "web")
        let target = try #require(before.first { $0.ownerKind == "ReplicaSet" })
        try await k.deletePod(namespace: "web", name: target.name)
        let after = try await k.pods(namespace: "web")
        #expect(after.count == before.count)
        #expect(!after.contains { $0.name == target.name })
    }

    @Test func deletingBarePodRemovesIt() async throws {
        let k = MockKubernetes()
        try await k.deletePod(namespace: "default", name: "debug")
        #expect(try await k.pods(namespace: "default").isEmpty)
    }

    @Test func scaleChangesPodCount() async throws {
        let k = MockKubernetes()
        try await k.scaleDeployment(namespace: "web", name: "frontend", replicas: 4)
        var pods = try await k.pods(namespace: "web").filter { $0.ownerName?.hasPrefix("frontend-") == true }
        #expect(pods.count == 4)
        #expect(try await k.deployments(namespace: "web").first { $0.name == "frontend" }?.readyText == "4/4")
        try await k.scaleDeployment(namespace: "web", name: "frontend", replicas: 0)
        pods = try await k.pods(namespace: "web").filter { $0.ownerName?.hasPrefix("frontend-") == true }
        #expect(pods.isEmpty)
        try await k.scaleDeployment(namespace: "web", name: "frontend", replicas: 1)
        pods = try await k.pods(namespace: "web").filter { $0.ownerName?.hasPrefix("frontend-") == true }
        #expect(pods.count == 1)
    }

    @Test func notInstalledThrows() async {
        let k = MockKubernetes(installed: false)
        await #expect(throws: KubernetesError.kubectlNotFound) { try await k.namespaces() }
    }
}
