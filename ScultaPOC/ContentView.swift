import SwiftUI

private enum Preset: String, CaseIterable, Identifiable {
    case flange = "Flange plate"
    case gear = "Spur gear"
    case enclosure = "Open enclosure"
    case nut = "Hex nut"

    var id: String { rawValue }

    var script: String {
        switch self {
        case .flange:
            return """
            flange = box(4, 2, 0.4)
              | mat("brushed_steel", color=(0.55, 0.68, 0.85), metallic=0.9, roughness=0.25)
              | cut(cyl(0.5, 1))
              | cut(cyl(0.25, 1), at=[(-1.4,-0.5,0), (-1.4,0.5,0), (1.4,-0.5,0), (1.4,0.5,0)])
            """
        case .gear:
            return "gear1 = gear(16, m=1, h=2, bore=4)"
        case .enclosure:
            return """
            case = box(3, 2, 1.2)
              | bevel(vertical, 0.2, segs=3)
              | shell(0.1, open_top=true)
            """
        case .nut:
            return """
            nut = cyl(1, 0.8, segs=6)
              | cut(cyl(0.5, 1))
            """
        }
    }
}

private enum OutputTab: String, CaseIterable, Identifiable {
    case render = "Render"
    case model = "3D"
    case report = "Report"
    var id: String { rawValue }
}

struct ContentView: View {
    @EnvironmentObject private var engine: ScultaEngine

    @State private var script = Preset.flange.script
    @State private var tab: OutputTab = .render
    @State private var isRunning = false

    @State private var previewImage: UIImage?
    @State private var model: ModelScene?
    @State private var report = ""
    @State private var errorText: String?
    @State private var timing: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                TextEditor(text: $script)
                    .font(.system(.footnote, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .frame(height: 150)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))

                HStack {
                    Button(action: run) {
                        Label(isRunning ? "Running…" : "Run", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(engine.status != .ready || isRunning)

                    statusLabel
                    Spacer()
                }

                Picker("Output", selection: $tab) {
                    ForEach(OutputTab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                outputArea
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .padding()
            .navigationTitle("Sculta POC")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        ForEach(Preset.allCases) { preset in
                            Button(preset.rawValue) { script = preset.script }
                        }
                    } label: { Label("Presets", systemImage: "square.stack.3d.up") }
                }
            }
            // Keep the engine's WKWebView attached to a window so iOS doesn't throttle it.
            .background(
                WebViewHost(webView: engine.webView)
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                    .allowsHitTesting(false)
            )
        }
    }

    // MARK: Subviews

    @ViewBuilder private var statusLabel: some View {
        switch engine.status {
        case .loading:
            HStack(spacing: 6) { ProgressView(); Text("Loading engine…") }
                .font(.caption).foregroundStyle(.secondary)
        case .failed(let message):
            Text(message).font(.caption).foregroundStyle(.red).lineLimit(3)
        case .ready:
            if let timing {
                Text(timing).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            } else {
                Text("Engine ready").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var outputArea: some View {
        if let errorText {
            ScrollView {
                Text(errorText)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .background(Color(.secondarySystemBackground))
        } else {
            switch tab {
            case .render:
                if let previewImage {
                    Image(uiImage: previewImage).resizable().scaledToFit()
                        .background(Color(.secondarySystemBackground))
                } else { placeholder }
            case .model:
                if let model { ModelView(model: model) } else { placeholder }
            case .report:
                ScrollView {
                    Text(report.isEmpty ? "—" : report)
                        .font(.system(.footnote, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .background(Color(.secondarySystemBackground))
            }
        }
    }

    private var placeholder: some View {
        Color(.secondarySystemBackground)
            .overlay(Text("Press Run").foregroundStyle(.secondary))
    }

    // MARK: Actions

    private func run() {
        guard !isRunning else { return }
        isRunning = true
        errorText = nil

        Task { @MainActor in
            let started = ContinuousClock.now
            do {
                let result = try await engine.run(script)
                let mesh = try STLMesh(binarySTL: result.stl)

                previewImage = UIImage(data: result.png)
                model = ModelScene(mesh: mesh)
                report = ([result.report] + result.warnings.map { "WARN " + $0 }).joined(separator: "\n")

                let wall = started.duration(to: .now)
                let wallMs = Double(wall.components.seconds) * 1000 + Double(wall.components.attoseconds) / 1e15
                timing = String(format: "engine %.1f ms · total %.0f ms · %d tris",
                                result.engineMs, wallMs, mesh.triangleCount)
            } catch {
                errorText = error.localizedDescription
                timing = nil
            }
            isRunning = false
        }
    }
}
