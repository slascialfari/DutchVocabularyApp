# Backlog

Each slice is a thin, end-to-end feature I can use on my iPhone. I review it before the next slice starts and can reorder anything below.

## Next up

### S0 — Project skeleton ✅ (done 18 Dec, Simulator; iPhone install pending Apple ID setup)
- Xcode SwiftUI project, SwiftData model for `LearningItem` (word or expression) and its review state, git repo.
- **Done when:** the app runs on simulator and iPhone with an empty home screen.

### S1 — Know / don't know check ✅ (18 Dec: 600 words + 1,220 expressions = 1,820 cards; tried on iPhone, "experience is ok")
- Bundle a seed deck: about 1,500 frequent words plus their common expressions, each with an English gloss, 3 example sentences and a CEFR level (A1–C1; frequency plus AI judgement, so easy-word expressions like *ik heb er zin in* are graded correctly). Generated once with an OpenAI script, prioritising family and daily-life topics.
- Flashcards in frequency order: tap the card to reveal the translation (tap again to hide), optional "Show in a sentence", then mark Know it / Not sure / Don't know.
- **Done when:** I can map 100 items in about 5 minutes and see counts per status.

### S2 — Spaced repetition reviews (recognition) ✅ (built 18 Dec; awaiting test on iPhone)
- **Daily plan**, rebuilt on every launch: reviews scheduled for today (incl. overdue) + new cards from Check up to a daily limit (Settings, default 20). Cards practised today don't return today. Reviews and new cards are mixed; a last lesson under half size is merged. When the plan is done: "All done for today", with an optional Extra lesson only if new cards are waiting beyond the limit.
- The plan is split into **lessons** (Settings: 5/10/15/20/30 cards, default 10 ≈ 3 min) with a clear end: knew / almost / missed, then "Next lesson" with how many are left today. A "No" comes back 3 cards later in the same lesson, with a new sentence.
- Gaps on "Got it": 3 → 8 → 20 → 50 days, then mastered (60+ days). "Kinda": see S6. Example sentences rotate between reviews.
- Card shows a Dutch example sentence with the item highlighted → tap to reveal meaning → "Did you know it?" No / Kinda / Got it (renamed in S6). Each button shows when the item comes back; the gaps grow with each Yes. Three answers, not Anki's four, because four was unclear in the prototype.
- **Done when:** I can do a daily review and items come back on a schedule.

### S2b — Fresh AI sentence on every review ✅ (built 18 Dec; idea from using S2)
- Stored sentences repeat, so I'd memorise the sentence instead of the word. Now each review card gets a new OpenAI sentence (gpt-5.5, low reasoning), different from every sentence already seen for that item, with the used word form highlighted.
- Generated in the background when the app opens (≈8 s per 10 cards), so reviews don't wait. Offline / no key: stored sentences, never the one shown in Check.
- In-app OpenAI key: Settings (gear on Home), saved in the iPhone Keychain, with a connection test. S3 and S4 reuse it.
- **Done when:** the same card shows a different sentence at each review.

### S3 — Read: stories from my words (idea from using S1) ✅
- AI (OpenAI, live in the app) writes a short story or dialogue (~150 words) from words I marked known, plus 2–3 words I'm learning (~95% known).
- I pick a setting (in-laws, verloskundige, gemeente, random) or let it choose.
- Tap any word for its meaning; tapping a "known" word offers "Didn't know this one?" → moves it to review. This checks whether "known" marks hold up in context.
- Read-aloud button; optional 2 comprehension questions.
- Reuses the in-app OpenAI key from S2b.
- **Done when:** I can generate a story from my known words, read it, look up words, and flag words I didn't actually know.

### S6 — Everything fades; known words get tested ✅
- Answers renamed No / Kinda / Got it. "Kinda" climbs a short ladder (1 → 2 → 4 → 8 days) and halves a long gap.
- Nothing leaves the rotation: known and mastered words come back as **spot checks** (Settings: 0/5/10/15/20 per day, default 10), mixed through the lessons with a "Spot check" badge; never-tested words first, then the most overdue.
- "Know it" in Check schedules a first spot check 2–5 weeks out (spread per word). Words marked known before S6 get one within the next 4 weeks.
- Spot check result: Got it → stays known, longer gap. Kinda / No → back to learning.
- Lesson summary: "Spot checks: N of M confirmed…".
- Stories prefer sticky words (learning, missed 2+ times) as targets.
- **Done when:** a lesson shows spot checks with a badge, the summary reports them, and the tests cover the new schedule and plan.
- Next (not built): memory hooks for sticky words (AI), lighter green for "said known, never tested" on the map.

### M1 — Progress map v0 ✅
- Progress tab: one dot per card, coloured Solid / Known / Not proven yet / Fading / Not known / Not seen (from the S6 schedule), with a legend and totals.
- Group by Level, Type or Frequency; switching animates the dots to their new regions. Inside a region, dots run best-known first, so each region reads as a bar.
- Tap a region: its counts by colour and its words.
- **Done when:** the tab shows every card as a dot in the right colour, regions per lens, and a region sheet.
- Next: M2 meaning regions (AI themes), M3 practise a region. See `docs/PROGRESS_MAP.md`.

### S7 — Tap a word in any sentence ✅
- Lesson and Check sentences: every word is tappable (like stories). The sheet shows the dictionary form and the meaning in this sentence (AI lookup, ~2 s, cached), plus "Add to my lessons" or "Didn't know this one".
- In a lesson, tapping the card's own highlighted word before revealing just shows the meaning.
- Added words keep the sentence as their example and get kind + CEFR from the lookup, so they land in the right map region.
- **Done when:** tapping an unknown word in a lesson sentence shows its meaning and can add it.
- Later: the same from other apps (share sheet) — see Later.

### S8 — Quick placement test ✅ (removed 28 Dec with the Check tab; words it marked keep their status)
- Home → "Quick placement test · 5 min" (shown while 200+ cards are unchecked). 40 cards: 5 from each of 8 frequency bands of the unchecked cards, easy to rare; Know it / Don't know (optional Show meaning).
- Passed bands (≥3 of 5 known, scanning from the most common, stopping at the first weak band) are marked known as a claim ("not proven yet"); spot checks verify them over the coming weeks. Answered cards get their answer; the rest stays in Check.
- The result is shown first; nothing changes until **Apply**.
- **Done when:** the test runs from Home, shows the estimate, and Apply updates Check, Home and the map.

### Quick rating in map lists ✅
- In a map group's word list, each **not-seen** row has ✕ / ? / ✓ (don't know / not sure / know it), checked as in Check. Practised words are tested in lessons only.
- A tagged word moves to its new group straight away (counts update) and keeps its buttons there, so tapping another one still replaces the answer. The list starts with what needs attention (not seen first).

### Lesson colour chip ✅
- Each lesson card shows what it tests, in map colours: red = New word / Missed last time; light green = Learning or Spot check · not proven yet; yellow = Fading; green / dark green = Spot check · known / solid.

### S9 — Graded reading: texts that make sense ✅
- Stories, dialogues, messages (WhatsApp, email, letter) and short local news, written by gpt-5.5 at medium reasoning effort (was low) with a meaning-first prompt: plan, write, then reread as a native speaker and fix.
- Built from all green and yellow words (up to 1,200, most frequent first); new words are allowed when the text needs them (aim ~90–95% familiar, never at the cost of meaning); learning words only where they fit.
- Level grows with the number of green and yellow words: A2 (<700) → A2+ (<1,400) → B1 (<2,200) → B1+; longer texts and more real-life formats as it rises.
- Each text shows its level and "% familiar" (names left out), re-scored as I learn. Texts from the old prompt are deleted on launch.
- Lesson sentences: medium effort too, plus "must make complete sense; no English words".

### Search on Home ✅
- Search bar on Home: all words and expressions, Dutch or English, accent-insensitive; exact matches first, then prefix, then contains, then English meanings.
- Each result shows its map colour and status; tap → the word sheet (add to lessons / didn't know this one).
- No exact match → "Look up" with AI (works for English too) and add it to my lessons.

### Map my own words ✅
- Frequency for every card from the bundled wordfreq table (100k words; subtitles + Wikipedia + news + web + social). All 1,820 cards re-ranked once on launch; progress and check order untouched. Expressions count as rare as their rarest word; words beyond 100k are "rare".
- Frequency lens: Top 100 · 100–500 · 500–1,500 · 1,500–5,000 · 5,000–20,000 · 20,000+.
- Words I add get frequency on the spot; level (CEFR), type and meaning group (theme, ready for M2) from the AI lookup, also for words added from stories (in the background), with a backfill on launch.
- My words sit in their real groups with a ring around their dot; "Only words I added" toggle on the map.

### Explain this ✅
- Expressions, separable verbs and particles get an "Explain this" button under the translation (lessons and Check).
- AI (gpt-5.5, low effort, ~3 s): literally · why it means that · don't mix up (look-alike, e.g. nog niet / niet meer) · a memory hook.
- Stored on the card: asked once, then opens instantly on tap. Closed by default so the answer buttons stay in view.

### Back in lessons ✅
- Back arrow (top left) undoes the last answer, several steps if needed: the card's schedule and sentence are restored, the No-repeat is taken out of the queue, tallies and spot-check counts are corrected, and the card shows again with its meaning.

### R1–R4 — Practice for tricky words ✅ (built 27 Dec, branch `reinforce-tricky-words`; ahead of M2 and S5)
Tap-only exercises that make tricky words stick, chosen by word type. No typing.
- **R1 Tricky words + exercises in lessons.** Tricky = missed 2+ times, or "Kinda" twice in a row. When a tricky word's card is answered No or Kinda, a practice exercise comes 3 cards later (for a No, in place of the repeat flashcard), at most 3 per lesson. Exercises are written in the background when the lesson loads (for words tricky or one slip away), so there's no wait; if one isn't ready, "Writing…" with "Show the card instead". A wrong tap after Kinda counts as No (a lapse, back soon); a right tap changes nothing. Back undoes exercise answers too. The summary shows "Practice: 2 of 3 right."
- **R2 Word types.** The AI sets the word's type (concrete noun, verb, adjective, connector, modal particle, expression…) when it first writes an exercise, stored on the card. No bulk pass over the core list.
- **R3 Exercises by type.** Verbs: a gap in a little scene from my life (Settings → About me). Adjectives: a gap that hinges on a contrast, or "the opposite of…". Connectors: a gap where meaning and word order decide. Modal particles: a mini-dialogue, "what does *toch* add here?". Expressions: build the chunk from tiles, or "where would you hear this?". Wrong options come from my own learning words where they fit. Prompts never give the answer away (checked in code).
- **R4 Word web.** Concrete nouns: a web around the word (family, a fixed phrase, a situation, words I already know) with one node missing to pick. "Word web" button on tricky words' flashcards (hidden while a web exercise is pending).
- **Done when:** a tricky word gets an exercise of the right type later in the same lesson, the result is saved, a wrong tap after Kinda adds a lapse, and Back undoes it. Shown in the Simulator for web, gap (verb, connector), meaning (particle) and build (expression).
- Practice lesson (added 27 Dec): when today's plan is done, "Practice lesson" takes words already seen, trickiest first. Any No or Kinda there gets an exercise; "Got it" doesn't move a word's due date, so practising early never pushes it out.
- Next: let the exercise results decide when a word stops being tricky (e.g. 2 right in a row); pictures for concrete nouns if the web isn't enough.

### Remove the Check tab ✅ (28 Dec, branch `remove-check-tab`)
- The Check tab and its card-by-card screen are gone; I never used them. New words are marked from the Progress map's lists (✕ / ? / ✓). Home's "Map your vocabulary" card now opens the map. The placement test (S8) is removed too.
- **Done when:** four tabs (Home, Lessons, Read, Progress), no placement test, nothing points to Check, tests pass.

### S5 — Difficulty control
- Automatic: many "No" answers → fewer and easier new items; few → more and harder.
- Manual setting: new word difficulty Easier / Auto / Harder, plus new items per day.
- **Done when:** after a run of "No" answers, the next session introduces noticeably easier items, and the setting overrides it.

### N0–N7 — Living word network (N0–N3 built 28 Dec; N4–N7 next)
Concept: https://claude.ai/artifact/Mra6ejcCZju6922VYnea92. Words are linked the way a brain links them (sound, spelling, meaning, scene, use, contrast, my own moments); links are scheduled like cards and turn solid with use or fade without it. A 3D view in Progress beside the map.
- **N0 + N3 first look — built 28 Dec (branch `word-network`):** `tools/build_network.swift` links the 1,825 core items once at build time (embeddings for candidates, gpt-5.5 picks up to 6 links each with a kind and a short reason, then a 3D force layout) into `Resources/network.json`: 1,820 words, 6,444 links. Progress has a Map / Network switch. The network is 3D on a dark canvas: drag to turn, pinch to zoom, tap a word. Words take map colours; a link takes its weaker word's state for now (solid / growing / fading / new, grey when one word is unseen). Grey words linked to mine show by default, with a toggle for all grey words. A word's card shows its links with their reasons, tapping one turns to it, and grey words get ✕ / ? / ✓ and light up. Words added outside the core aren't linked yet (one AI call each, with N1).
- **N3b Focus and find — built 28 Dec:** tapping a word focuses it: the network turns around it, its linked words form a ring facing me, the shortest paths from words I know run outward (glowing), and the rest moves away and blurs. The card shows "From words I know" (e.g. thuis zijn › thuisblijven) with the links behind a toggle. Search finds a word by Dutch or English. Zoom goes to 12×. A revealed lesson card has "See in network", which opens the network focused on that word.
- **N1a Grow the network — built 28 Dec:** "Find or add a word" searches the network, then the 100,000-word frequency list ("Not in my network yet"), then offers "Look up … and add it" for anything typed (English too). Adding looks the word up, puts it in my lessons and links it in: one embedding call finds its closest core words (vectors ship in `Resources/network_vectors.bin`), plus spelling matches, and gpt-5.5 picks 3–6 links with kind and reason, stored as `NetworkLink` in SwiftData. Words added from lessons, stories or Home are linked in the background; older added words float loose on the outside until "Link my N added words". The card is compact by default (chevron for paths and links), tapping empty space only folds it, and "Whole network" is the way out of focus; the network centres in the space above the card. Not yet: my own links (Link it) and link strength.
- **N1 + N2 + own-word links — built 28 Dec:** links have their own memory (`LinkMemory`): two linked words recalled on the same day in lessons strengthen the link (3 → 8 → 20 days, solid at 21), a No halves the gap of that word's links and brings them back tomorrow, a link past its date fades; a link is never stronger than its weaker word. **Link it** (link button on a word's card, tap-only): pick a known word (one or two links away first, then closest in meaning, everyday function words left out), pick what connects them (including "a moment of mine"), tap one of three reasons the AI drafts from About me; saved as "my link", starting growing, first in paths. Step 1 also has a search: any of my words (any state), words from the frequency list I don't have, or "Look up … and add it" for anything typed, expressions too; an added word joins my lessons, is linked in by the AI in the background and becomes the partner. When the AI and I link the same two words, my link is the one kept. Added words keep a meaning vector, so new words also link to my earlier added words (het bonnetje → de kassa, pinnen).
- **Fixes 29 Dec:** an exercise's result stays until I tap Continue (a right answer no longer moves on after 1.6 s). The Word web button is gone from lesson cards (the word-web exercise stays); Explain this and See in network are full-width buttons of the same size. Under an explanation (lesson card or the network's Explain tab) I can ask follow-up questions; only the explanation is stored, the chat lasts while the card is open. The network card opens into three tabs: Links (default) · Paths · Explain; Explain works for any word and is kept on the card once asked. Link it's reason is optional: save without one, type my own words (English is fine) and make them a Dutch phrase, keep them as typed, or ask for three suggestions; reasons no longer pull in family or baby topics.
- **Fix 29 Dec, lesson sentences:** every fresh sentence must make sense on its own (no story, no earlier sentence). The AI first pictures a concrete scene where the item is really used, then writes the sentence; no more rotating topic per item (forcing one made sentences odd, e.g. weekend plans or the baby), just variety across the batch. Sentences written in advance with the old prompt are dropped once and rewritten.
- **Fix 29 Dec, daily card limit:** a day's plan holds at most "Cards per day" (Settings; default 30, about 10 minutes; 20 / 30 / 40 / 50 / 70 / no limit), counting cards already done today. Reviews come first, shortest gap first; then spot checks; new words only fill the room left, so after a holiday or a busy week new words pause until reviews are back under the limit. Reviews that don't fit wait for tomorrow; a "Keep going" lesson offers them (then waiting new words) once the day is done.
- **Daily session, 29 Dec:** Settings → Daily practice: time per day (5–45 min; 20 s a card, so 10 min = 30 cards), a mix (new words 0–50 %, spot checks 0–20 %, reviews the rest) with a live bar and split, and "Pause new words when reviews pile up" (on). The day's cards follow on their own: new words and spot checks at most their share, reviews their share plus any room the others leave, shortest gap first; when more reviews are due than their share and the switch is on, new words pause. No more lessons of N cards: one session a day ("3 of 30" over the whole day); close it any time and it picks up with what's left. Home shows today's cards, minutes, progress and Start / Continue. Once done, Keep going rounds of 10 (waiting reviews, then new words) and Practice stay. Exercises: up to 3 per 10 cards.
- **Word in context, 29 Dec:** tapping a word (in a text, a lesson sentence or the Home search) shows its general meanings ("de zin = sentence · sense · desire"). When the word is part of an expression in that sentence, an "In this sentence" box gives the expression and its meaning ("zin hebben om = feel like doing"); a plain word gets no box. The expression can be added to my lessons on its own, next to the word; an added word keeps the meanings shown as its gloss. Texts look the word up too (one AI call per tap, cached), on top of their glossary. The orange tint and its text now adapt to dark mode.
- **Next (N4–N7):** AI pictures, Strengthen missions, lessons that follow the weakest cluster (fading links bring words in sooner), recall hints.
- **N1 Links with strength (plan):** each added word gets 3–6 AI links to words I have, with a reason; words already seen are linked once in batches. Link states new / growing / solid / fading from the card scheduler. Shown as a list in the word sheet.
- **N2 My own links:** "Link it" on word cards and after No / Kinda: pick a known word (suggested), pick what connects them, tap one of three AI-drafted reasons or record a voice note. No typing. Own links start growing and come first in hints.
- **N3 Network in Progress:** 3D view (opens in 3D), saved positions. Every seen word is in it: green at the well-linked core, yellow fading, red floating loose until linked; unseen words join only when introduced.
- **N4 Picture anchors:** one AI picture per learning word: colour, symbolic and dreamlike (like Dixit cards), interpretable with a clear direction; one style prompt that describes the look without naming an artist.
- **N5 Lessons follow clusters:** the weakest cluster leads the day's lessons; words on fading links come up sooner; new words join where they attach; sentences and stories use the cluster together. Recalling linked words strengthens links; wrong taps make mix-up links.
- **N6 Strengthen missions:** tap-only link questions (why together, which belongs in the scene, tell apart) for fading, new and mix-up links; in Progress and up to two per lesson.
- **N7 Recall hints:** Hint lights the strongest path from a known word to the target instead of the meaning. Replaces the on-demand Word web.

### N8–N10 — Word field: the network by what a word does (31 Dec, branch `word-field`; before N4–N7)
The network linked words that are related, not what I can say with them ("lang" had six phrases and "groot", nothing to describe someone with, no verbs). Turn the focus into a word field around its contexts.
- **N8 Link colours by type ✅ (31 Dec):** links are coloured by what the other word does: blue Describe with it (close in meaning, opposite), amber Phrases with it (family, said together), green Actions with it (same scene), pink My links. Strength is the line's style (thick solid, thinner growing, dashed fading or new, dotted hairline not seen). A word's brightness shows how well I know it (bright = known, ring = learning, dim = fading, faint = not seen), so colour is left to the links; the Map keeps red / yellow / green. Focused words get a soft halo in their group's colour; a one-line legend of the groups shows above the card; paths from known words glow white under their own colour.
- **N8b Rescan ✅ (31 Dec):** the whole network rebuilt by what words do. Links are Describe with it (similar or opposite), Phrases with it and Actions with it; my own link gets one of those or "A memory of mine" (a separate pink group), and "mine" is a marker, not a group. Old stored kinds map over (close → similar, family / together → phrase, scene → action, moment → memory). Every word got labels: type, feeling (positive / neutral / negative), the scale an adjective sits on and its end (hoog: height, high end), meaning group. Words on the same scale are linked. About 400 field words outside the 600 core words joined (kort, hoog, laag, warm, koud, goedkoop, jong, de fiets…): unseen cards after the core list, grey in the network, into lessons only once rated ✕ or added. A word's own field always fits: links both words chose go first, then each word's picks best first (common words first), and other words add at most 12 links to it, so groot or hoog don't fill up with nouns. A link with a verb is an action. 14,145 links over 2,220 cards.
- **N9 Arrange by:** a picker that changes what pulls the words: Meaning (links, default), Opposites (each scale a line, poles at the ends), Positive ↔ negative (left to right by feeling, grouped by meaning group) and Word type; words a view doesn't cover fade; switching animates. No gravity slider for now.
- **N10 Word field:** on focus, the AI builds the word's contexts (chips: "Size: a person or thing" · "Time" for lang) and per context three labelled groups of up to 5: Describe with it, Phrases with it, Actions with it, including words not in my list (faint, tap to see and add). One call per word, stored. The ring is split into the three groups.
- **N11 Group glows in the overview:** no lines when zoomed out, a soft glow and name per meaning group. Replaces M2.

### R5 — Say it: recall key verbs and expressions by typing ✅ (2 Jan, branch `say-it`)
Recognising bijhouden isn't the same as finding it when I want to say "keep track". Three cards a day (Settings: off / 3 / 5) ask for a word I already recognise.
- **Card:** an English title ("To keep track") and a short everyday Dutch question that's naturally answered with the word ("Waar schrijf je je sportresultaten op?"). I type any answer. Only the word counts: typos, grammar and split verbs are fine ("ik moet het weer bijhoden" passes). The AI gives the corrected sentence and a one-line note about the word.
- **Miss:** "The word is bijhouden", an example with the word, then Try again (counts as helped) or Skip. "I can't think of it: show the word" works the same way.
- **Which words:** verbs, separable verbs and expressions from the core list that I know or have reviewed at least once. Any other word can join from its revealed card with "Practise saying it".
- **Own schedule:** a pass on my own spaces it out (3 days, then ×2.5, up to 180); help or a miss brings it back tomorrow. Each time is a new question. It doesn't change the word's recognition schedule.
- Cards are mixed into Today only (not practice or extra rounds). Undo works; the summary says how many I recalled on my own. Without a connection, a local check finds the word.

## Later
- Real-text check (was S4, parked 26 Dec: graded reading now covers the learning path). Paste a real text (news article, letter) → % familiar + add its unknown words; optionally pin 2–3 as benchmarks on Home. Kept as the proof that generated-text progress carries over to real Dutch.
- Grow the word list: extend the seed in steps of ~1,000 base words (toward ~3,000) and merge new words into an existing install without touching progress. Do it before the unchecked words run low.
- Audio auto-play and better voices (basic Dutch audio already shipped in S1).
- iOS Share Sheet: share an article from Safari, or text from any app, straight into the app.
- Import from a URL (fetch the article text automatically).
- Separate listening-recognition track.
- Fake words in the assessment.
- Active recall (English → Dutch).
