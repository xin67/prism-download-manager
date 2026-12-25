import SwiftUI

public enum PrismGlassVariant: Sendable, Equatable {
    case regular
    case clear
    case identity
}

public enum PrismScrollEdgeStyle: Sendable, Equatable {
    case automatic
    case soft
    case hard
}

public enum PrismToolbarSpacerSizing: Sendable, Equatable {
    case fixed
    case flexible
}

private struct PrismLightweightKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

public extension EnvironmentValues {
    var prismLightweightMode: Bool {
        get { self[PrismLightweightKey.self] }
        set { self[PrismLightweightKey.self] = newValue }
    }
}

private struct PrismGlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    let variant: PrismGlassVariant
    let shape: S
    let interactive: Bool
    let tint: Color?

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.prismLightweightMode) private var lightweight

    @ViewBuilder
    func body(content: Content) -> some View {
        let highContrast = colorSchemeContrast == .increased
        if variant == .identity {
            content.glassEffect(.identity, in: shape)
        } else if lightweight || reduceTransparency {
            content
                .background(.background, in: shape)
                .overlay {
                    shape
                        .strokeBorder(
                            .primary.opacity(highContrast ? 0.36 : 0.12),
                            lineWidth: highContrast ? 1.0 : 0.75
                        )
                        .allowsHitTesting(false)
                }
        } else {
            switch variant {
            case .regular:
                content
                    .glassEffect(
                        .regular.tint(tint).interactive(interactive),
                        in: shape
                    )
                    .overlay {
                        if highContrast {
                            shape
                                .strokeBorder(.primary.opacity(0.36), lineWidth: 1.0)
                                .allowsHitTesting(false)
                        }
                    }
            case .clear:
                content
                    .glassEffect(
                        .clear.tint(tint).interactive(interactive),
                        in: shape
                    )
                    .overlay {
                        if highContrast {
                            shape
                                .strokeBorder(.white.opacity(0.42), lineWidth: 1.0)
                                .allowsHitTesting(false)
                        }
                    }
            case .identity:
                content.glassEffect(.identity, in: shape)
            }
        }
    }
}

/// Native macOS 26+ `GlassEffectContainer` wrapper so adjacent Liquid Glass controls morph cleanly.
public struct PrismGlassGroup<Content: View>: View {
    public let spacing: CGFloat
    private let content: () -> Content

    public init(spacing: CGFloat = 10, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    public var body: some View {
        GlassEffectContainer(spacing: spacing, content: content)
    }
}

/// Native macOS 26+ `ToolbarSpacer` wrapper for distinct Liquid Glass toolbar clusters.
public struct PrismToolbarSpacer: ToolbarContent {
    public let sizing: PrismToolbarSpacerSizing

    public init(_ sizing: PrismToolbarSpacerSizing = .fixed) {
        self.sizing = sizing
    }

    @ToolbarContentBuilder
    public var body: some ToolbarContent {
        switch sizing {
        case .fixed:
            ToolbarSpacer(.fixed)
        case .flexible:
            ToolbarSpacer(.flexible)
        }
    }
}

public extension View {
    /// Applies authentic macOS 26+ Liquid Glass surface treatment for floating controls, pills, and navigation overlays.
    func prismGlass<S: InsettableShape>(
        _ variant: PrismGlassVariant = .regular,
        in shape: S,
        interactive: Bool = false,
        tint: Color? = nil
    ) -> some View {
        modifier(
            PrismGlassSurfaceModifier(
                variant: variant,
                shape: shape,
                interactive: interactive,
                tint: tint
            )
        )
    }

    func prismGlassID<ID: Hashable & Sendable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        glassEffectID(id, in: namespace)
    }

    @ViewBuilder
    func prismGlassButton(prominent: Bool = false) -> some View {
        if prominent {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.glass)
        }
    }

    @ViewBuilder
    func prismScrollEdgeEffect(_ style: PrismScrollEdgeStyle = .soft, for edges: Edge.Set = .all) -> some View {
        switch style {
        case .automatic:
            scrollEdgeEffectStyle(.automatic, for: edges)
        case .soft:
            scrollEdgeEffectStyle(.soft, for: edges)
        case .hard:
            scrollEdgeEffectStyle(.hard, for: edges)
        }
    }

    func prismSafeAreaBar<BarContent: View>(
        edge: VerticalEdge,
        alignment: HorizontalAlignment = .center,
        spacing: CGFloat? = nil,
        @ViewBuilder content: @escaping () -> BarContent
    ) -> some View {
        safeAreaBar(edge: edge, alignment: alignment, spacing: spacing, content: content)
    }

    func prismBackgroundExtension() -> some View {
        backgroundExtensionEffect()
    }

    func prismConcentricClip(minimumRadius: CGFloat = 12) -> some View {
        clipShape(ConcentricRectangle(corners: .concentric(minimum: .fixed(minimumRadius)), isUniform: true))
    }
}
