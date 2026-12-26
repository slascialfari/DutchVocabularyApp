"""Builds DutchVocab/Resources/wordfreq_nl.txt: the 100,000 most frequent Dutch words,
one per line, most frequent first (line number = rank).

Source: wordfreq (https://github.com/rspeer/wordfreq), "large" Dutch list, which blends
subtitles, Wikipedia, news, web text, Twitter and Reddit. Data licence: CC BY-SA 4.0.

    python3 -m venv /tmp/wf && /tmp/wf/bin/pip install wordfreq
    /tmp/wf/bin/python tools/make_wordfreq_table.py
"""
import pathlib
import wordfreq

words = wordfreq.top_n_list("nl", 100_000, wordlist="large")
out = pathlib.Path(__file__).resolve().parent.parent / "DutchVocab/Resources/wordfreq_nl.txt"
out.write_text("\n".join(words) + "\n", encoding="utf-8")
print(f"{len(words)} words -> {out}")
