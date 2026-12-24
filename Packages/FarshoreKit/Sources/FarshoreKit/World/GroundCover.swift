import Foundation

/// What the ground is, metre by metre: how wooded, how bare, how wet.
///
/// Drawn with the island by the same tool, because it is the same decision:
/// trees stand where the soil is deep and the slope is kind, and the shaders
/// that paint the forest floor under them and grow the grass between them have
/// to agree about where that is. Only shaders ever ask.
enum GroundCover {
    /// `<asset>-cover.png`: wood in red, bare rock in green, run-off in blue.
    static func assetName(for definition: IslandDefinition) -> String { definition.assetName + "-cover" }
}
