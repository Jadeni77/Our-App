import SceneKit

extension SCNTransaction {
    /// Finishes everything a thread has changed, for one that builds something and then has nothing
    /// more to do.
    ///
    /// SceneKit keeps what a thread changes until something is drawn. If the thread ends before that,
    /// it is done while the thread is taken down, and what is done last stays behind for the next one
    /// in its place, which can then stop the whole program. In the game there is always a next
    /// picture, and nobody has seen it there. Two runs of all tests stopped because of it.
    ///
    /// Whatever is let go of lets go of what it held, a node of its shape and the shape of what it is
    /// made of, and each of those is a change again. So this goes round more than once, and what was
    /// built before it needs a pool of its own.
    static func workOff() {
        for _ in 0..<4 { autoreleasepool { flush() } }
    }
}
