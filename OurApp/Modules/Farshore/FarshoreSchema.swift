import SwiftData
import FarshoreKit

/// **Farshore's models, in the app's container** — the second of P39's three
/// adapter files. `FarshoreModule` was the first; `FarshoreSyncAdapter` is
/// slice 6's, and is deliberately not here yet.
///
/// **Why the package's models live in this container at all.** `Persistence`
/// states the rule: modules contribute their `@Model` types to the schema,
/// they never build a container of their own. A second container would be a
/// second mirroring configuration and a second backup, and the point of
/// mirroring the island is that "delete the app and get everything back" needs
/// no login screen and nothing else to restore. So the package ships its types
/// and `FarshoreStore.models` — all of what it persists — and this file is
/// where the app takes them. The package never builds the container and never
/// sees it being built: `FarshoreRootView` is handed the finished one through
/// the environment and opens a `ModelContext` of its own on it
/// (`WorldStore.resolve`).
///
/// **Why `SchemaV8` is declared here and not beside V1 to V7.** That file is
/// Core, and Core importing a game package is the coupling P39 exists to
/// prevent, pointed the other way. Declared here it is an ordinary same-target
/// symbol: `CurrentSchema` and `AppMigrationPlan` name it and need no import.
/// This file and `FarshoreModule.swift` are the only two in the app target
/// that import `FarshoreKit`.
///
/// **It references the package's list; it must never restate it.** Two lists
/// of the same models, one per target, is the duplicated-decision defect this
/// project keeps finding, and this copy would be the worst of them: drift
/// means a model that exists in the package and not in the container, which
/// fails at runtime and not at build time. `WorldStore.resolve` would refuse
/// such a container and the game would fall back to "playable, not placeable",
/// but that is the net and not the plan.
///
/// **The cost this defers.** `models` follows the package's live types. The
/// first slice to change a Farshore model at all, even adding a defaulted
/// property that a lightweight stage handles, needs V8 to carry a pinned copy
/// of the old shape: otherwise V8 and the next version resolve to the same
/// shape and SwiftData refuses the plan outright ("Duplicate version checksums
/// detected", uncaught, so `Persistence.makeContainer`'s fallback never sees
/// it). `SchemaV6.Album` is the additive case, `SchemaV1.SpecialDate` the
/// destructive one. Skip the bump and the plan quietly stops recognising
/// stores written under the old V8.
///
/// **Extraction.** A standalone Farshore app needs none of this: a fresh `App`
/// with `.modelContainer(for: FarshoreStore.models)`, and the package does not
/// change. Taking Farshore *out of* this app is more than deleting the file:
/// a store already at V8 must still be named by the plan (P30), so V8 stays in
/// the chain, carrying pinned copies where it now references the package.
enum SchemaV8: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(8, 0, 0) }
    static var models: [any PersistentModel.Type] { SchemaV7.models + FarshoreStore.models }
}
