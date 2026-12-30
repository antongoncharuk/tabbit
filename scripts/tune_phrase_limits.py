"""Looks for limits for a model on a shadow run of the suggestion quality evaluation.

    python3 scripts/tune_phrase_limits.py run.json

First word: its chance must reach a limit that depends on where the caret is. Later words: shown up to the last one
where the chance of everything after the first word is still at least `rest`. The texts are split in two halves, so
limits picked on one half can be checked on the other.
"""
import random
import sys

import compare_shadow_runs as runs

KINDS = ["mid-word", "word-end", "after-space", "after-punct", "after-sentence", "line-start"]
FIRST = [i / 20 for i in range(1, 20)]


def words_shown(row, first, rest):
    items = row["items"]
    if not items or items[0][0] < first[row["kind"]]:
        return 0
    return max(i + 1 for i, (product, _) in enumerate(items) if product / items[0][0] >= rest)


def describe(rows, first, rest):
    ghosts = [(words_shown(r, first, rest), r) for r in rows]
    ghosts = [(n, r) for n, r in ghosts if n]
    if not ghosts:
        return "nothing shown"
    count = sum(n for n, _ in ghosts)
    right = sum(min(n, r["right"]) for n, r in ghosts)
    return (f"shown {100 * len(ghosts) / len(rows):.0f}%, words {count / len(ghosts):.2f}, right {right / len(ghosts):.2f}, "
            f"words right {100 * right / count:.0f}%, first right {100 * sum(r['right'] > 0 for _, r in ghosts) / len(ghosts):.0f}%, "
            f"all right {100 * sum(r['right'] >= n for n, r in ghosts) / len(ghosts):.0f}%, "
            f"4+ words {100 * sum(n >= 4 for n, _ in ghosts) / len(ghosts):.0f}%, right per 100 keys {100 * right / len(rows):.0f}")


def lowest_first(rows, target):
    """Per caret position, the lowest limit whose first word is right at least `target` of the time."""
    limits = {}
    for kind in KINDS:
        limits[kind] = 1.01
        for limit in FIRST:
            hits = [r["right"] > 0 for r in rows if r["kind"] == kind and r["items"] and r["items"][0][0] >= limit]
            if len(hits) >= 10 and sum(hits) / len(hits) >= target:
                limits[kind] = limit
                break
    return limits


def main(path):
    rows = list(runs.load(path).values())
    for row in rows:
        row["kind"] = row["kind"] if row["kind"] in KINDS else "after-space"
    texts = sorted({r["text"] for r in rows})
    halves = [[r for r in rows if r["text"] in texts[start::2]] for start in (0, 1)]
    print("== first word right, by limit (shown)")
    for kind in KINDS:
        cells = []
        for limit in FIRST[1::2]:
            hits = [r["right"] > 0 for r in rows if r["kind"] == kind and r["items"] and r["items"][0][0] >= limit]
            if hits:
                cells.append(f"{limit:.1f}: {100 * sum(hits) / len(hits):.0f}% ({len(hits)})")
        print(f"{kind} of {sum(r['kind'] == kind for r in rows)}: " + ", ".join(cells))
    for target in (0.6, 0.65, 0.7, 0.75, 0.8):
        first = lowest_first(halves[0], target)
        print(f"\n== first word at least {target:.0%} on half A: " + ", ".join(f"{k} {v:.2f}" for k, v in first.items()))
        for rest in (0.02, 0.04, 0.07, 0.1, 0.15, 0.2, 0.3, 0.5):
            for name, half in zip("AB", halves):
                print(f"rest {rest} {name}: {describe(half, first, rest)}")
    print("\n== phrases of 3 or more words after a space or a finished word, at first 0.4")
    generator = random.Random(3)
    for low, high in ((0.02, 0.05), (0.05, 0.1), (0.1, 0.2), (0.2, 1.01)):
        print(f"-- rest chance {low} to {high}")
        found = []
        for r in rows:
            if r["kind"] in ("mid-word",) or not r["items"] or r["items"][0][0] < 0.4:
                continue
            for i, (product, _) in reversed(list(enumerate(r["items"]))):
                chance = product / r["items"][0][0]
                if i >= 2 and low <= chance < high:
                    found.append((r["tail"], " ".join(r["words"][: i + 1]), r["actual"]))
                    break
        for tail, phrase, actual in generator.sample(found, min(20, len(found))):
            print(f"{tail!r} | {phrase} | typed: {actual!r}")


if __name__ == "__main__":
    main(sys.argv[1])
