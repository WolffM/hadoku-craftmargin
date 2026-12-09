# History

The history starts on 2026-12-08 (`git log --reverse --format='%h %ad %s'
--date=short`). Two eras so far.

## One day in a folder (2026-12-08)

The addon was written in a day as an untracked folder beside other game
tooling, and arrived here whole. The first commit (`75c59a1`) is the finished
thing: the addon with both tabs, the updater, the tooling that reads recipe
sources, and the tests, 7,254 lines across 35 files. Its message says where it
came from.

That is why the first commit already carries a version of 2.0.0 in the addon's
table of contents file. The rebuilds that earned the number happened before
there was a history to record them in.

## From crafting to trading (2026-12-08 to 2026-12-09)

The same day, the addon grew past crafting. The Blackwater tab learned to
compare suffixed gear (`16dd1ca`), a Holdings tab put what the characters keep
in their banks against its usual price (`dcef7f1`), and a History tab kept what
was listed, sold and bought (`4b8ebcf`). Its Trades view (`4332141`) sets each
sale against what it cost, whether the goods were crafted, carried from
Blackwater or held in the bank. The first release, v2.1.0, followed.

By then only one of four tabs was about crafting, so the addon was renamed from
CraftMargin to Tradewinds, and the repository from hadoku-craftmargin to
hadoku-tradewinds. The slash command became `/tw`.

## Trivia

Nothing older than `75c59a1` exists anywhere. Whatever the addon looked like at
version 1 was never committed.
