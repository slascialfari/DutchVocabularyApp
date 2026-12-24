# Progress map — plan (draft, not built yet)

Idea (Stefano): the Progress tab becomes a map of everything the app can teach me. Each word or expression is one dot in a grid, coloured by how well I know it. Related items sit together in regions. I can switch the grouping (meaning, level, …), see what's missing in a region, and practise a region to complete it. Reviews move from No / Almost / Yes to a 0–5 confidence rating that drives how fast each dot fades.

## 1. The map

**Dots.** One dot per card: 1,820 today, ~4,000 at the ~3,000-word target. A 5 pt dot with a 2 pt gap gives ~52 columns on an iPhone. The full deck fits on one screen (~35 rows) and the 4,000-card deck takes about 1.5 screens, so no zoom is needed to see the whole picture. Pinch to zoom into a region. Drawn with SwiftUI `Canvas`, which handles thousands of dots smoothly.

**Colours** (computed from the memory model in section 3, not stored):

| Colour | Meaning |
|---|---|
| Grey | Not seen yet: never checked or reviewed |
| Red | Not known: rated 0–1 last time, or faded far |
| Yellow | Fading: I knew it, but it's overdue and probably slipping (or was rated 2–3 and not practised since) |
| Light green | Known, recently confirmed |
| Dark green | Solid: rated 5 repeatedly, long stability (the "gezellig" words) |

**Regions.** Each region is a patch of dots with a label ("Question words", "Family", "Time", "Money & bills"…). Regions are laid out as blocks (like a treemap made of dots). A free-form scatter would be harder to read, and the dots would jump around whenever words are added. Inside a region, closely related items sit next to each other (wat/waar/wie/wanneer/waarom in a row).

**Tap a region** to open a sheet: name, the counts by colour ("42 cards: 18 solid, 6 fading, 3 not known, 15 not seen"), the cards listed by colour, and **Practise this region**.

## 2. Lenses (switchable groupings)

Switching lens animates every dot to its new position, so you can watch where the gaps go.

| Lens | Regions | Data |
|---|---|---|
| Meaning (default) | ~25 themes, each split into 2–6 subthemes | AI-assigned once, offline (see 4) |
| Level | A1 · A2 · B1 · B2+ (today: 503 · 867 · 468 · 79) | already on every card |
| Type | Words · Expressions · Separable verbs · Particles (556 · 1,195 · 123 · 43) | already on every card |
| Frequency | Top 100 · 100–300 · 300–600 · 600+ | already on every card (rank) |
| Word family | each base word with its expressions (zoeken → op zoek naar, iets zoeken…) | already in the seed |
| Benchmark text (after S4) | one region per pinned text: the cards that occur in it | from the import |

The Benchmark lens connects the map to the 95% target: it shows exactly which dots stand between me and understanding that text.

## 3. Confidence 0–5 and fading

**The rating.** After revealing a card, I rate it 0–5:

| | Meaning | Effect |
|---|---|---|
| 0 | No idea | back in this lesson (3 cards later), new sentence |
| 1 | Rings a bell, but no | back in this lesson, new sentence |
| 2 | Half: got it only after the reveal, or only partly | short interval, fades fast |
| 3 | Got it, but slowly or unsure | moderate interval |
| 4 | Got it | long interval |
| 5 | Know it for sure: instant, like *gezellig* | very long interval, fades very slowly |

**The model.** Each card gets a *stability* S (days) and a last-review date. Estimated recall decays over time: `recall = 0.9 ^ (days since review / S)`, so recall is 90% after S days. The rating sets the next S:

- First time: 0–1 → relearn now · 2 → 1 day · 3 → 3 days · 4 → 10 days · 5 → 30 days.
- Later: 5 → S × 3.5 · 4 → S × 2.5 · 3 → S × 1.3 · 2 → S × 0.5 · 0–1 → S = 1 day, count a lapse.
- The card is due when recall reaches 90% (after S days). Colour: green while recall ≥ 90%, yellow while 70–90%, red below 70%.

These numbers are a starting point, to tune against real use. This is the same idea behind FSRS, the scheduler Anki uses now, kept simple. Higher confidence gives a longer S, so the dot stays green longer, which is exactly the behaviour described above.

**Check stays fast.** "Know it" in Check counts as a 4 (S = 10 days, later reviewed in a lesson so false "knowns" get caught). An optional long press means "5, sure" for words like *ja* or *gezellig*. "Not sure" counts as 2 and "Don't know" as 0.

**Migration.** Existing cards keep their progress: current interval → S, last review → last-review date. Yes ≈ 4, Almost ≈ 2, No ≈ 0.

**Cost.** Six buttons are slightly slower than three. Worth prototyping both a 0–5 row and a swipe/slider before deciding.

## 4. Where the regions come from

Offline, once per deck version, extending `scripts/generate_seed.py`:

1. **Theme list:** gpt-5.5 reads all cards and proposes ~25 themes with subthemes, including grammar-shaped groups that matter for meaning (question words, pronouns, prepositions, connectors, time words).
2. **Assignment:** each card is placed in one subtheme, in batches with a fixed schema. Expressions go by their *meaning*, not their base word (the Word family lens covers base words).
3. **Order inside a subtheme:** embeddings (`text-embedding-3-small`) sort near-synonyms next to each other.
4. Output `map.json` (card key → region per lens, plus order), bundled like `seed.json`. A local review page, like the seed review, lets me check the themes before they ship.

New cards from imports or "Add to my lessons" are assigned in the app with one small API call, or dropped into an "Unsorted" region until the next deck update.

## 5. Practising a region

- **Practise this region** starts an extra lesson built from that region: red first, then yellow, then grey (new, shown flashcard style).
- **Focus region** (optional): pin a region so the daily plan takes its *new* cards from there first. Reviews stay global, so nothing fades elsewhere.
- A region "completes" when every dot is green, which gives a natural goal without streaks or XP.

## 6. Proposed slices

| Slice | What I'd see | Notes |
|---|---|---|
| **M1 Map v0** | Progress tab: dots for all cards, Level / Type / Frequency lenses with animated switching, colours from current data (yellow = overdue, or "Almost" not practised since) | no AI, all data already there; proves the visual and the performance |
| **M2 Meaning regions** | Meaning and Word family lenses, region labels | offline AI pass + review page |
| **M3 Region sheet + practise** | tap region → counts, list, Practise this region; Focus region | reuses the lesson code |
| **M4 Confidence 0–5** | new rating row in lessons, stability model, true fading colours, migration | changes the scheduler: biggest slice |
| **M5 Benchmark lens** | one region per pinned text | after S4 Import |

Before M1: add the map screen to the prototype so we can try the layout and the 0–5 row on paper first.

## Open questions

1. Order: Map (M1–M3) before S4 Import, or after?
2. Confidence: a 0–5 button row, or fewer choices with clear labels (e.g. 0 / 2 / 4 / 5)?
3. Should Check also use 0–5, or stay at three quick answers (with long press for "sure")?
4. One map with lenses, or also a small version on Home?
