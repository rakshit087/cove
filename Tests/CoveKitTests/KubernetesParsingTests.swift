import Testing
import Foundation
@testable import CoveKit

@Suite struct KubernetesParsingTests {
    @Test func namespaces() throws {
        let json = #"""
        {"apiVersion":"v1","kind":"List","items":[
          {"metadata":{"name":"default","creationTimestamp":"2026-12-01T10:00:00Z","uid":"a"},"spec":{"finalizers":["kubernetes"]},"status":{"phase":"Active"}},
          {"metadata":{"name":"old","creationTimestamp":"2026-12-02T10:00:00Z"},"status":{"phase":"Terminating"}}
        ]}
        """#
        let ns = try KubernetesParsing.parseNamespaces(Data(json.utf8))
        #expect(ns.map(\.name) == ["default", "old"])
        #expect(ns[1].phase == "Terminating")
        #expect(ns[0].createdAt == ISO8601DateFormatter().date(from: "2026-12-01T10:00:00Z"))
    }

    @Test func podsRunningCrashingAndTerminating() throws {
        let json = #"""
        {"kind":"List","items":[
          {"metadata":{"name":"web-1","namespace":"apps","creationTimestamp":"2026-12-05T07:00:00Z",
                       "labels":{"app":"web"},
                       "ownerReferences":[{"apiVersion":"apps/v1","kind":"ReplicaSet","name":"web-6c7b","controller":true,"uid":"x"}]},
           "spec":{"nodeName":"colima","containers":[{"name":"nginx","image":"nginx:1.27"},{"name":"side","image":"busybox"}]},
           "status":{"phase":"Running","podIP":"10.42.0.9","containerStatuses":[
             {"name":"nginx","ready":true,"restartCount":0,"state":{"running":{"startedAt":"2026-12-05T07:00:05Z"}}},
             {"name":"side","ready":false,"restartCount":4,"state":{"waiting":{"reason":"CrashLoopBackOff","message":"back-off"}}}
           ]}},
          {"metadata":{"name":"bare","namespace":"default","deletionTimestamp":"2026-12-05T07:30:00Z"},
           "spec":{"containers":[{"name":"c","image":"alpine"}]},
           "status":{"phase":"Running","containerStatuses":[{"name":"c","ready":true,"restartCount":0,"state":{"running":{}}}]}},
          {"metadata":{"name":"new","namespace":"default"},
           "spec":{"containers":[{"name":"c","image":"alpine"}]},
           "status":{"phase":"Pending"}}
        ]}
        """#
        let pods = try KubernetesParsing.parsePods(Data(json.utf8))
        #expect(pods.count == 3)

        let web = pods[0]
        #expect(web.id == "apps/web-1")
        #expect(web.readyText == "1/2")
        #expect(web.restarts == 4)
        #expect(web.statusText == "CrashLoopBackOff")
        #expect(web.health == .failed)
        #expect(web.ownerKind == "ReplicaSet")
        #expect(web.isManaged)
        #expect(web.labels == ["app": "web"])
        #expect(web.node == "colima")
        #expect(web.podIP == "10.42.0.9")
        #expect(web.containers[0].state == "running")
        #expect(web.containers[1].reason == "CrashLoopBackOff")

        #expect(pods[1].statusText == "Terminating")
        #expect(pods[1].health == .pending)
        #expect(!pods[1].isManaged)

        #expect(pods[2].statusText == "Pending")
        #expect(pods[2].readyText == "0/1")
        #expect(pods[2].containers[0].state == nil)
    }

    @Test func completedJobPodIsSucceeded() throws {
        let json = #"""
        {"items":[{"metadata":{"name":"job-x","namespace":"default","ownerReferences":[{"kind":"Job","name":"job"}]},
          "spec":{"containers":[{"name":"c","image":"alpine"}]},
          "status":{"phase":"Succeeded","containerStatuses":[{"name":"c","ready":false,"restartCount":0,
            "state":{"terminated":{"reason":"Completed","exitCode":0}}}]}}]}
        """#
        let pod = try #require(try KubernetesParsing.parsePods(Data(json.utf8)).first)
        #expect(pod.statusText == "Succeeded")
        #expect(pod.health == .succeeded)
    }

    @Test func deployments() throws {
        let json = #"""
        {"items":[
          {"metadata":{"name":"web","namespace":"apps","creationTimestamp":"2026-12-05T07:00:00Z"},
           "spec":{"replicas":3,"selector":{"matchLabels":{"app":"web"}},
                   "template":{"spec":{"containers":[{"name":"nginx","image":"nginx:1.27"},{"name":"s","image":"envoy"}]}}},
           "status":{"replicas":3,"readyReplicas":2,"updatedReplicas":3,"availableReplicas":2}},
          {"metadata":{"name":"idle","namespace":"apps"},
           "spec":{"replicas":0,"template":{"spec":{"containers":[{"name":"c","image":"alpine"}]}}},
           "status":{}},
          {"metadata":{"name":"nospec","namespace":"apps"},"spec":{},"status":{}}
        ]}
        """#
        let d = try KubernetesParsing.parseDeployments(Data(json.utf8))
        #expect(d[0].readyText == "2/3")
        #expect(!d[0].isHealthy)
        #expect(d[0].images == ["nginx:1.27", "envoy"])
        #expect(d[0].selector == ["app": "web"])
        #expect(d[1].readyText == "0/0")
        #expect(d[1].isHealthy)
        #expect(d[2].replicas == 1)
    }

    @Test func services() throws {
        let json = #"""
        {"items":[
          {"metadata":{"name":"kubernetes","namespace":"default"},
           "spec":{"type":"ClusterIP","clusterIP":"10.43.0.1","ports":[{"name":"https","port":443,"protocol":"TCP","targetPort":6443}]},
           "status":{"loadBalancer":{}}},
          {"metadata":{"name":"web","namespace":"apps"},
           "spec":{"type":"LoadBalancer","clusterIP":"10.43.5.5","selector":{"app":"web"},
                   "ports":[{"port":80,"targetPort":"http","nodePort":31080,"protocol":"TCP"}]},
           "status":{"loadBalancer":{"ingress":[{"ip":"192.168.106.2","ipMode":"VIP"}]}}},
          {"metadata":{"name":"db","namespace":"apps"},"spec":{"type":"ClusterIP","clusterIP":"None","ports":[{"port":5432}]}},
          {"metadata":{"name":"ext","namespace":"apps"},"spec":{"type":"ExternalName","externalName":"db.example.com"}}
        ]}
        """#
        let s = try KubernetesParsing.parseServices(Data(json.utf8))
        #expect(s[0].ports.first?.targetPort == "6443")
        #expect(s[0].ports.first?.text == "443/TCP")
        #expect(s[1].externalAddresses == ["192.168.106.2"])
        #expect(s[1].ports.first?.text == "80:31080/TCP")
        #expect(s[1].ports.first?.targetPort == "http")
        #expect(s[2].clusterIP == nil)
        #expect(s[2].ports.first?.proto == "TCP")
        #expect(s[3].externalAddresses == ["db.example.com"])
        #expect(s[3].ports.isEmpty)
    }

    @Test func badJSONThrowsDecoding() {
        #expect(throws: KubernetesError.self) { try KubernetesParsing.parsePods(Data("nope".utf8)) }
    }

    @Test func colimaContextNames() {
        #expect(colimaKubeContext(profile: "default") == "colima")
        #expect(colimaKubeContext(profile: "work") == "colima-work")
    }
}
