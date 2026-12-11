# The CurseForge page

Project 1866292. Nothing syncs the page from here: the release workflow uploads
files and their changelog, and the rest is pasted into the project's settings by
hand. Keep it equal to this folder, and change this folder first.

| Setting               | Value                                                                    |
| --------------------- | ------------------------------------------------------------------------ |
| Name                  | Tradewinds                                                               |
| Summary               | Which trades pay on WoW: Forever: crafting profits, Blackwater against your auction house, what to sell from the bank, and what your auctions earned. |
| Logo                  | `logo.png` (512×512, drawn as `logo.svg`)                                |
| Main category         | Auction & Economy                                                        |
| Additional categories | Professions, Bags & Inventory, Tooltip                                   |
| Description           | `description.md`, with the Markdown editor                               |
| License               | MIT License                                                              |
| Allow comments        | On                                                                       |
| Experimental          | Off                                                                      |
| Source                | https://github.com/WolffM/hadoku-tradewinds                              |
| Issues                | https://github.com/WolffM/hadoku-tradewinds/issues                       |

The description is written to outlast releases, so that it is pasted once: it
says what Tradewinds is for and links to the guide, the changelog and the
install steps for the rest. No counts, versions, commands or features of one
release; a release's news goes in `CHANGELOG.md`, which the packager uploads with
the file. Change the description only when something it says stops being true.

It states what a CurseForge install gets: release-day prices until the updater
runs. Keep that up front, as most who install from
CurseForge will never run the updater. It must also keep the "Data by Umbral
Market" credit (their terms; see `THIRD-PARTY-NOTICES.md`).

Screenshots go on the project's Images tab and need the game: one of each tab,
an item tooltip, and the Buy Now warning.

To redraw the logo, edit `logo.svg` and render it:

```sh
chromium --headless=new --hide-scrollbars --window-size=512,512 \
  --screenshot=docs/curseforge/logo.png "file://$PWD/docs/curseforge/logo.svg"
```
