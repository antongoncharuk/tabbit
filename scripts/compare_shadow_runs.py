"""Compares shadow runs of the suggestion quality evaluation, independent of the app's own limits.

    python3 scripts/compare_shadow_runs.py baseline.json candidate.json ...

Every model is judged with the same two stopping rules over a range of limits, so models are compared
at the same precision instead of at limits that were tuned for one of them.
"""
import json
import math
import random
import re
import sys

CAP = 6


def fold(text):
    return text.lower().replace("\u2019", "'")


def bare(word):
    return re.sub(r"[^\w]+$", "", word)


def words_of(step):
    """[(word, [p of its tokens])] up to the first line break or sentence end."""
    text, spans = "", []
    for token in step["trace"]["steps"]:
        spans.append((len(text), len(text) + len(token["text"]), token["score"]["p"]))
        text += token["text"]
    line = re.split(r"[\r\n]", text)[0]
    found = [m for m in re.finditer(r"\S+", line)]
    if not step["trace"].get("endOfText") and found and found[-1].end() == len(text):
        found.pop()
    result, used = [], 0
    for match in found[:CAP]:
        probabilities = []
        while used < len(spans) and spans[used][0] < match.end():
            probabilities.append(spans[used][2])
            used += 1
        result.append((match.group(), probabilities or [1.0]))
        if match.group()[-1] in ".!?":
            break
    return text, result


def right_words(text, words, actual):
    if not words or not actual:
        return 0
    if text[:1].isspace() != actual[:1].isspace():
        return 0
    typed = fold(actual).split()
    count = 0
    for (word, _), truth in zip(words, typed):
        if bare(fold(word)) != bare(truth) or not bare(truth):
            break
        count += 1
    return count


def load(path):
    rows = []
    for step in json.load(open(path))["replay"]:
        if not step.get("trace"):
            continue
        text, words = words_of(step)
        product, tokens, items = 1.0, 0, []
        for _, probabilities in words:
            for p in probabilities:
                product *= max(p, 1e-9)
                tokens += 1
            items.append((product, product ** (1 / tokens)))
        rows.append(dict(key=(step["replay"], step["position"]), text=step["replay"], lang=step["lang"],
                         kind=step["positionKind"], items=items, right=right_words(text, words, step["actual"]),
                         words=[word for word, _ in words], tail=step.get("typedTail", "")[-40:], actual=step["actual"][:50]))
    return {row["key"]: row for row in rows}


def shown(row, rule, limit):
    """How many words the rule shows. chance: whole-phrase chance; mean: first word 0.65, then token average."""
    items = row["items"]
    if rule == "chance":
        return sum(1 for product, _ in items if product >= limit)
    if not items or items[0][0] < 0.65:
        return 0
    return max([i + 1 for i, (_, mean) in enumerate(items) if i == 0 or mean >= limit])


def totals(rows, rule, limit):
    count = right = ghosts = 0
    for row in rows:
        n = shown(row, rule, limit)
        if n:
            ghosts += 1
            count += n
            right += min(n, row["right"])
    return ghosts, count, right


LIMITS = [i / 50 for i in range(2, 50)]


def at_precision(rows, rule, precision):
    """The most right words per 100 keystrokes at this precision or better: (right, words per ghost, limit)."""
    best = (0.0, 0.0, None)
    for limit in LIMITS:
        ghosts, count, right = totals(rows, rule, limit)
        if count and right / count >= precision and 100 * right / len(rows) > best[0]:
            best = (100 * right / len(rows), count / ghosts, limit)
    return best


def next_word(rows):
    boundary = [r for r in rows if r["kind"] in ("after-space", "after-sentence", "after-punct", "line-start")]
    return 100 * sum(r["right"] > 0 for r in boundary) / max(len(boundary), 1), len(boundary)


def calibration(rows):
    parts = []
    for low in (0.5, 0.6, 0.7, 0.8, 0.9):
        group = [r for r in rows if r["items"] and low <= r["items"][0][0] < low + 0.1 + (low == 0.9) * 0.01]
        if group:
            parts.append(f"{low:.1f}+: {100 * sum(r['right'] > 0 for r in group) / len(group):.0f}% of {len(group)}")
    return ", ".join(parts)


def bootstrap(base, candidate, measure, rounds=300):
    texts = sorted({row["text"] for row in base})
    grouped = [{t: [r for r in rows if r["text"] == t] for t in texts} for rows in (base, candidate)]
    generator, differences = random.Random(1), []
    for _ in range(rounds):
        sample = generator.choices(texts, k=len(texts))
        first, second = ([r for t in sample for r in g[t]] for g in grouped)
        differences.append(measure(second) - measure(first))
    differences.sort()
    return differences[int(rounds * 0.025)], differences[int(rounds * 0.975) - 1]


def main(paths):
    runs = {path.split("/")[-1].removesuffix(".json"): load(path) for path in paths}
    keys = set.intersection(*(set(run) for run in runs.values()))
    names = list(runs)
    rows = {name: [runs[name][key] for key in sorted(keys)] for name in names}
    print(f"{len(keys)} keystrokes in every run; missing: " + ", ".join(f"{n} {len(runs[n]) - len(keys)}" for n in names))
    for language in ("all", "en", "de"):
        print(f"\n== {language}")
        for name in names:
            chosen = [r for r in rows[name] if language in ("all", r["lang"])]
            accuracy, spots = next_word(chosen)
            print(f"{name}: next word right {accuracy:.1f}% of {spots}")
            for rule in ("chance", "mean"):
                cells = []
                for precision in (0.4, 0.5, 0.6, 0.7):
                    right, length, limit = at_precision(chosen, rule, precision)
                    cells.append(f"{precision:.0%}: {right:.1f} ({length:.1f} words, limit {limit})")
                print(f"  {rule}, right words per 100 keys at precision " + "; ".join(cells))
            print(f"  first word, stated chance against truth: {calibration(chosen)}")
    print("\n== against", names[0], "(95% interval over texts)")
    for name in names[1:]:
        low, high = bootstrap(rows[names[0]], rows[name], lambda r: next_word(r)[0])
        print(f"{name}: next word {next_word(rows[name])[0] - next_word(rows[names[0]])[0]:+.1f} points ({low:+.1f} to {high:+.1f})")


if __name__ == "__main__":
    main(sys.argv[1:])
