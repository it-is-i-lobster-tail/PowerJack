import SwiftUI
import UniformTypeIdentifiers

/// What a gallery tile needs for Home Screen style rearranging: holding it lifts it and starts editing its
/// section, the section's tiles jiggle, and dragging it over another tile takes that tile's slot.
struct RearrangeTile {
    let key: String
    /// Its section is being rearranged.
    let jiggles: Bool
    /// Some section is being rearranged, so a tap doesn't open the chart.
    let editing: Bool
    /// Neighbouring tiles tilt opposite ways.
    let tiltsLeft: Bool
    let isDragged: Bool
    let lift: () -> Void
    let hover: () -> Void
    let drop: () -> Void
    /// A tap while rearranging.
    let tapWhileEditing: () -> Void
    /// A tap that opens the chart.
    let open: () -> Void
}

extension View {
    func rearrangeable(_ tile: RearrangeTile) -> some View {
        modifier(RearrangeableTile(tile: tile))
    }

    /// Catches a tile dropped between tiles, so the drag ends there too.
    func onTileDropOutside(_ end: @escaping () -> Void) -> some View {
        onDrop(of: [.text], isTargeted: nil) { _ in
            end()
            return true
        }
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
                    Color.clear.contentShape(.rect).onTapGesture(perform: tile.tapWhileEditing)
                }
            }
            .rotationEffect(.degrees(tile.jiggles && !reduceMotion ? (tilted ? 1.2 : -1.2) * (tile.tiltsLeft ? -1 : 1) : 0))
            .scaleEffect(tile.jiggles && reduceMotion ? 1.03 : 1)
            .shadow(color: .black.opacity(tile.jiggles && reduceMotion ? 0.15 : 0), radius: 8, y: 4)
            .opacity(tile.isDragged ? 0.35 : 1)
            .onChange(of: tile.jiggles, initial: true) { _, jiggles in
                if jiggles, !reduceMotion {
                    withAnimation(.easeInOut(duration: 0.13).repeatForever(autoreverses: true)) { tilted = true }
                } else {
                    withAnimation(.easeOut(duration: 0.15)) { tilted = false }
                }
            }
            .animation(.easeOut(duration: 0.15), value: tile.jiggles)
            .onDrag {
                tile.lift()
                return NSItemProvider(object: tile.key as NSString)
            }
            .onDrop(of: [.text], delegate: TileDrop(hover: tile.hover, drop: tile.drop))
    }
}

private struct TileDrop: DropDelegate {
    let hover: () -> Void
    let drop: () -> Void

    func dropEntered(info: DropInfo) { hover() }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        drop()
        return true
    }
}
