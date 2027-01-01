/// The island that they are on. What is heard of it goes to the loop that draws it, and is to be seen as soon as they have their hands free.
struct IslandOnScreen: SharedIsland {
    /// Not held on to: as soon as they go somewhere else it is gone, and what is still on its way comes again the next time.
    private(set) weak var engine: IslandEngine?

    func shared() async throws -> [SharedRecord] { try there.shared() }
    func take(in news: [SharedRecord]) async throws { try there.hear(news) }
    private var there: IslandEngine { get throws { if let engine { engine } else { throw CancellationError() } } }
}
