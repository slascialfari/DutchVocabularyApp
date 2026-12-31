# Dutch Vocabulary Builder — Product Brief (v1)

## Problem
After 12 years in the Netherlands I still struggle to follow native Dutch. Testing with Easy Dutch content showed that **the bottleneck is vocabulary, not listening**: when I know the words I understand them, and slowing the audio doesn't help with unknown words.

## Vision
The app knows my Dutch vocabulary, finds what's missing, and keeps creating the right material to expand it.

## Decisions (v1)
| Topic | Decision |
|---|---|
| Audience | Just me. Personal app, no accounts, no App Store. |
| Platform | iOS, SwiftUI, local storage (SwiftData). iCloud sync later if needed. |
| AI | OpenAI, called directly from the app with my own API key stored in the Keychain. No backend. |
| Base language | English |
| Level | A2, with gaps. The assessment should skip what I already know. |
| Learning items | Words, expressions, separable verbs, particles and common word combinations (e.g. *ik heb er zin in*). |
| Vocabulary source | Frequency list (subtitle/spoken corpus) as the backbone, AI-generated expressions around each word, plus importing **any Dutch text** (Easy Dutch transcripts, news articles, family messages, letters) to fill gaps. |
| Topic priority | Family & partner's family; daily life & admin. |
| Session length | 5–10 minutes a day. Sessions must stay short. |
| Review type | Recognition first (Dutch, seen or heard → understood). Active recall later. Rating: "Did you know it?" No / Kinda / Got it (three answers kept on purpose: fast; a 0–5 scale was considered and dropped). |
| Placement | A 5-minute placement test (40 cards across frequency bands) replaces checking every card by hand; bands you know are marked as a claim and verified by spot checks. Rare words beyond the core list are added only when encountered (tap in a sentence, story or imported text). |
| Fading and spot checks | Nothing leaves the rotation. Every card fades with time, known and mastered ones too. "Know it" (✓ on the map) is a claim: the word gets a spot check 2–5 weeks later (10 per day by default, never-tested first). Got it keeps it known with a longer gap; Kinda or No sends it back to learning. Hard words (missed 2+ times, "sticky") are preferred as story targets. |
| Marking words | No separate Check tab (removed 28 Dec: never used). New words are marked straight from the Progress map's lists with ✕ / ? / ✓, which is quicker. The placement test was removed too (28 Dec); words it marked known keep their status. |
| Word network | Links have their own strength: words recalled together strengthen their link, a miss weakens it, unused links fade; a link is never stronger than its weaker word. My own links (Link it; the reason is optional: my own words, made into a Dutch phrase if I like, or an AI suggestion) start growing and come first. Exercise results stay until I tap Continue. Any word can join: core words are in it from the start (grey until seen); words from the frequency list or typed in are looked up, added to lessons and linked by AI (one call each). First look built 28 Dec (N0 + N3): a fixed network of the core words made once at build time, shown in 3D in Progress; grey words next to mine show and light up when rated. Planned: Words form one network of associations, as a brain builds it: links by sound, spelling, meaning, scene, use, contrast and my own reasons. Links get strength like cards (new, growing, solid, fading) and the goal is to make fading ones solid. Every seen word is in it, unseen words are not; it opens in 3D in Progress. Lessons lead with the weakest cluster, fading links bring their words in sooner, and I can tie a hard word to one I know without typing. Pictures: colour, symbolic and dreamlike, like Dixit cards. |
| Network colours | Link colour = what the other word does for this one: Describe with it (blue), Phrases with it (amber), Actions with it (green); my own links take one of those or are "A memory of mine" (pink). Whether I made a link is a marker, not a group. Strength is the line style. In the network a word's brightness, not its colour, shows how well I know it; the Map keeps red / yellow / green. |
| Word labels and field words | Every word in the network is labelled once at build time: type, feeling (positive / neutral / negative), scale and end for adjectives, meaning group; a focused word's faces can be sorted by them (Meaning, Opposites, Positive ↔ negative, Word type); the whole network always stays arranged by meaning. Basic words the fields need but the 600-word core lacks (kort, hoog, warm, de fiets) ship as unseen field words, about 400, and only reach lessons when I rate or add them. |
| Word field and group glows | A focused word's Field tab lists its contexts and, per context, words to describe with it, its phrases and its actions, from one AI call kept on the card; words not in my list are faint and add on tap. A focused word stands in a prism, one face per link group, turned by dragging; known words sit nearer, new ones further back. Zoomed out, meaning groups show as soft named glows instead of lines (this replaces the planned M2 meaning lens). |
| Daily load | One session a day, set by time (default 10 min = 30 cards) and a mix (default 20 % new words, 10 % spot checks, the rest reviews). Close it any time; reopened, it carries on. New words pause when reviews pile up (switch, on by default); reviews that don't fit wait for tomorrow, most fragile first, or an optional Keep going round. |
| Lesson sentences | Each review shows a fresh AI sentence that must make sense on its own, with no context: a concrete everyday scene where the item is really used. No forced topic per sentence; variety across the lesson instead. |
| Tapped words | Show the word's general meanings and, when it is part of an expression in that sentence, the expression and its meaning. Nothing more. Word and expression can each be added to my lessons. |
| Tricky words | Words missed 2+ times or "Kinda" twice in a row get tap-only practice exercises inside lessons (max 3 per lesson), matched to the word's type: word web for concrete nouns, personal scenarios for verbs, contrasts for adjectives, sentence completion for connectors, tone in a dialogue for modal particles, whole chunks for expressions. The AI decides the type when it first needs it. A wrong tap after Kinda counts as No. |
| Difficulty | Items, not the learner, get a CEFR level (A1–C1). New items adapt automatically to review results; a manual Easier / Auto / Harder setting overrides. No fixed "my level" setting, because knowledge is patchy. |
| Success metric | **Benchmark coverage %**: share of words and expressions I know in 2–3 pinned benchmark texts (e.g. an Easy Dutch episode, a news article), re-scored as I learn. Target zone: 95%+ (comfortable). Other imports live in a library, not on Home. |
| Reading | Graded reading is the main context practice: AI texts (story, dialogue, message, news) from my green and yellow words, at a level that grows with them (A2 → B1+), moving toward real-life formats. Meaning comes first: new words are allowed when the text needs them, and I can tap to add them. Importing real texts is parked (Later) as a check, not the learning path. |
| Frequency and levels | Frequency comes from wordfreq (a blend of subtitles, Wikipedia, news, web and social media; chosen over subtitles alone because the goal includes news and letters), bundled in the app. CEFR level, type and meaning group of words I add come from the AI lookup: no free official Dutch CEFR word list exists, so the level is the model's judgement. |
| Vocabulary target | **95% coverage of my benchmark texts**, not a word count. Measured on the subtitle corpus: the starter list (600 base words, 1,820 cards) covers ~80% of spoken Dutch; ~3,000–4,000 base words reach ~95%. So: finish the starter list, then grow it in steps of ~1,000 base words toward ~3,000, and fill personal gaps (baby, health, admin) from imported texts. |

## Not in v1
Video integration, active recall/speaking, streaks/XP, accounts, multiple users.

## Open questions
- Which frequency list (e.g. SUBTLEX-NL or an OpenSubtitles-based list): check licence and quality.
- Spaced repetition algorithm: SM-2 (simple) or FSRS (better).
- Built-in iOS Dutch voice vs OpenAI TTS for audio quality.
- Add made-up fake words to the know/don't-know check to catch over-claiming?
