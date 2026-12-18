# Backlog

Each slice is a thin, end-to-end feature I can use on my iPhone. I review it before the next slice starts and can reorder anything below.

## Next up

### S0 — Project skeleton ✅ (done 18 Dec, Simulator; iPhone install pending Apple ID setup)
- Xcode SwiftUI project, SwiftData model for `LearningItem` (word or expression) and its review state, git repo.
- **Done when:** the app runs on simulator and iPhone with an empty home screen.

### S1 — Know / don't know check ✅ (built 18 Dec: 600 words + 1,220 expressions = 1,820 cards; awaiting test on iPhone)
- Bundle a seed deck: about 1,500 frequent words plus their common expressions, each with an English gloss, 3 example sentences and a CEFR level (A1–C1; frequency plus AI judgement, so easy-word expressions like *ik heb er zin in* are graded correctly). Generated once with an OpenAI script, prioritising family and daily-life topics.
- Flashcards in frequency order: tap the card to reveal the translation (tap again to hide), optional "Show in a sentence", then mark Know it / Not sure / Don't know.
- **Done when:** I can map 100 items in about 5 minutes and see counts per status.

### S2 — Spaced repetition reviews (recognition)
- Daily queue from "don't know" and "not sure" items, capped to fit 5–10 minutes.
- Card shows a Dutch example sentence with the item highlighted → tap to reveal meaning → "Did you know it?" No / Almost / Yes. Each button shows when the item comes back; the gaps grow with each Yes. Three answers, not Anki's four, because four was unclear in the prototype.
- **Done when:** I can do a daily review and items come back on a schedule.

### S3 — Audio
- Play each item and sentence in Dutch. Start with the built-in iOS voice.
- **Done when:** every card has a play button and can auto-play.

### S4 — Import any Dutch text + coverage
- Paste any Dutch text (transcript, news article, message, letter) → split it into words and expressions (OpenAI) → show coverage % against my vocabulary → tag each unknown item with a CEFR level → pre-select items at my level or one above; I choose which to add to the queue.
- On import: give the text a name, a type (Easy Dutch / News / Message / Letter / Other) and optionally **pin it as a benchmark**.
- Texts library: every import with its current %; pin or unpin from there.
- Home shows only pinned benchmarks (2–3), each re-scored as vocabulary grows, with a 95% "comfortable" marker.
- **Done when:** I can paste a news article, name it, pin it, see its coverage % on Home, and add its unknown words.

### S5 — Difficulty control
- Automatic: many "No" answers → fewer and easier new items; few → more and harder.
- Manual setting: new word difficulty Easier / Auto / Harder, plus new items per day.
- **Done when:** after a run of "No" answers, the next session introduces noticeably easier items, and the setting overrides it.

## Later
- iOS Share Sheet: share an article from Safari, or text from any app, straight into the app.
- Import from a URL (fetch the article text automatically).
- Fresh AI-generated sentences at review time, so I don't memorise one card.
- Short stories built from known vocabulary.
- Separate listening-recognition track.
- Fake words in the assessment.
- Active recall (English → Dutch).
