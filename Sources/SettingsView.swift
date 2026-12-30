import SwiftUI
import AppKit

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
    @ViewState private var newPattern = ""

    private var isEmptyInput: Bool {
        newPattern.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Height of the floating input bar; the border sides stop exactly at the
    /// bar's top edge so the outline reads as one continuous shape.
    private static let barHeight: CGFloat = 56
    private static let barBottomPadding: CGFloat = 10

    var body: some View {
        VStack(spacing: 0) {
            // Hero banner: full-bleed atom field with the title overlaid on
            // the calm gas area at the left.
            ZStack(alignment: .topLeading) {
                AtomBanner()
                VStack(alignment: .leading, spacing: 3) {
                    Text("Clean Compress")
                        .font(.title2)
                        .bold()
                    Text("Right-click in Finder → Clean Compress.\nArchives land next to the original.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: 260, alignment: .leading)
                .padding(.leading, 24)
                .padding(.top, 42)
            }
            .frame(height: 120)

            // Patterns section — narrower, centered column.
            VStack(alignment: .leading, spacing: 10) {
                Text("Excluded patterns")
                    .font(.headline)

                ZStack(alignment: .bottom) {
                    // Card fill.
                    UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 0,
                                           bottomTrailingRadius: 0, topTrailingRadius: 16)
                        .fill(Color(nsColor: .controlBackgroundColor))

                    // Scrolling list; rows pass behind the glass edges.
                    ScrollViewReader { proxy in
                        List {
                            // Top clearance so the first row rests below the blur strip.
                            Color.clear
                                .frame(height: 30)
                                .listRowInsets(EdgeInsets())
                            ForEach($store.config.patterns) { $pattern in
                                let id = pattern.id
                                PatternRow(pattern: $pattern) {
                                    store.config.patterns.removeAll { $0.id == id }
                                }
                                .listRowInsets(EdgeInsets(top: 7, leading: 14, bottom: 7, trailing: 14))
                            }
                            // Bottom clearance so the last row can scroll clear of the bar.
                            Color.clear
                                .frame(height: 80)
                                .listRowInsets(EdgeInsets())
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                        .listRowSeparator(.hidden)
                        .scrollIndicators(.hidden)
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 0,
                                                          bottomTrailingRadius: 0, topTrailingRadius: 16))
                        // When a pattern is added, scroll it into view (centered,
                        // so it lands clear of the floating glass bar).
                        .onChange(of: store.config.patterns.count) { oldCount, newCount in
                            guard newCount > oldCount, let id = store.config.patterns.last?.id else { return }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                                withAnimation(.easeOut(duration: 0.25)) {
                                    proxy.scrollTo(id, anchor: .center)
                                }
                            }
                        }
                    }

                    // Soft glass blur along the top edge, mirroring the bottom
                    // bar; fades out downward so rows dissolve as they scroll up.
                    GlassBackground(cornerRadius: 0)
                        .frame(height: 26)
                        .frame(maxWidth: .infinity)
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 0,
                                                          bottomTrailingRadius: 0, topTrailingRadius: 16))
                        .mask(
                            LinearGradient(
                                gradient: Gradient(stops: [
                                    .init(color: .white, location: 0),
                                    .init(color: .white, location: 0.45),
                                    .init(color: .clear, location: 1),
                                ]),
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(maxHeight: .infinity, alignment: .top)
                        .allowsHitTesting(false)

                    if store.config.patterns.isEmpty {
                        Text("No exclusions — every file is included")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    // Rounded border on the left, right and top edges; the
                    // sides stop exactly at the input bar's top edge.
                    OpenBottomBorderShape(cornerRadius: 16,
                                          bottomInset: Self.barHeight + Self.barBottomPadding)
                        .stroke(Color(nsColor: .separatorColor), lineWidth: 1)

                    // Floating glass input bar, full card width, flush with
                    // the border sides.
                    inputBar
                        .padding(.bottom, Self.barBottomPadding)
                }
                .frame(minHeight: 220, idealHeight: 260, maxHeight: .infinity)

                Text("Names match at any depth · wildcards * and ? · swipe a row left or hover it to delete")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Spacer()
                    Button("Restore Defaults") {
                        store.config = ExclusionConfig.defaults()
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.tint)
                    .font(.callout)
                }
            }
            .frame(width: 430)
            .padding(.top, 18)
            .padding(.bottom, 20)
        }
        .frame(minWidth: 540, idealWidth: 580, maxWidth: .infinity,
               minHeight: 450, idealHeight: 500, maxHeight: .infinity)
        .alert("Exclusion settings", isPresented: Binding(
            get: { store.message != nil },
            set: { if !$0 { store.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.message ?? "")
        }
    }

    /// Glass bar holding the stretched-bubble text field and the dot-plus
    /// button, floating over the bottom of the scrolling list. Full card
    /// width with square top corners so its edges align with the border.
    private var inputBar: some View {
        HStack(spacing: 10) {
            TextField("Add a pattern — e.g. *.log or node_modules", text: $newPattern)
                .textFieldStyle(.plain)
                .font(.callout)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(Color(nsColor: .textBackgroundColor)))
                .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1))
                .onSubmit(addPattern)

            // Liquid Glass add button: a real glass circle with a translucent
            // blue tint, specular rim and a soft shadow for depth.
            Button(action: addPattern) {
                DotPlusIcon()
                    .frame(width: 40, height: 40)
                    .background(
                        GlassBackground(
                            cornerRadius: 20,
                            tint: NSColor.systemBlue.withAlphaComponent(isEmptyInput ? 0.20 : 0.45)
                        )
                    )
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.40), lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.12), radius: 6, x: 0, y: 2)
            }
            .buttonStyle(.plain)
            .disabled(isEmptyInput)
            .help("Add pattern")
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .frame(height: Self.barHeight)
        .background(
            ZStack {
                GlassBackground(cornerRadius: 0)
                UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 18,
                                       bottomTrailingRadius: 18, topTrailingRadius: 0)
                    .stroke(Color.primary.opacity(0.10), lineWidth: 1)
            }
        )
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 18,
                                          bottomTrailingRadius: 18, topTrailingRadius: 0))
        .shadow(color: Color.black.opacity(0.10), radius: 12, x: 0, y: 4)
    }

    private func addPattern() {
        let trimmed = newPattern.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        store.config.patterns.append(ExclusionConfig.Pattern(value: trimmed))
        newPattern = ""
    }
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
            TextField("Pattern", text: $pattern.value)
                .textFieldStyle(.plain)
                .font(.system(.body, design: .monospaced))
                .help("Click to edit this pattern")
            Spacer(minLength: 0)
            Button(action: onDelete) {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
                    .imageScale(.small)
            }
            .buttonStyle(.borderless)
            .opacity(isHovering ? 1 : 0)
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

/// Plus sign constructed from dots, echoing the atom style of the banner CC.
/// Always drawn at full white; only the button's glass tint dims when empty.
private struct DotPlusIcon: View {
    private static let bits: [[Bool]] = [
        [false, false, true,  false, false],
        [false, false, true,  false, false],
        [true,  true,  true,  true,  true ],
        [false, false, true,  false, false],
        [false, false, true,  false, false],
    ]

    var body: some View {
        Canvas { context, size in
            let pitch: CGFloat = 5.2
            let radius: CGFloat = 2.2
            let n = 5
            let originX = size.width / 2 - CGFloat(n) * pitch / 2
            let originY = size.height / 2 - CGFloat(n) * pitch / 2
            for row in 0..<n {
                for col in 0..<n where Self.bits[row][col] {
                    let cx = originX + (CGFloat(col) + 0.5) * pitch
                    let cy = originY + (CGFloat(row) + 0.5) * pitch
                    let dot = Path(ellipseIn: CGRect(x: cx - radius, y: cy - radius,
                                                     width: radius * 2, height: radius * 2))
                    context.fill(dot, with: .color(.white))
                }
            }
        }
    }
}

/// Rounded border on the left, right and top edges only. The side edges stop
/// `bottomInset` points above the bottom so they can meet the input bar.
private struct OpenBottomBorderShape: Shape {
    var cornerRadius: CGFloat
    var bottomInset: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = min(cornerRadius, rect.width / 2, rect.height)
        let inset: CGFloat = 0.5
        let x0 = rect.minX + inset
        let x1 = rect.maxX - inset
        let y0 = rect.minY + inset
        let y1 = rect.maxY - bottomInset
        var p = Path()
        p.move(to: CGPoint(x: x0, y: y1))
        p.addLine(to: CGPoint(x: x0, y: y0 + r))
        p.addQuadCurve(to: CGPoint(x: x0 + r, y: y0), control: CGPoint(x: x0, y: y0))
        p.addLine(to: CGPoint(x: x1 - r, y: y0))
        p.addQuadCurve(to: CGPoint(x: x1, y: y0 + r), control: CGPoint(x: x1, y: y0))
        p.addLine(to: CGPoint(x: x1, y: y1))
        return p
    }
}

/// Liquid Glass background (macOS 26+), falling back to classic vibrancy on
/// older systems. `tint` colors the glass (used for the blue add button).
private struct GlassBackground: NSViewRepresentable {
    var cornerRadius: CGFloat
    var tint: NSColor? = nil

    func makeNSView(context: Context) -> NSView {
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = cornerRadius
            glass.tintColor = tint
            glass.style = .regular
            return glass
        }
        let vibrancy = NSVisualEffectView()
        vibrancy.material = .popover
        vibrancy.blendingMode = .withinWindow
        vibrancy.state = .active
        return vibrancy
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if #available(macOS 26.0, *), let glass = nsView as? NSGlassEffectView {
            glass.cornerRadius = cornerRadius
            glass.tintColor = tint
        }
    }
}
