import Testing
import Foundation
@testable import CoveKit

@Suite struct ContainerStatsTests {
    @Test func decodesEngineStatsAndComputesLikeDockerCLI() throws {
        let json = #"""
        {"cpu_stats":{"cpu_usage":{"total_usage":3000000000},"system_cpu_usage":110000000000,"online_cpus":4},
         "precpu_stats":{"cpu_usage":{"total_usage":2000000000},"system_cpu_usage":100000000000,"online_cpus":4},
         "memory_stats":{"usage":209715200,"limit":8589934592,"stats":{"inactive_file":10485760}},
         "networks":{"eth0":{"rx_bytes":1000,"tx_bytes":500},"eth1":{"rx_bytes":24,"tx_bytes":12}}}
        """#
        let s = StatsSample(try JSONDecoder().decode(ContainerStats.self, from: Data(json.utf8)))
        #expect(abs(s.cpuPercent - 40) < 0.001)   // 1e9 / 1e10 × 4 cores × 100
        #expect(s.memoryUsed == 200 << 20 - 10 << 20)
        #expect(s.memoryLimit == 8 << 30)
        #expect(s.networkRx == 1024)
        #expect(s.networkTx == 512)
    }

    @Test func emptyPreviousReadingGivesZeroCPU() {
        let s = StatsSample(ContainerStats(cpuStats: .init(total: 5, system: 10, onlineCPUs: 2),
                                           precpuStats: nil, memoryStats: nil, networks: nil))
        #expect(s.cpuPercent > 0)
        let none = StatsSample(ContainerStats(cpuStats: nil, precpuStats: nil, memoryStats: nil, networks: nil))
        #expect(none.cpuPercent == 0 && none.memoryUsed == 0)
    }

    @Test func totalAddsUsageAndKeepsLargestLimit() {
        let a = StatsSample(cpuPercent: 10, memoryUsed: 100, memoryLimit: 1000, networkRx: 1, networkTx: 2)
        let b = StatsSample(cpuPercent: 5.5, memoryUsed: 50, memoryLimit: 800, networkRx: 3, networkTx: 4)
        let t = StatsSample.total([a, b])
        #expect(t == StatsSample(cpuPercent: 15.5, memoryUsed: 150, memoryLimit: 1000, networkRx: 4, networkTx: 6))
        #expect(StatsSample.total([]) == nil)
    }

    @Test func sizeDecodesAndDefaultsMissingFields() throws {
        let s = try JSONDecoder().decode(ContainerSize.self, from: Data(#"{"SizeRw":12,"SizeRootFs":34,"Id":"x"}"#.utf8))
        #expect(s == ContainerSize(sizeRw: 12, sizeRootFs: 34))
        let empty = try JSONDecoder().decode(ContainerSize.self, from: Data("{}".utf8))
        #expect(empty == ContainerSize(sizeRw: 0, sizeRootFs: 0))
    }
}
