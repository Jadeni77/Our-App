import Foundation
import SwiftData

/// What the store keeps of something that both of them have, and how it is told to the other phone.
protocol SharedRow: PersistentModel {
    var shared: SharedRecord { get }
    /// From now on that is how it is.
    func say(_ record: SharedRecord)
}

extension PlacementKind {
    /// Those that belong to both of them.
    static let shared: [PlacementKind] = [.campfire, .felled, .log, .shelter, .built]
}

extension SharedRecord {
    /// It is not in the store yet. Whoever is on the island is not in there at all: see `Exchange`.
    var row: (any SharedRow)? {
        let row: any SharedRow
        switch content {
        case .placement(let it): row = FarshorePlacement(id: id, worldID: worldID, kind: .init(storing: it.kind), x: it.x, z: it.z, createdAt: it.createdAt)
        case .ground(let it): row = FarshoreTerrainEdit(worldID: worldID, cell: CellIndex(x: it.x, z: it.z), plot: Earthwork.Plot(), updatedAt: it.updatedAt)
        case .crop(let it): row = FarshoreCrop(worldID: worldID, crop: Crop(CellIndex(x: it.x, z: it.z), plantedAt: it.plantedAt), updatedAt: it.plantedAt)
        case .member: return nil
        }
        row.say(self)
        return row
    }
}

extension FarshorePlacement: SharedRow {
    var shared: SharedRecord {
        SharedRecord(id: id, worldID: worldID, content: .placement(.init(kind: kind, x: x, z: z, yaw: yaw, createdAt: createdAt, updatedAt: updatedAt, deletedAt: deletedAt)))
    }
    func say(_ record: SharedRecord) {
        guard case .placement(let it) = record.content else { return }
        (kind, x, z, yaw, createdAt, updatedAt, deletedAt) = (it.kind, it.x, it.z, it.yaw, it.createdAt, it.updatedAt, it.deletedAt)
    }
}

extension FarshoreTerrainEdit: SharedRow {
    var shared: SharedRecord { SharedRecord(id: id, worldID: worldID, content: .ground(.init(x: cellX, z: cellZ, points: points, updatedAt: updatedAt))) }
    func say(_ record: SharedRecord) {
        guard case .ground(let it) = record.content else { return }
        (id, cellX, cellZ, points, updatedAt) = (record.id, it.x, it.z, it.points, it.updatedAt)
    }
}

extension FarshoreCrop: SharedRow {
    var shared: SharedRecord { SharedRecord(id: id, worldID: worldID, content: .crop(.init(x: cellX, z: cellZ, kind: kind, plantedAt: plantedAt, pulledAt: pulledAt))) }
    func say(_ record: SharedRecord) {
        guard case .crop(let it) = record.content else { return }
        (id, cellX, cellZ, kind, plantedAt, pulledAt, updatedAt) = (record.id, it.x, it.z, it.kind, it.plantedAt, it.pulledAt, it.pulledAt ?? it.plantedAt)
    }
}
