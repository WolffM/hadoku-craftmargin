# Trivia

- The first commit already calls itself version 2.0.0. The addon was built and
  rebuilt in an untracked folder before it had a repository, so the version
  number is older than the history (`75c59a1`).
- The game client has no table of creature names. To name the vendor that sells
  a recipe, the addon asks the game for that creature's tooltip by its id, reads
  the first line, and remembers the answer for next time (`75c59a1`).
- The tests build Lua 5.1.5 from source, against a pinned checksum, the first
  time they run. That is the Lua the game runs, and a newer one would accept
  code the game rejects (`75c59a1`).
- The AllTheThings database the recipe sources come from is a program, not a
  data file. The extractor runs it in a stand-in environment where every unknown
  ALL_CAPS global reads as its own name (`75c59a1`).
- The whole repository arrived in one commit of 7,254 lines across 35 files
  (`75c59a1`).
