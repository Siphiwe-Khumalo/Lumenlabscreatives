# Pingo Daily

*Interesting things happen everywhere. Let's talk about them.*

Pingo Daily is Pingo's always-on publication layer: smart, local, curious posts that are worth following even if you never download the app. It's a community publication, **not a newsroom**. We explain, we ask, we share; we don't break news.

## What's here

| Folder | What |
|---|---|
| `Posts/` | 21 launch posts in 48 images (1080×1920): 6 carousels and 15 singles. Upload the slides in order. |
| `Captions/Pingo_Daily_Captions_and_Sources.md` | Caption, hashtags and **sources** for every post |
| `Preview/` | Contact sheet, and the 10 series side by side |

## The 10 series

| Series | Colour / signature | Job | Formats |
|---|---|---|---|
| Pingo Explains | Pingo blue, numbered step cards | Break down how something works, step by step | Carousel, factor grid |
| Mzansi Unpacked | Teal, SA-flag edge stripe | Local systems, culture and history | Carousel, timeline |
| The Daily Question | Sun yellow, giant ghost "?" | Real discussion, not bait | Question with options or chips |
| Did You Know? | Cream, serif editorial type | One surprising, verified fact | Fact card, language grid |
| Money Matters | Mint, ledger lines | Personal finance and the economy | Carousel, bar chart |
| Tech Radar | Midnight, radar rings | Tech, AI, security and myths | List, flow diagram, myth vs fact |
| Beyond Borders | Sky, map grid | The world, and what it means for SA | Carousel, fact card |
| Unpopular Opinion | Coral, giant quote mark | Clearly labelled opinion, agree or disagree | Opinion card |
| How Things Work | Blueprint grid | Physics and engineering of everyday things | Carousel, flow diagram |
| The Bigger Picture | Black and gold editorial | Long-range trends | Carousel with data |

Every post shares the **pingo daily** masthead, a series badge and the signoff line, so people recognise them in a split second.

## Suggested rhythm (1 a day)

| Mon | Tue | Wed | Thu | Fri | Sat | Sun |
|---|---|---|---|---|---|---|
| Pingo Explains / How Things Work | Money Matters | Mzansi Unpacked | Tech Radar | Daily Question / Unpopular Opinion | Did You Know? | Beyond Borders / Bigger Picture |

## House rules (from the brief)

1. **Every fact has a source.** Record it in `content.py` → `sources`. If a fact can't be checked, it isn't posted.
2. **Date anything that can change:** rates, targets, rankings, conflicts. Example: "(This explainer covers 2023–2024 events.)"
3. **Opinion is labelled.** Unpopular Opinion always says "Opinion · not fact".
4. **No invented stats, quotes or news.** Calculations are labelled "Pingo calculation" and show the maths.
5. **Money posts say "education, not financial advice".**
6. **No sensational headlines.** Curious beats clickbait.
7. **Most posts aren't ads.** Pingo is in the masthead; that's enough.

## Add a new post

1. Add a dict to `_source/content.py`. Pick a series and slide types: cover, step, takeaway, stat, fact, grid12, bars, list, flow, question, opinion, timeline, factors, myth.
2. Run: `cd _source && python3 build.py && NODE_PATH=$(npm root -g) node render.cjs && python3 deliverables.py`
