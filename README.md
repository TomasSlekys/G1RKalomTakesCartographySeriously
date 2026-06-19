# Kalom Takes Cartography Seriously

This mod is a bug fix for the Chapter 2 Cor Kalom quest. When
`The Minecrawler Nest` starts, the mod gives the player
`ItWr_Map_OldMineSC` if it is missing. This is Cor Kalom's distinct Swamp Camp
variant of the Old Mine map, not the ordinary `ItWr_Map_OldMine`. The fix
avoids the base-game condition that can suppress the reward when the player
already owns another map of the Colony.

The mod also checks five seconds after a game loads and repairs an
existing save by checking if the quest was started or finished and the Old Mine map is absent.