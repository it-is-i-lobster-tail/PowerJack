import SwiftUI
import UniformTypeIdentifiers

/// What a gallery tile needs for Home Screen style rearranging: holding it lifts it and starts editing the
/// gallery, every tile jiggles, and dragging it over another tile takes that tile's slot.
struct RearrangeTile {
    let key: String
    /// The gallery is being rearranged: the tile jiggles, and a tap doesn't open the chart.
    let editing: Bool
    /// Neighbouring tiles tilt opposite ways.
    let tiltsLeft: Bool
    let isDragged: Bool
    /// A tile from the other section is over this one, and dropping it here moves it to this slot.
    let isDropTarget: Bool
    let lift: () -> Void
    /// Whether the tile being dragged may be dropped here.
    let accepts: () -> Bool
    let hover: () -> Void
    let leave: () -> Void
    let drop: () -> Void
    /// A tap that opens the chart.
    let open: () -> Void
}

extension View {
    func rearrangeable(_ tile: RearrangeTile) -> some View {
        modifier(RearrangeableTile(tile: tile))
    }

    /// Catches a tile dropped between tiles, so the drag ends there too.
    func onTileDropOutside(_ end: @escaping () -> Void) -> some View {
        onDrop(of: [.text], delegate: TileDrop(accepts: { true }, hover: {}, leave: {}, drop: end))
    }

    /// A drop on a section's open space, past its tiles.
    func onTileDrop(accepts: @escaping () -> Bool, isTargeted: Binding<Bool>? = nil,
                    drop: @escaping () -> Void) -> some View {
        onDrop(of: [.text], delegate: TileDrop(accepts: accepts, hover: { isTargeted?.wrappedValue = true },
                                               leave: { isTargeted?.wrappedValue = false }, drop: {
            isTargeted?.wrappedValue = false
            drop()
        }))
    }
}

private struct RearrangeableTile: ViewModifier {
    let tile: RearrangeTile
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tilted = false

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(TapGesture().onEnded(tile.open), isEnabled: !tile.editing)
            .overlay {
                // Catches taps while rearranging, so the chart doesn't open.
                if tile.editing {
                    Color.clear.contentShape(.rect).onTapGesture {}
                }
            }
            .overlay {
                if tile.isDropTarget {
                    RoundedRectangle(cornerRadius: LayoutMetrics.cardCornerRadius, style: .continuous)
                        .strokeBorder(.tint, lineWidth: 3)
                }
            }
            .rotationEffect(.degrees(tile.editing && !reduceMotion ? (tilted ? 1.2 : -1.2) * (tile.tiltsLeft ? -1 : 1) : 0))
            .scaleEffect(tile.editing && reduceMotion ? 1.03 : 1)
            .shadow(color: .black.opacity(tile.editing && reduceMotion ? 0.15 : 0), radius: 8, y: 4)
            .opacity(tile.isDragged ? 0.35 : 1)
            .onChange(of: tile.editing, initial: true) { _, editing in
                if editing, !reduceMotion {
                    withAnimation(.easeInOut(duration: 0.13).repeatForever(autoreverses: true)) { tilted = true }
                } else {
                    withAnimation(.easeOut(duration: 0.15)) { tilted = false }
                }
            }
            .animation(.easeOut(duration: 0.15), value: tile.editing)
            .onDrag {
                tile.lift()
                return NSItemProvider(object: tile.key as NSString)
            }
            .onDrop(of: [.text], delegate: TileDrop(accepts: tile.accepts, hover: tile.hover, leave: tile.leave,
                                                    drop: tile.drop))
    }
}

private struct TileDrop: DropDelegate {
    let accepts: () -> Bool
    let hover: () -> Void
    let leave: () -> Void
    let drop: () -> Void

    func validateDrop(info: DropInfo) -> Bool { accepts() }
    func dropEntered(info: DropInfo) { hover() }
    func dropExited(info: DropInfo) { leave() }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        drop()
        return true
    }
}

/// Where charts land in an empty Favorites section while the gallery is being rearranged.
struct FavoritesDropArea: View {
    let targeted: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: LayoutMetrics.cardCornerRadius, style: .continuous)
            .strokeBorder(targeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary),
                          style: StrokeStyle(lineWidth: targeted ? 3 : 1.5, dash: targeted ? [] : [6, 5]))
            .overlay {
                Label("Drag charts here", systemImage: "star")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(targeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
            .frame(maxWidth: .infinity, minHeight: 120)
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("data.favorites.dropArea")
    }
}
