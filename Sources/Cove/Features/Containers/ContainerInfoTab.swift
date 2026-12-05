import SwiftUI
import CoveKit

struct ContainerInfoTab: View {
    let container: ContainerSummary
    let docker: any DockerAPI

    @State private var detail: ContainerDetail?
    @State private var loadError: String?

    var body: some View {
        Group {
            if let detail {
                form(detail)
            } else if let loadError {
                ContentUnavailableView("Could Not Load Details", systemImage: "exclamationmark.triangle",
                                       description: Text(loadError))
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: container.state + container.status) {
            do {
                detail = try await docker.inspectContainer(id: container.id)
                loadError = nil
            } catch is CancellationError {
            } catch { loadError = error.friendlyMessage }
        }
    }

    /// "Up 7 minutes (healthy)" → ("Up 7 minutes", "healthy"), so the card value fits on one line.
    static func splitStatus(_ s: String) -> (main: String, health: String?) {
        guard let open = s.lastIndex(of: "("), s.hasSuffix(")") else { return (s, nil) }
        let main = s[..<open].trimmingCharacters(in: .whitespaces)
        let health = s[s.index(after: open)..<s.index(before: s.endIndex)]
        return main.isEmpty ? (s, nil) : (main, String(health))
    }

    private func form(_ d: ContainerDetail) -> some View {
        Form {
            // The cards go in the first section's header, which has no grouped box, so they
            // stand on their own like in the group pane and line up with the sections below.
            Section {
                LabeledContent("ID") {
                    HStack(spacing: 4) {
                        Text(String(d.id.prefix(12))).font(Brand.Typography.code).textSelection(.enabled)
                        CopyButton(value: d.id, help: "Copy full ID")
                    }
                }
                LabeledContent("Image") {
                    Text(d.config?.image ?? container.image).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                }
                LabeledContent("State") {
                    HStack(spacing: 6) {
                        StatusDot(state: container.state)
                        Text(d.state?.status ?? container.state)
                    }
                }
                if let created = d.created { LabeledContent("Created", value: Self.date(created)) }
                if let started = d.state?.startedAt, d.state?.running == true {
                    LabeledContent("Started", value: Self.date(started))
                }
                if let cmd = Self.command(d) {
                    LabeledContent("Command") {
                        Text(cmd).font(Brand.Typography.code).lineLimit(2).truncationMode(.middle)
                            .textSelection(.enabled).help(cmd)
                    }
                }
            } header: {
                VStack(alignment: .leading, spacing: Brand.Metrics.sheetSpacing) {
                    let status = Self.splitStatus(container.isRunning ? container.status : container.state.capitalized)
                    StatCards(containers: [container], docker: docker,
                              statusText: status.main, statusDetail: status.health)
                        .textCase(nil)
                    Text("General")
                }
            }

            let ports = ContainerListLogic.publishedPorts(container)
            if !ports.isEmpty {
                Section("Ports") {
                    ForEach(ports, id: \.self) { p in
                        LabeledContent(Fmt.port(p)) {
                            if let pub = p.publicPort {
                                Button("Open in Browser") { Browser.open(port: pub) }
                                    .buttonStyle(.borderless)
                                    .foregroundStyle(.tint)
                                    .help("Open localhost:\(pub) in the browser")
                            }
                        }
                    }
                }
            }

            let nets = (d.networkSettings?.networks ?? [:]).sorted { $0.key < $1.key }
            if !nets.isEmpty {
                Section("Networks") {
                    ForEach(nets, id: \.key) { name, ep in
                        LabeledContent(name) {
                            Text(ep.ipAddress.flatMap { $0.isEmpty ? nil : $0 } ?? "—").font(Brand.Typography.code).textSelection(.enabled)
                        }
                    }
                }
            }

            if let mounts = d.mounts, !mounts.isEmpty {
                Section("Mounts") {
                    ForEach(Array(mounts.enumerated()), id: \.offset) { _, m in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.destination ?? "").textSelection(.enabled)
                            Text("\(m.source ?? "") · \(m.type ?? "")\(m.rw == false ? " · read-only" : "")")
                                .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }
                }
            }

            if let env = d.config?.env, !env.isEmpty {
                Section {
                    DisclosureGroup("Environment (\(env.count))") {
                        ForEach(env, id: \.self) { Text($0).font(Brand.Typography.codeSmall).textSelection(.enabled) }
                    }
                }
            }

            let labels = (d.config?.labels ?? container.labels).sorted { $0.key < $1.key }
            if !labels.isEmpty {
                Section {
                    DisclosureGroup("Labels (\(labels.count))") {
                        ForEach(labels, id: \.key) { k, v in
                            LabeledContent(k) { Text(v).textSelection(.enabled) }.font(.caption)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private static func command(_ d: ContainerDetail) -> String? {
        let parts = (d.config?.entrypoint ?? []) + (d.config?.cmd ?? [])
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private static func date(_ iso: String) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let g = ISO8601DateFormatter()
        guard let d = f.date(from: iso) ?? g.date(from: iso) else { return iso }
        return d.formatted(date: .abbreviated, time: .shortened)
    }
}
