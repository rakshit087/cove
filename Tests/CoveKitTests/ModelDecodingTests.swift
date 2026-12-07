import Testing
import Foundation
@testable import CoveKit

@Suite struct ModelDecodingTests {
    @Test func decodesContainerSummaryWithMissingFields() throws {
        let json = #"[{"Id":"abc","Names":["/web"],"Image":"nginx","Created":1,"State":"running","Status":"Up","Ports":null,"Labels":null}]"#
        let list = try JSONDecoder().decode([ContainerSummary].self, from: Data(json.utf8))
        #expect(list.first?.displayName == "web")
        #expect(list.first?.ports.isEmpty == true)
        #expect(list.first?.isRunning == true)
    }

    @Test func profileDisplayNameCapitalizesOnlyDefault() {
        #expect(ColimaProfile.displayName(for: "default") == "Default")
        #expect(ColimaProfile.displayName(for: "work") == "work")
        #expect(ColimaProfile.displayName(for: "Default") == "Default")
    }

    @Test func decodesColimaStatus() throws {
        let json = #"{"display_name":"colima","driver":"vz","arch":"aarch64","runtime":"docker","docker_socket":"unix:///Users/x/.colima/default/docker.sock","kubernetes":false,"cpu":4,"memory":8589934592,"disk":107374182400}"#
        let s = try JSONDecoder().decode(ColimaStatus.self, from: Data(json.utf8))
        #expect(s.cpu == 4)
        #expect(s.dockerSocket?.hasSuffix("docker.sock") == true)
    }
}

@Suite struct FormattingTests {
    @Test func vmSizeIsBinary() {
        #expect(Fmt.vmSize(2 << 30) == "2 GB")
        #expect(Fmt.vmSize(20 << 30) == "20 GB")
    }

    @Test func countPluralizesAndShowsFilter() {
        #expect(Fmt.count(0, "image") == "No images")
        #expect(Fmt.count(1, "image") == "1 image")
        #expect(Fmt.count(4, of: 4, "volume") == "4 volumes")
        #expect(Fmt.count(2, of: 4, "network") == "2 of 4 networks")
        #expect(Fmt.count(0, of: 1, "image") == "0 of 1 image")
    }

    @Test func kubeletContainersAreKubernetesManaged() {
        let pod = ContainerSummary(id: "a", names: ["/k8s_coredns_coredns-54bf7_kube-system_1"], image: "x",
                                   created: 0, state: "running", status: "")
        let labelled = ContainerSummary(id: "b", names: ["/other"], image: "x", created: 0, state: "running",
                                        status: "", labels: ["io.kubernetes.pod.name": "coredns"])
        let plain = ContainerSummary(id: "c", names: ["/redis"], image: "redis", created: 0, state: "running", status: "")
        #expect(pod.isKubernetesManaged)
        #expect(labelled.isKubernetesManaged)
        #expect(!plain.isKubernetesManaged)
    }
}
