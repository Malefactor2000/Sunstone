-- Sunstone: everything for your campsite, as guides for Forever describe it (Warcraft Tavern, wow-professions.com, Method, Gfinity and the
-- Warcraft Wiki, read November 2026; facts only, in our own words). Where the guides disagree it says so. Places 0-100 on the zone's map.
-- objects: prof, tier (1-3), item, name, skill, what it does, bp = blueprint item, from = { boss, dungeon }, mats = { item, count (0 = not known) }
-- (the crafting professions' own recipes are in Data.lua).
SunstoneCamp = {
objects = {
{"Alchemy",1,279956,"Mana Well",20,"Mana back over time"},
{"Alchemy",2,279970,"Fermenter",140,"A workbench for some Alchemy recipes",bp=273085,from={{"Rath'mael","Ruins of Lordaeron"}}},
{"Alchemy",3,279990,"Alchemy Laboratory",300,"A workbench for some Alchemy recipes",bp=273112,from={{"Ras Frostwhisper","Scholomance"}}},
{"Blacksmithing",1,279944,"Sharpening Wheel",20,"Strength"},
{"Blacksmithing",2,279988,"Anvil",140,"An anvil to work at",bp=273086,from={{"Gilnid","The Deadmines"}}},
{"Blacksmithing",3,279955,"Master Forge",300,"A forge for some Blacksmithing recipes",bp=273113,from={{"Golem Lord Argelmach","Blackrock Depths"}}},
{"Cooking",1,279981,"Basic Campfire Kit",1,"The campfire itself, with room for 3 objects (needs Flint and Tinder)"},
{"Cooking",2,279961,"Journeyman Campfire Kit",90,"A campfire with room for 5 objects",bp=273087,from={{"Lord Serpentis","Wailing Caverns"}}},
{"Cooking",2,279957,"Cookie's Feast",140,"Food with Stamina for everyone at the camp",bp=273102,from={{"Cookie","The Deadmines"}}},
{"Cooking",3,279974,"Expert Campfire Kit",200,"A campfire with room for 10 objects",bp=273101,from={{"Slavecrusher Grox","Krol'dok Stronghold"}},note="Guides say 220 to use it, and one hadn't found where the blueprint drops."},
{"Cooking",3,279982,"Iron Oven",300,"An oven for some Cooking recipes",bp=273115,from={{"Quartermaster Zigris","Lower Blackrock Spire"}}},
{"Enchanting",1,279976,"Enchanted Lute",20,"All stats and resistances"},
{"Enchanting",2,279985,"Arcane Salvager",140,"Better disenchanting",bp=273103,from={{"Rath'mael","Ruins of Lordaeron"},{"Shade of the Archmage","City of Dalaran"},{"Charlga Razorflank","Razorfen Kraul"}},note="Guides name different bosses."},
{"Enchanting",3,279987,"Arcane Forge",300,"A workbench for some Enchanting recipes",bp=273116,from={{"Nanaya","Shaper's Terrace"}}},
{"Engineering",1,279950,"Reagent Bot",20,"A vendor: class reagents, seeds, crafting supplies"},
{"Engineering",2,279949,"Repair Bot",140,"Repairs for everyone at the camp",bp=273092,from={{"Sneed","The Deadmines"}}},
{"Engineering",3,279989,"Anarchist's Workbench",300,"A workbench for some Engineering recipes",bp=273117,from={{"Ezra Grimm","Stratholme: Living"}}},
{"First Aid",1,279968,"First Aid Kit",20,"Stamina"},
{"First Aid",2,279940,"Toxin Study",140,"Better healing potions and anti-venoms",bp=273105,from={{"Commander Springvale","Shadowfang Keep"}}},
{"First Aid",3,279951,"Plague Doctor's Laboratory",300,"Better healing potions and poultices",bp=273118,from={{"Doctor Theolen Krastinov","Scholomance"}}},
{"Fishing",1,279967,"Fish Bowl",20,"All stats, 8% more",mats={6291,1,3371,1}},
{"Fishing",2,279965,"Fishing Rack",140,"Uncommon fish for an hour, and lures",bp=273141,from={{"Gelihast","Blackfathom Deeps"}},mats={4470,2,8925,1,8365,2},note="One guide adds: or fished up from pools."},
{"Fishing",3,279966,"Fishing Hut",300,"Rare fish for an hour, and lures",bp=273119,from={{"Jammal'an the Prophet","The Temple of Atal'Hakkar"}},mats={4470,5,14048,2,273295,1}},
{"Herbalism",1,279962,"Incense Candle",20,"Intellect",mats={2447,0,765,0}},
{"Herbalism",2,279964,"Greenhouse",140,"Grows herbs from seeds you plant",bp=273106,from={{"Shadetooth","Excavation Site: Wetlands"}},mats={4470,2,8836,0,8831,0}},
{"Herbalism",3,279947,"Seed Hybridizer",300,"Multiplies seeds, or crosses them",bp=273120,from={{"Tendris Warpwood","Dire Maul: West"}},mats={13465,4,8925,1,14047,2}},
{"Leatherworking",1,279978,"Camp Tent",20,"Rested experience worth 5% of a level, once an hour"},
{"Leatherworking",2,279941,"Tanning Rack",125,"A workbench for some Leatherworking recipes",bp=273096,from={{"Razorclaw the Butcher","Shadowfang Keep"}}},
{"Leatherworking",3,279945,"Sewing Machine",300,"A workbench for some Leatherworking recipes",bp=273121,from={{"Vectus","Scholomance"}}},
{"Mining",1,279960,"Lodestone",20,"Melee attack power",mats={2835,0,2840,0}},
{"Mining",2,279948,"Rock Garden",140,"Grows a common ore vein now and then, and gives the Lodestone's attack power",bp=273097,from={{"Relic Guardian","Excavation Site: Wetlands"}},mats={2838,2,2772,1,2842,1}},
{"Mining",3,279952,"Molten Foundry",300,"A foundry for smelting heavy thorium",bp=273122,from={{"Ambassador Flamelash","Blackrock Depths"}},mats={12359,5,12365,2,6037,1}},
{"Skinning",1,279979,"Camp Chair",20,"2% more critical strikes",mats={2318,3,4470,2}},
{"Skinning",2,279969,"Field Guide",140,"A book that teaches anyone at the camp to track beasts",bp=273098,from={{"Lady Anacondra","Wailing Caverns"}},mats={2319,3,5784,2,2321,1}},
{"Skinning",3,279938,"Trapper's Workbench",300,"A workbench with a trap",bp=273109,from={{"Houndmaster Loksey","Scarlet Monastery: Library"},{"The Beast","Upper Blackrock Spire"}},mats={4470,2,4234,4,3575,1},note="Guides name two bosses."},
{"Tailoring",1,279972,"Faction Banner",20,"Spirit",alt=279973},
{"Tailoring",2,279943,"Spinning Wheel",140,"A workbench for some Tailoring recipes",bp=273099,from={{"Unstable Sentinel","City of Dalaran"}}},
{"Tailoring",3,279959,"Loom",300,"A workbench for some Tailoring recipes",bp=273124,from={{"Baroness Anastari","Stratholme: Undead"}}},
},
-- Camping 101, one per profession: where it's handed in: { side ("" = both), map, x, y, who }
learn = {
["Skinning"]={{"A",1455,39.6,32.6,"Balthus Stoneflayer"},{"A",1438,42,50,"Radnaal Maneweaver"},{"A",1429,46.2,62.2,"Helene Peltskinner"},{"H",1454,63.2,45.2,"Thuwd"},{"H",1420,65.6,60,"Rand Rhobart"},{"H",1412,45,61.4,"Yonn Deepcut"},{"",2521,43.2,43.4,"Mendalass Tattermend"}},
["Fishing"]={{"A",1426,35.4,40.2,"Paxton Ganter"},{"A",1457,47.4,56.6,"Astaia"},{"A",1429,47.6,62.2,"Lee Brown"},{"H",1411,63.2,45.2,"Lau'Tiki"},{"H",1420,67.2,51,"Clyde Kellen"},{"H",1412,44.6,60.6,"Uthan Stillwater"},{"",2521,45,48.4,"Fenn Fairweather"}},
["First Aid"]={{"A",1426,47.2,52.6,"Thamner Pol"},{"A",1438,55.2,56.8,"Byancie"},{"A",1429,43.4,65.6,"Michelle Belle"},{"H",1411,54,42,"Rawrk"},{"H",1420,61.8,52.8,"Nurse Neela"},{"H",1412,46,63.8,"Vira Younghoof"},{"",2521,43,46.2,"Naleeia Tattermend"}},
["Herbalism"]={{"A",1455,55.8,59.6,"Reyna Stonebranch"},{"A",1438,57.6,60.6,"Malorne Bladeleaf"},{"A",1429,39.8,48.4,"Herbalist Pomeroy"},{"H",1454,55.6,39.6,"Jandi"},{"H",1420,59.8,52.1,"Faruza"},{"H",1456,49.8,39.8,"Komin Winterhoof"}},
},
-- the quests that open camping, and the sleeping bag's chain (the last quest of each; QuestFind.lua works out the rest)
outdoors = {95998,96101,96604,96605,96606,96607,96608},
bag = {item=211527,last=79976,what="Lie in it while you rest: 1% more experience a minute, up to 3%, for two hours. An hour before you can use it again. It adds to the camp's own buffs."},
-- a word on how, for quests that need it
tips = {
[79007]="The burned scouting tower just south of Camp Taurajo: click the remains. The note sends you across the sea to the Alexston Farmstead in Westfall. Horde's way there: the zeppelin from Orgrimmar to Grom'gol, then straight from the zeppelin tower into the sea and swim north to Westfall, no need to cross Stranglethorn. Stay well off the shore: crocolisks there still reach you. Where you pass between two islands, keep to the right; the enemies by the dungeon on the left will catch you (a player's route, done more than once).",
[79008]="Wreckage at the Alexston Farmstead: click the remains. The note sends you to the southern Barrens. Alliance's way there: by road to Booty Bay, then the boat to Ratchet.",
[79192]="Click the plank nailed up beside the second remains.",
[79980]="The litter lies in a camp in the hills past Sun Rock Retreat; the mound of dirt is a short way further up from it.",
[79974]="The figurine is on a ledge on the face of Stonewrought Dam: from the top, jump down by the waterfall onto it. Dam guards around level 30 stand near, hostile if you're Horde. One hitting you can flag you for PvP even on a Normal realm, so Alliance players can attack you for the next few minutes (players report it; it happened to one at this dam). The graveyard at Thelsamar is safe for Horde to come back at, a player says. Coming by Riverglades? Stay off the road to Rog'mar: a camp of raiders far above your level lines it, and the graveyard there only lets you out that way (a player's find).",
[79975]="From the Hillsbrad side follow Thoradin's Wall to a gap with a broken small cart. Two jumps have to be just right: from the cart up onto the wall, then up the wall to the walkway where the bag is. It can take a few tries.",
[79976]="Click the rolled-up satchel next to the bag.",
[96260]="The silk is on the Gloomrise spiders (levels 27-29) north of Skywatcher Plateau, about 34, 12. Worth it for the reward: you choose a Spidersilk Sack or a Spidersilk Pouch, and players report one of them is a 10-slot reagent bag (the window shows which). A Crystal Thread Cloak comes with it.",
[93197]="Innkeeper Vizzie is in Everlook, Winterspring, about 61.4, 38.8. Vizzie's next quest, killing yetis, pays an 18-slot bag and a trinket that makes you run and swim faster.",
-- The Fate of a Loved One, Zephras Isle (a player's own find, 6 December 2026)
[6981]="Ask Sputtervalve in Ratchet, about 63.0, 37.2, about the shard first. Falla Sagewind won't take it until you have.",
[94897]="The heirloom is in the hand of Resaan Nimbuswalker's dead body, about 57.1, 29.4 in the Ruins of Ban'aethal: loot him. The Abandoned Belongings box right beside him doesn't have it. Back to Ealaane Nimbuswalker, about 66.0, 74.3.",
-- Vindael's three quests, Shen'dralas (the whole chain is in GuideData, Forever's systems)
[93450]="Hardcore: leave this one, you have to die for it. Pick the unfinished sword up off Vindael's anvil. With it in your bags, let a creature kill you and release your spirit: the sword turns into the Phantasmal Blade. Come back to life and take it to Vindael.",
[93546]="You don't need Mining: Vindael lends you a pickaxe. A guide found the see-through Spectral Iron Deposits at 55.0, 77.8 (below the ledge east of the temple) and, to the west, 29.4, 82.6; 28.6, 68.1; 31.3, 62.6 and 30.0, 54.0. One can give more than one ore.",
[96060]="Bears, prowlers and blind screechers count. Fight each until it's nearly dead (a video says 20% health or less), then use the Phantasmal Blade from your bags for the killing blow. You choose one of three weapons: a one-hand sword, a dagger or a two-hand sword.",
-- the Dawn Waker secret's first quests (the whole chain is in GuideData, Forever's systems)
[93161]="Use the Night Watchman's Torch (from An Unfortunate End, Duskwood) at the hilt while Altairus is away from it. Wear the Ancient Heirloom ring. Keep the hilt: the Dawn Waker secret needs it to the end. Every step is in the Guide tab, Forever's systems.",
[97029]="Ealaane needs an Ancient Skyborne Blade (level 8). It can be at 48.9, 72.7; 47.6, 71.9; 50.5, 44.4; 59.9, 82.2 or 66.3, 43.2. Keep Eluvi'ana and the ring: the Dawn Waker secret needs both to the end. Every step is in the Guide tab, Forever's systems.",
-- the Red Bag chain (16-slot bag; Season of Discovery's warrior Shockwave quests, open to every class on Forever), from Wowhead's guide
[84135]="Click the Half-Buried Mech on the south coast of Tanaris, about 59.2, 91.5, twice: once to take the quest, once to finish it. You get a Guided Buoyancy Accelerant.",
[84137]="Look out to sea for a lighthouse, drink the Guided Buoyancy Accelerant and swim toward it. Where the fatigue zone starts a small island comes into view: swim straight at it. Sebastian Jurgens is there.",
[84138]="Nami is in Everlook, Winterspring, about 61.2, 37.0.",
[84146]="In the Burning Steppes, walk up the mountain at about 59, 29 to the remote camp to the north, about 53.0, 24.8: the Red Bag is there.",
[84211]="Blackrock Bootleggers and Sulfuron Smugglers (level 59) carry the Vertically Composited Patch Hampler and the Brass-fitted Flam-Tamp Flange. Some parts also lie on the ground.",
[84212]="Back to Sebastian Jurgens on the island off Tanaris.",
[84213]="Follow Sebastian down to the teleporter (it puts you in Westfall or Tirisfal Glades), talk to him again and press the button: Harvest Golem V000-A is an elite with over 200,000 health. Bring a healer and a damage dealer or two. Interrupt its casts, then kite it until its armor stacks fall off, then save your defensive cooldowns for the last part. Loot the Mech Arm on the ground for the rewards.",
},
-- the only camp decoration guides know: steps { text, about, map, x, y }. Two guides agree on the places and the order; the
-- extra tips (statue places, red statues, the mail, the Spirit buff) are from Killaks' video guide of 30 Nov 2026 (CC BY).
banner = {item=278030,name="Scarlet Banner",what="A banner for your camp. Meant to give a Spirit buff, but players report it doesn't work yet, so for now it's for looks, and it takes one of the five places around a fire. Any profession, no quest to pick up.",
steps={
{"Arathi Echo","From a grave behind the barn at Go'shek Farm, on its east side.",1417,62.2,54.5},
{"Theramore Echo","From a grave in the graveyard across the bridge from Theramore Isle.",1445,63.7,42.4},
{"Swamp Echo","By a tree at Splinterspear Junction, near the way to Deadwind Pass.",1435,16.8,53.6},
{"Graveyard Echo","Inside Scarlet Monastery, Graveyard wing, in the outdoor graveyard. One guide says the back corner beside the southern mausoleum; another says a fenced plot about halfway along, on your left as you face the last boss, and harder to spot than the others."},
{"Four statues in the Library wing's hallway","Past Houndmaster Loksey's room. As you come in, the priest faces you and the warrior is on your right; turn left and the mage is the second statue on the right, and the paladin stands alone at the far end. One echo at each, in this order: Blake Godwyn (warrior) the Swamp Echo, Primwell Skye (mage) the Arathi Echo, Janet Kaitway (paladin) the Theramore Echo, Brother Paxwell (priest) the Graveyard Echo. In the wrong order the statues turn red: leave, reset the dungeon and try again. In the right order a glowing banner appears in the middle of the room. In a group, if someone else loots it first, check your mail before resetting: players report getting it there."}},
note="From two guides. Get the echoes in any order: only the statues' order matters. The graves are easy to miss: hover each one until one can be clicked. Level 35 or a group for the Scarlet Monastery parts."},
rules = {
{"How a camp works","Put down a campfire anywhere outdoors, then camp objects around it. Sit (/sit) for a minute and you get its buffs; other players' objects count too, and yours help them."},
{"One each","A character can put down one object, again after an hour. Guides differ on how long a fire burns: ten minutes or an hour."},
{"What you need first","The Adventurer, then The Great Outdoors (from level 4, in your starting zone). After those, the same people give a Camping 101 for each of your professions: reach skill 20 and hand it in for that profession's first object."},
{"Buffs","A little weaker than the classes' own, and they don't add to them."},
{"Legacy talents that help","Field Guide (objects ready sooner), Permanence (camp buffs last longer), Reagent Economy (first-tier objects cost no reagents)."},
},
}
