# Dutch Vocab

A personal iOS app (SwiftUI + SwiftData) for building Dutch vocabulary: check what you know,
daily lessons with spaced repetition, graded reading from your own words, and a map of your progress.
See `docs/PRODUCT_BRIEF.md` and `docs/BACKLOG.md`.

## Build
```sh
xcodegen generate
xcodebuild -scheme DutchVocab -destination 'platform=iOS Simulator,name=iPhone 17' build
```
AI features need your own OpenAI API key, entered in the app's Settings (stored in the Keychain).

## Data and credits
- **Word frequency** (`DutchVocab/Resources/wordfreq_nl.txt`): the 100,000 most frequent Dutch words from
  [wordfreq](https://github.com/rspeer/wordfreq) by Robyn Speer, which blends subtitles, Wikipedia, news, web
  text, Twitter and Reddit. Data licensed CC BY-SA 4.0; regenerate with `tools/make_wordfreq_table.py`.
- **Starter word list** (`data/sources/nl_50k.txt`, used to choose the 600 base words in `seed.json`):
  [FrequencyWords](https://github.com/hermitdave/FrequencyWords) by Hermit Dave, built from the
  OpenSubtitles 2018 corpus ([OPUS](https://opus.nlpl.eu/)). Content licensed CC BY-SA 4.0.
- Meanings, expressions and example sentences in `seed.json` were generated with OpenAI models.
