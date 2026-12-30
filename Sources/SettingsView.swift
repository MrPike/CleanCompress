import SwiftUI
import AppKit
import FinderSync

// Use the property wrapper across SwiftUI SDK versions.
private typealias ViewState<Value> = SwiftUI.State<Value>

@MainActor
final class SettingsStore: ObservableObject {
    @Published var config: ExclusionConfig {
        didSet {
            dirty = true
            pending?.cancel()
            pending = Task { [weak self] in
                do {
                    try await Task.sleep(for: .milliseconds(350))
                    try self?.flush()
                } catch is CancellationError {
                    return
                } catch {
                    self?.message = "Could not save exclusions. " + error.localizedDescription
                }
            }
        }
    }
    @Published var message: String?
    private var dirty = false
    private var pending: Task<Void, Never>?

    init() {
        do {
            config = try ExclusionConfig.load()
        } catch {
            config = ExclusionConfig(patterns: [])
            message = "Could not read exclusions. Repair exclusions.json or restore defaults. " + error.localizedDescription
        }
    }

    func flush() throws {
        guard dirty else { return }
        try config.save()
        dirty = false
    }
}

struct SettingsView: View {
    @ObservedObject var store: SettingsStore
    @ViewState private var finderEnabled = FIFinderSyncController.isExtensionEnabled
    @ViewState private var newPattern = ""

    private var isEmptyInput: Bool {
        newPattern.trimmingCharacters(in: .whitespaces).isEmpty
    }

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            AtomBanner()
                .accessibilityHidden(true)
                .overlay(alignment: .leading) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Clean Compress")
                            .font(.system(size: 23, weight: .bold, design: .rounded))
                        Text(finderEnabled ? "Right-click in Finder to create a ZIP." : "Available in Finder under Services.")
                            .foregroundStyle(.secondary)
                            .font(.callout)
                        Button {
                            FIFinderSyncController.showExtensionManagementInterface()
                        } label: {
                            Label(finderEnabled ? "Finder menu enabled" : "Enable Finder menu…",
                                  systemImage: finderEnabled ? "checkmark.circle.fill" : "arrow.up.right.square")
                        }
                        .font(.callout)
                        .buttonStyle(.link)
                        .help("Manage the Clean Compress extension in System Settings")
                    }
                    .padding(.leading, 28)
                }
                .padding(.top, 2)

            VStack(spacing: 10) {
                HStack {
                    Text("Excluded patterns")
                        .font(.headline)
                    Spacer()
                    Button("Restore Defaults") {
                        store.config = .defaults()
                    }
                    .buttonStyle(.link)
                    .font(.callout)
                }
                .padding(.horizontal, 5)

                VStack(spacing: 0) {
                    patterns
                        .frame(minHeight: 164)
                        .clipped()
                        .mask {
                            VStack(spacing: 0) {
                                Color.black
                                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                                    .frame(height: 9)
                            }
                        }
                    Divider().padding(.horizontal, 14)
                    inputBar.padding(12)
                }
                .background(.background.opacity(reduceTransparency ? 1 : 0.58))
                .clipShape(.rect(cornerRadius: 22))
                .overlay {
                    RoundedRectangle(cornerRadius: 22)
                        .strokeBorder(.primary.opacity(0.09))
                        .allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(0.04), radius: 10, y: 4)

                Text("Matches names at any depth. Use * for any text or ? for one character.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 5)
            }
            .frame(maxWidth: 620)
            .padding(.horizontal, 28)
            .padding(.top, 8)
            .padding(.bottom, 19)
        }
        .frame(minWidth: 540, minHeight: 450)
        .background {
            ZStack {
                if reduceTransparency {
                    Color(nsColor: .windowBackgroundColor)
                } else {
                    WindowMaterial()
                    LinearGradient(colors: [.cyan.opacity(0.08), .clear, .blue.opacity(0.045)],
                                   startPoint: .topTrailing, endPoint: .bottomLeading)
                }
            }
            .ignoresSafeArea()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            finderEnabled = FIFinderSyncController.isExtensionEnabled
        }
        .alert("Exclusion settings", isPresented: Binding(
            get: { store.message != nil },
            set: { if !$0 { store.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.message ?? "")
        }
    }

    private var patterns: some View {
        ScrollViewReader { proxy in
            List {
                ForEach($store.config.patterns) { $pattern in
                    let id = pattern.id
                    PatternRow(pattern: $pattern) {
                        store.config.patterns.removeAll { $0.id == id }
                    }
                    .listRowInsets(EdgeInsets(top: 7, leading: 18, bottom: 7, trailing: 18))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden, edges: .top)
                    .listRowSeparator(id == store.config.patterns.last?.id ? .hidden : .visible,
                                      edges: .bottom)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .contentMargins(.vertical, 6, for: .scrollContent)
            .overlay {
                if store.config.patterns.isEmpty {
                    Text("No exclusions. All files will be included.")
                        .foregroundStyle(.secondary)
                }
            }
            .onChange(of: store.config.patterns.count) { old, new in
                guard new > old, let id = store.config.patterns.last?.id else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                    proxy.scrollTo(id, anchor: .bottom)
                }
            }
        }
    }

    private var inputBar: some View {
        HStack(spacing: 10) {
            TextField("Add a pattern, e.g. *.log or node_modules", text: $newPattern)
                .textFieldStyle(.plain)
                .padding(.horizontal, 15)
                .frame(height: 36)
                .modifier(InputSurface())
                .onSubmit(addPattern)

            Group {
                if #available(macOS 26.0, *) {
                    if isEmptyInput {
                        addButton.buttonStyle(.glass).buttonBorderShape(.circle)
                            .foregroundStyle(.blue)
                            .background(.blue.opacity(0.14), in: Circle())
                    } else {
                        addButton.buttonStyle(.glassProminent).buttonBorderShape(.circle)
                    }
                } else {
                    addButton.buttonStyle(.borderedProminent).buttonBorderShape(.circle)
                }
            }
            .controlSize(.large)
            .tint(.blue)
            .disabled(isEmptyInput)
            .help("Add pattern")
        }
    }

    private var addButton: some View {
        Button(action: addPattern) {
            Image(systemName: "plus")
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 18, height: 18)
        }
        .accessibilityLabel("Add pattern")
    }

    private func addPattern() {
        let trimmed = newPattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.config.patterns.append(ExclusionConfig.Pattern(value: trimmed))
        newPattern = ""
    }
}

private struct InputSurface: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: .capsule)
                .overlay(Capsule().strokeBorder(.primary.opacity(0.1)).allowsHitTesting(false))
        } else {
            content.background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.primary.opacity(0.12)).allowsHitTesting(false))
        }
    }
}

private struct WindowMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

private struct PatternRow: View {
    @Binding var pattern: ExclusionConfig.Pattern
    var onDelete: () -> Void
    @ViewState private var isHovering = false

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: $pattern.enabled)
                .labelsHidden()
                .toggleStyle(.checkbox)
                .accessibilityLabel("Include in exclusions")
            TextField("Pattern", text: $pattern.value)
                .textFieldStyle(.plain)
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(pattern.enabled ? .primary : .secondary)
                .help("Click to edit this pattern")
            Spacer(minLength: 0)
            Button(action: onDelete) {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
                    .imageScale(.small)
            }
            .buttonStyle(.borderless)
            .opacity(isHovering ? 1 : 0)
            .accessibilityLabel("Delete pattern")
            .help("Delete pattern")
        }
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive, action: onDelete) {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}
