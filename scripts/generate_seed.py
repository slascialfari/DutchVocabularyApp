#!/usr/bin/env python3
"""Generate learning items for the seed deck from the frequency list using OpenAI.

The API key is read from the macOS Keychain (service "openai-api-key"); it is never
printed or written to disk.

Frequency list (not committed): OpenSubtitles 2018 Dutch list from
https://github.com/hermitdave/FrequencyWords, saved as data/sources/nl_50k.txt:
    curl -sSfL -o data/sources/nl_50k.txt \
      https://raw.githubusercontent.com/hermitdave/FrequencyWords/master/content/2018/nl/nl_50k.txt

Test run (50 words sampled across frequency bands, full cards):
    python3 scripts/generate_seed.py --sample 50
Seed deck (N unique lemmas, two passes, resumable):
    python3 scripts/generate_seed.py --lemmas 600
  Pass 1 maps frequent word forms to lemmas with a cheap model (cached in data/seed/lemmas.json).
  Pass 2 writes full cards for the first N useful unique lemmas (cached in data/seed/cards.json).
  Output: data/seed/seed.json
"""
import argparse
import json
import os
import re
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FREQ_FILE = os.path.join(ROOT, "data", "sources", "nl_50k.txt")
OUT_DIR = os.path.join(ROOT, "data", "seed")
LEMMA_CACHE = os.path.join(OUT_DIR, "lemmas.json")
CARD_CACHE = os.path.join(OUT_DIR, "cards.json")

LEARNER = """The learner: native-level English, lives in the Netherlands, roughly A2 in Dutch.
Their goal is to understand everyday spoken Dutch from native speakers: family life with
a Dutch partner and in-laws, a baby on the way, neighbours, shops, the doctor, the gemeente."""

CARD_RULES = """- lemma: the dictionary form. Inflected forms map to the base form ("gaat" -> "gaan",
  "huizen" -> "huis"). Nouns include their article ("de afspraak", "het huis").
- kind: word, separableVerb (e.g. "langskomen") or particle (e.g. "even", "toch", "maar", "hoor").
- english: a short gloss of the most common sense(s), max ~6 words.
- cefr: estimated CEFR level of the lemma for a learner of Dutch.
- usefulness: 1-5, how useful this item is for understanding everyday family and daily-life
  conversation in the Netherlands (5 = essential, 1 = rare outside films, e.g. "vampier").
- examples: exactly 3 natural sentences as a native speaker in the Netherlands would say them
  (Netherlands Dutch, not Flemish), with natural English translations. Prefer family, home,
  baby, neighbours, shopping, appointments and admin contexts when natural. Keep sentences
  short and spoken (5-12 words), and use the word in its most common sense. Vary the forms
  (e.g. different tenses or word order) so the learner sees how it really appears.
- expressions: 0-3 multi-word units a native uses in daily life whose meaning or form a learner
  could not simply guess from the single word: fixed expressions ("ik heb er zin in",
  "dat heeft geen zin"), strong collocations ("rekening houden met", "een afspraak maken")
  and separable verbs built on it ("oplossen" for "lossen", "volhouden" for "houden").
  NOT allowed: derived single words ("regelen" for "regel"), simple noun lists ("oom en neef"),
  literal phrases that just repeat the word's meaning, rare or literary idioms.
  An empty list is better than a weak expression. Each has its own gloss, cefr, kind
  ("expression" or "separableVerb") and one natural example with translation.
- If the frequent form is mostly used as part of a separable verb (e.g. "lossen" in
  "ze lossen het op"), make that separable verb the first expression."""

SAMPLE_PROMPT = """You create vocabulary learning items for one Dutch learner.

""" + LEARNER + """

For each input word from a subtitle frequency list, return one entry:
- skip: true only for proper names, English words, fragments or tokens that are not
  real Dutch words. Otherwise false. Explain in skip_reason (empty string if not skipped).
""" + CARD_RULES

LEMMA_PROMPT = """You normalise words from a Dutch subtitle frequency list for one learner.

""" + LEARNER + """

For each input word return:
- skip: true for proper names, English words, interjection fillers, fragments or non-Dutch tokens.
- lemma: the dictionary form ("dacht" -> "denken", "huizen" -> "het huis"). Nouns include their
  article. Possessives/pronoun forms keep their own lemma ("haar", "hun"). Use "" when skipped.
- kind: word, separableVerb or particle.
- cefr: estimated CEFR level of the lemma.
- usefulness: 1-5 for understanding everyday family and daily-life conversation in the Netherlands.
Return entries in the same order as the input."""

CARD_PROMPT = """You create vocabulary learning cards for one Dutch learner.

""" + LEARNER + """

Each input line is already a Dutch lemma. For each, return one card:
""" + CARD_RULES + """
- input: repeat the input lemma exactly.
- skip: always false; skip_reason: always "".
Return cards in the same order as the input."""

EXAMPLE = {
    "type": "object",
    "additionalProperties": False,
    "required": ["dutch", "english"],
    "properties": {"dutch": {"type": "string"}, "english": {"type": "string"}},
}
CEFR = {"type": "string", "enum": ["A1", "A2", "B1", "B2", "C1", "C2"]}
KIND = {"type": "string", "enum": ["word", "separableVerb", "particle"]}
USEFUL = {"type": "integer", "enum": [1, 2, 3, 4, 5]}


def wrap(item_schema):
    return {
        "type": "object",
        "additionalProperties": False,
        "required": ["items"],
        "properties": {"items": {"type": "array", "items": item_schema}},
    }


CARD_SCHEMA = wrap({
    "type": "object",
    "additionalProperties": False,
    "required": ["input", "skip", "skip_reason", "lemma", "kind", "english",
                 "cefr", "usefulness", "examples", "expressions"],
    "properties": {
        "input": {"type": "string"},
        "skip": {"type": "boolean"},
        "skip_reason": {"type": "string"},
        "lemma": {"type": "string"},
        "kind": KIND,
        "english": {"type": "string"},
        "cefr": CEFR,
        "usefulness": USEFUL,
        "examples": {"type": "array", "items": EXAMPLE},
        "expressions": {
            "type": "array",
            "items": {
                "type": "object",
                "additionalProperties": False,
                "required": ["dutch", "english", "cefr", "kind", "example"],
                "properties": {
                    "dutch": {"type": "string"},
                    "english": {"type": "string"},
                    "cefr": CEFR,
                    "kind": {"type": "string", "enum": ["expression", "separableVerb"]},
                    "example": EXAMPLE,
                },
            },
        },
    },
})

LEMMA_SCHEMA = wrap({
    "type": "object",
    "additionalProperties": False,
    "required": ["input", "skip", "lemma", "kind", "cefr", "usefulness"],
    "properties": {
        "input": {"type": "string"},
        "skip": {"type": "boolean"},
        "lemma": {"type": "string"},
        "kind": KIND,
        "cefr": CEFR,
        "usefulness": USEFUL,
    },
})

usage_lock = threading.Lock()
usage_total = {"in": 0, "out": 0}


def api_key():
    try:
        return subprocess.run(
            ["security", "find-generic-password", "-s", "openai-api-key", "-w"],
            check=True, capture_output=True, text=True,
        ).stdout.strip()
    except subprocess.CalledProcessError:
        sys.exit("OpenAI key not found in Keychain (service 'openai-api-key').")


def load_frequency():
    if not os.path.exists(FREQ_FILE):
        sys.exit("Frequency list missing: %s (see the download command at the top of this script)" % FREQ_FILE)
    words = []
    with open(FREQ_FILE, encoding="utf-8") as f:
        for rank, line in enumerate(f, start=1):
            parts = line.split()
            if len(parts) != 2:
                continue
            word = parts[0]
            # Skip single letters, numbers and tokens with punctuation.
            if len(word) < 2 or not re.fullmatch(r"[a-zà-ÿ'-]+", word):
                continue
            words.append((rank, word))
    return words


def sample_words(words, n):
    """Spread a sample across frequency bands so quality is judged at every level."""
    bands = [(1, 500, 0.2), (500, 1500, 0.3), (1500, 3000, 0.3), (3000, 5000, 0.2)]
    picked = []
    for lo, hi, share in bands:
        band = [w for w in words if lo <= w[0] < hi]
        k = max(1, round(n * share))
        step = max(1, len(band) // k)
        picked.extend(band[::step][:k])
    return picked[:n]


def call_openai(key, model, system, lines, schema, name):
    user = "Entries for these, in this order:\n" + "\n".join(lines)
    body = {
        "model": model,
        "messages": [{"role": "system", "content": system}, {"role": "user", "content": user}],
        "response_format": {
            "type": "json_schema",
            "json_schema": {"name": name, "strict": True, "schema": schema},
        },
    }
    req = urllib.request.Request(
        "https://api.openai.com/v1/chat/completions",
        data=json.dumps(body).encode(),
        headers={"Authorization": "Bearer " + key, "Content-Type": "application/json"},
    )
    for attempt in range(4):
        try:
            with urllib.request.urlopen(req, timeout=300) as resp:
                data = json.load(resp)
            usage = data.get("usage", {})
            with usage_lock:
                usage_total["in"] += usage.get("prompt_tokens", 0)
                usage_total["out"] += usage.get("completion_tokens", 0)
            return json.loads(data["choices"][0]["message"]["content"])["items"]
        except urllib.error.HTTPError as e:
            msg = e.read().decode(errors="replace")[:500]
            if e.code in (429, 500, 502, 503) and attempt < 3:
                time.sleep(10 * (attempt + 1))
                continue
            raise RuntimeError("OpenAI error %s: %s" % (e.code, msg))
        except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as e:
            if attempt < 3:
                time.sleep(10)
                continue
            raise RuntimeError("Request failed: %s" % e)


def load_json(path, default):
    if os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    return default


def save_json(path, data):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)
    os.replace(tmp, path)


def run_sample(key, args, words):
    chosen = sample_words(words, args.sample)
    results = []
    for i in range(0, len(chosen), 10):
        batch = chosen[i:i + 10]
        items = call_openai(key, args.model, SAMPLE_PROMPT, [w for _, w in batch], CARD_SCHEMA, "cards")
        ranks = dict((w, r) for r, w in batch)
        for item in items:
            item["rank"] = ranks.get(item["input"])
        results.extend(items)
        print("  %d/%d words done" % (len(results), len(chosen)), flush=True)
    out = os.path.join(OUT_DIR, "sample%d_%s.json" % (args.sample, args.model))
    save_json(out, {"model": args.model, "items": results})
    print("Wrote %d items to %s" % (len(results), out))


def run_lemmas(key, args, words):
    # Pass 1: lemmatise frequent forms until we have enough useful unique lemmas.
    cache = load_json(LEMMA_CACHE, {})
    def unique_lemmas():
        seen, out = set(), []
        for rank, w in words:
            e = cache.get(w)
            if e is None:
                break
            if e["skip"] or not e["lemma"] or e["usefulness"] < args.min_usefulness:
                continue
            if e["lemma"] in seen:
                continue
            seen.add(e["lemma"])
            out.append(dict(e, rank=rank))
        return out

    pos = 0
    max_forms = min(len(words), args.lemmas * 8)  # safety cap on pass-1 cost
    while len(unique_lemmas()) < args.lemmas and pos < max_forms:
        todo = [w for _, w in words[pos:pos + 800] if w not in cache]
        pos += 800
        batches = [todo[i:i + 50] for i in range(0, len(todo), 50)]
        def lem(batch):
            return batch, call_openai(key, args.fast_model, LEMMA_PROMPT, batch, LEMMA_SCHEMA, "lemmas")
        with ThreadPoolExecutor(max_workers=args.workers) as ex:
            for batch, items in ex.map(lem, batches):
                by_input = dict((it["input"], it) for it in items)
                for w in batch:
                    # A word the model didn't echo back is treated as skipped, so it can't stall the loop.
                    cache[w] = by_input.get(w) or {"input": w, "skip": True, "lemma": "", "kind": "word", "cefr": "C2", "usefulness": 1}
        save_json(LEMMA_CACHE, cache)
        print("  pass 1: %d forms read, %d useful unique lemmas" % (pos, len(unique_lemmas())), flush=True)

    lemmas = unique_lemmas()[: args.lemmas]

    # Pass 2: full cards per lemma, resumable.
    cards = load_json(CARD_CACHE, {})
    todo = [l["lemma"] for l in lemmas if l["lemma"] not in cards]
    batches = [todo[i:i + 10] for i in range(0, len(todo), 10)]
    lock = threading.Lock()
    done = [len(lemmas) - len(todo)]
    def card(batch):
        items = call_openai(key, args.model, CARD_PROMPT, batch, CARD_SCHEMA, "cards")
        with lock:
            by_input = dict((it["input"], it) for it in items)
            for l in batch:
                if l in by_input:
                    cards[l] = by_input[l]
            done[0] += len(batch)
            save_json(CARD_CACHE, cards)
            print("  pass 2: %d/%d cards" % (done[0], len(lemmas)), flush=True)
    with ThreadPoolExecutor(max_workers=args.workers) as ex:
        list(ex.map(card, batches))

    items = []
    for l in lemmas:
        c = cards.get(l["lemma"])
        if not c:
            continue
        c = dict(c, rank=l["rank"])
        c.pop("skip", None)
        c.pop("skip_reason", None)
        items.append(c)
    out = os.path.join(OUT_DIR, "seed.json")
    save_json(out, {"model": args.model, "source": "OpenSubtitles 2018 frequency list (hermitdave/FrequencyWords)", "items": items})
    print("Wrote %d cards to %s" % (len(items), out))


def main():
    ap = argparse.ArgumentParser()
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--sample", type=int, help="sample N words across frequency bands")
    g.add_argument("--lemmas", type=int, help="build the seed deck with N unique lemmas")
    ap.add_argument("--model", default="gpt-5.5")
    ap.add_argument("--fast-model", default="gpt-5.4-mini")
    ap.add_argument("--min-usefulness", type=int, default=2)
    ap.add_argument("--workers", type=int, default=4)
    args = ap.parse_args()

    words = load_frequency()
    key = api_key()
    os.makedirs(OUT_DIR, exist_ok=True)
    try:
        if args.sample:
            run_sample(key, args, words)
        else:
            run_lemmas(key, args, words)
    finally:
        print("Tokens used: in %d, out %d" % (usage_total["in"], usage_total["out"]))


if __name__ == "__main__":
    main()
