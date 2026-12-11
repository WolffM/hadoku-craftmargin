# Tradewinds

Tradewinds is an addon for World of Warcraft: Forever. It answers nine
questions a trader keeps asking the auction house. Which of my recipes make
money? Is this item cheaper in the other auction house? Is anything in my banks
worth listing today? What have my auctions earned me? Which cheap reagents of
dear goods could rise far? What does each Craftsman's Writ cost to fill? Which Waylaid Crate is cheapest to fill? Which gear is worth more
disenchanted? What should a twink buy? It opens with `/tw` and looks like one of the game's
own windows.

The first tab lists every recipe of a profession with what its reagents cost,
what the product sells for, the auction deposit, the profit and how fast it
sells. The second tab, Blackwater, puts your faction's auction house beside the
neutral one and shows what carrying an item across would earn. The third tab,
Holdings, lists what your characters keep in their banks and bags and marks
what is selling above its usual price. The fourth, History, keeps what you
listed, sold, bought and crafted, and sets each sale against what it cost you:
did buying reagents to craft, carrying goods from Blackwater, or waiting in the
bank pay off. The fifth, Speculation, lists cheap reagents that dear goods are
made from, with how far their price could rise and how much of them is used.
The sixth, Writs, sets each Craftsman's Writ beside the price of the item that
fills it, bought or crafted, and what that comes to for a thousand reputation.
The seventh, Crates, finds the cheapest fill of each Waylaid Crate and what it
comes to for each Merchant's Favor. The eighth, Disenchant, sets gear on the
auction house or in your banks beside what disenchanting it should give.
The ninth, Twink, finds the best gear and consumables for sale for a class held
at a level cap.

An addon cannot reach the web, so the prices come from a small updater that runs
beside the game. It asks [Umbral Market](https://umbralmarket.com/forever) for
each hourly auction scan and writes the answer where the addon reads it.

- [Features](features.md): the tabs, two of them optional, what each number means, the filters.
- [Contributing](contributing.md): running it, how the parts fit, the tests.
- [History](history.md): one day in a folder, then a repository.
- [Trivia](trivia.md)

## Trivia

The repository's first commit is the finished addon, already calling itself
version 2.0.0 ([history](history.md#one-day-in-a-folder-2026-12-08)).
