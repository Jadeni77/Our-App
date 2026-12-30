import Foundation

/// Something that keeps the ground, to look at it whenever it has to.
///
/// **The ground is a value, and stays one.** What is worked out on another thread is worked out for one and the same ground then, and not
/// for half a hole. The price is that everybody who keeps one has to be given the new one when somebody digs. They are all in one list
/// (`IslandEngine.grounded`), and a test goes through everything there is and looks for whoever is not.
protocol Grounded: AnyObject {
    var terrain: Terrain { get set }
    /// Somebody has been at it there since: `terrain` is as it is now.
    func hasChanged(at cells: Set<CellIndex>)
}

extension Grounded {
    /// Whoever only looks at it when they need it has nothing else to do.
    func hasChanged(at cells: Set<CellIndex>) {}
}
