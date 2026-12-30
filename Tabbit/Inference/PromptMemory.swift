import Foundation

/// Which prompts the model still has in its memory (the KV cache): the last suggestion prompt and, on top of it, a
/// rewrite. Each is one llama.cpp sequence; they share the same cells, so the second one costs no memory.
///
/// A rewrite leaves the suggestion prompt in place, so the suggestion after it only reads what is new. The next
/// suggestion always removes the rewrite. That keeps the suggestion prompt in one piece at the start of the cache,
/// exactly where it is when nothing is ever rewritten, so the words stay the same. Two long prompts taking turns would
/// not be safe: with a sliding-window model llama.cpp then drops the start of the one that waits.
///
/// Pure bookkeeping, so it can be tested without a model: `LlamaSession` carries out each `Plan` on the real cache.
struct PromptMemory {
    enum Use: Int { case suggestion, rewrite }

    struct Plan: Equatable {
        /// The sequence the prompt goes into.
        var slot: Int
        /// How many of its first tokens are there already.
        var reused: Int
        /// The other sequence, when it has to go first.
        var dropped: Int? = nil
    }

    static let slotCount = 2

    /// Tokens in the cache per sequence, in position order.
    private(set) var slots: [[Int32]]
    /// The sequence the running generation adds to.
    private(set) var active = 0
    private let capacity: Int

    /// - Parameters:
    ///   - capacity: how many tokens fit into the cache, both sequences together.
    ///   - keepsBoth: false gives suggestions and rewrites the same sequence.
    init(capacity: Int, keepsBoth: Bool) {
        self.capacity = capacity
        slots = Array(repeating: [], count: keepsBoth ? Self.slotCount : 1)
    }

    var activeCount: Int { slots[active].count }
    var keepsBoth: Bool { slots.count > 1 }

    /// Makes room for `tokens` and updates the books. `reserving` is how many tokens may be generated after them, so
    /// a rewrite can never run out of room half way.
    mutating func place(_ tokens: [Int32], for use: Use, reserving: Int) -> Plan {
        active = min(use.rawValue, slots.count - 1)
        var plan = Plan(slot: active, reused: TokenWindow.reusableCount(cached: slots[active], new: tokens))
        slots[active].removeSubrange(plan.reused...)

        if keepsBoth {
            let other = 1 - active
            let fits = slots[other].count + tokens.count + reserving <= capacity
            if !slots[other].isEmpty, use == .suggestion || !fits {
                slots[other] = []
                plan.dropped = other
            }
        }
        return plan
    }

    /// The model could not go on from what the active sequence held: it starts from nothing.
    mutating func restartActive() {
        slots[active] = []
    }

    /// These tokens are now in the cache, after what the active sequence held.
    mutating func append(_ tokens: some Sequence<Int32>) {
        slots[active].append(contentsOf: tokens)
    }

    mutating func removeAll() {
        for slot in slots.indices { slots[slot] = [] }
    }
}
