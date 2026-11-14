# Auctionator Effects

Search Auctionator's **Shopping** tab by tooltip text.

```
sword #magical spells
#healing #spirit
"Sword of Decay" #nature
```

- `#text` after the name keeps only items whose tooltip contains that text.
- Several `#` = all must match.
- Works with shopping lists and the advanced search fields (put `#` in the name).

Needs Auctionator (modern auction house). Doesn't touch the Blizzard Buy tab.

Tests: `lua5.1 tests/test_logic.lua`
