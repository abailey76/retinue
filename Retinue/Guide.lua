-- Guide: how to raise each reputation. The game doesn't tell addons this, so three things are put
-- together: short notes written by hand, what has raised it for you so far, and today's world
-- quests. Only the last one asks the game anything, and only while a faction is open on the page.
--
-- The notes were checked against public guides for patch 12.1.7. Keep each line under 95 letters:
-- rows don't wrap.
local _, ns = ...

local RENOWN = "World quests and one-time quests in the zone also count"
local NORTHREND = "Quests in Northrend, then its tabard in Northrend dungeons"
local COVENANT = "Story, world quests and rares in its zone"

local NOTES = {
	-- Midnight
	[2710] = { "Weekly: Saltheril's Soiree in Eversong Woods (Fortify the Runestones)", "Rares in Eversong Woods, once a week each", RENOWN },
	[2711] = { "Choose the Magisters at Saltheril's Soiree, then do their weekly quests" },
	[2712] = { "Choose the Blood Knights at Saltheril's Soiree, then do their weekly quests" },
	[2713] = { "Choose the Farstriders at Saltheril's Soiree, then do their weekly quests" },
	[2714] = { "Choose the Shades of the Row at Saltheril's Soiree, then do their weekly quests" },
	[2696] = { "Weekly: Abundant Offerings, from the Abundance event", "Rares in Zul'Aman, once a week each", RENOWN },
	[2704] = { "Weekly: Lost Legends, from Legends of the Haranir in Harandar", "Rares in Harandar, once a week each", RENOWN },
	[2699] = { "Weekly: Stand Your Ground, from the Stormarion Assault in Voidstorm", "Rares in Voidstorm, once a week each", RENOWN },
	[2744] = { "Run Delves with Valeera as your companion", "After her level 15, only Bountiful Delves count" },
	[2770] = { "Quests and world quests in Slayer's Rise, north of Voidstorm", "Turn in 50 Void-Tainted Remains at a time to Deminos Darktrance" },
	[2772] = { "Quests, rares and Cursed Surges on the Coiled Isle", "The Vaults of Atal'Utek", "World quests and Special Assignments there" },
	[2773] = { "Finish the Tokka's Crew story on the Coiled Isle to open up more sources", "Daily quests on the islet west of Tokka's Landing" },
	[2792] = { "Ritual Sites scenarios in Eversong Woods and Zul'Aman: the purple runes on the map", "Their quests start at the Bazaar in Silvermoon City" },
	[2838] = { "Can't be raised any more: the Aqir Invasions ended in patch 12.1.7", "Estelia Archtender in Silvermoon City still sells the rewards, with no standing needed" },
	-- The War Within
	[2590] = { "Weekly: The Theater Troupe on the Isle of Dorn", "Rares on the Isle of Dorn", RENOWN },
	[2594] = { "Weekly: Awakening the Machine in the Ringing Deeps", "Rares in the Ringing Deeps", RENOWN },
	[2570] = { "Weekly quests in Hallowfall, such as Spreading the Light", "Rares in Hallowfall", RENOWN },
	[2600] = { "Raised through the Weaver, the General and the Vizier: make a pact with one each week", "Quests, rares and rumors in Azj-Kahet" },
	[2601] = { "Make your weekly pact with the Weaver in Azj-Kahet, then do quests, rares and rumors" },
	[2605] = { "Make your weekly pact with the General in Azj-Kahet, then do quests, rares and rumors" },
	[2607] = { "Make your weekly pact with the Vizier in Azj-Kahet, then do quests, rares and rumors" },
	[2640] = { "Run Delves with Brann as your companion", "After his level 15, only Bountiful Delves count" },
	[2653] = { "World quests and weekly quests in Undermine", "Choose a cartel each week with Kaydee Racketring" },
	[2671] = { "Choose the Venture Company with Kaydee Racketring in Undermine, then do jobs there" },
	[2673] = { "Choose the Bilgewater Cartel with Kaydee Racketring in Undermine, then do jobs there" },
	[2675] = { "Choose the Blackwater Cartel with Kaydee Racketring in Undermine, then do jobs there" },
	[2677] = { "Choose the Steamwheedle Cartel with Kaydee Racketring in Undermine, then do jobs there" },
	[2669] = { "Collect Market Research in Undermine and trade it to Sitch Lowdown", "Opens up after the Undermine campaign" },
	[2685] = { "Kill enemies in the Liberation of Undermine raid, up to a weekly limit" },
	[2688] = { "Nightfall in Hallowfall: the scenario, its quests and rares" },
	[2658] = { "Daily and weekly quests in K'aresh, at the Oasis and in Tazavesh", "Rares and world quests in K'aresh" },
	[2736] = { "Kill enemies in the Manaforge Omega raid" },
	-- Dragonflight
	[2507] = { "Quests, world quests and rares in the Waking Shores", "Expedition flags on the highest peaks, once each" },
	[2503] = { "Grand Hunts and Aylaag camp quests in the Ohn'ahran Plains", "Quests, world quests and rares there" },
	[2511] = { "The Community Feast in Iskaara, in the Azure Span", "Fishing quests, world quests and rares there" },
	[2510] = { "Weekly quests in Valdrakken, such as Aiding the Accord", "Dungeon quests and world quests" },
	[2517] = { "Obsidian Citadel in the Waking Shores: turn in Restored Obsidian Keys to Wrathion", "A key goes to him or to Sabellian, not both" },
	[2518] = { "Obsidian Citadel in the Waking Shores: turn in Restored Obsidian Keys to Sabellian", "A key goes to him or to Wrathion, not both" },
	[2544] = { "Weekly profession quests in Valdrakken" },
	[2550] = { "Kill enemies at the Cobalt Assembly in the Azure Span and use the arcana they drop" },
	[2564] = { "Weekly quest, rares and events in Zaralek Cavern", "Digs with Myrrit in Loamm" },
	[2574] = { "The Superbloom and planting Dreamseeds in the Emerald Dream", "Quests, world quests and rares there" },
	-- Shadowlands
	[2407] = { COVENANT .. " (Bastion)" },
	[2410] = { COVENANT .. " (Maldraxxus)" },
	[2465] = { COVENANT .. " (Ardenweald)" },
	[2413] = { COVENANT .. " (Revendreth)" },
	[2432] = { "Daily quests, rares and Hunts in the Maw" },
	[2439] = { "Kill enemies around the Halls of Atonement in Revendreth", "Use sinstones to face the inquisitors there" },
	[2464] = { "Night Fae only: send anima to Tirna Vaal, Hibernal Hollow or Glitterfall Basin" },
	[2470] = { "Daily quests and rares in Korthia", "Assaults in the Maw" },
	[2472] = { "Find relics and research in Korthia", "Turn in Cataloged Research to Archivist Roh-Suir there" },
	[2478] = { "Daily quests, world quests and rares in Zereth Mortis" },
	-- Battle for Azeroth
	[2103] = { "Story and world quests in Zuldazar" },
	[2156] = { "Story and world quests in Nazmir" },
	[2158] = { "Story and world quests in Vol'dun" },
	[2157] = { "World quests and the war campaign in Kul Tiras" },
	[2159] = { "World quests and the war campaign in Zandalar (Alliance)" },
	[2160] = { "Story and world quests in Tiragarde Sound (Alliance)" },
	[2161] = { "Story and world quests in Drustvar (Alliance)" },
	[2162] = { "Story and world quests in Stormsong Valley (Alliance)" },
	[2163] = { "Tortollan world quests all over Zandalar and Kul Tiras" },
	[2164] = { "World quests for the Champions of Azeroth in Zandalar and Kul Tiras" },
	[2373] = { "Daily quests and world quests in Nazjatar (Horde)" },
	[2400] = { "Daily quests and world quests in Nazjatar (Alliance)" },
	[2391] = { "Daily quests and rares on Mechagon Island" },
	[2415] = { "Daily quests and assaults in the Vale of Eternal Blossoms" },
	[2417] = { "Daily quests and assaults in Uldum" },
	-- Legion
	[1900] = { "Story, then world quests in Azsuna" },
	[1883] = { "Story, then world quests in Val'sharah" },
	[1828] = { "Story, then world quests in Highmountain" },
	[1948] = { "Story, then world quests in Stormheim" },
	[1859] = { "Story, then world quests in Suramar" },
	[1894] = { "Warden world quests in every zone of the Broken Isles" },
	[2045] = { "Quests, world quests and elites on the Broken Shore" },
	[2165] = { "Quests, world quests and elites on Argus" },
	[2170] = { "Quests, world quests and elites on Argus" },
	[2135] = { "Repeat the Deaths of Chromie scenario" },
	[1975] = { "Fish up Drowned Mana around Margoss's island, under Dalaran, and give it to him" },
	-- Warlords of Draenor
	[1445] = { "Quests in Frostfire Ridge, then kill enemies from its camps" },
	[1731] = { "Quests in Shadowmoon Valley, then kill enemies from its camps (Alliance)" },
	[1515] = { "Quests in Spires of Arak, then kill enemies around Skettis" },
	[1708] = { "Kill enemies in Gorgrond: Everbloom Wilds and the Pit" },
	[1710] = { "Kill enemies in Talador" },
	[1711] = { "Kill enemies in Nagrand and turn in what they drop" },
	[1848] = { "Daily quests in Tanaan Jungle (Horde)" },
	[1847] = { "Daily quests in Tanaan Jungle (Alliance)" },
	[1849] = { "Daily quest in Tanaan Jungle, and Apexis finds there" },
	[1850] = { "Kill saberon in Fang'rila, Tanaan Jungle" },
	[1736] = { "Unlock Tormmok through his quest, then fight in Draenor with him as your bodyguard" },
	[1737] = { "Unlock Ishaal through his quest, then fight in Draenor with him as your bodyguard" },
	[1739] = { "Unlock Vivianne through her quest, then fight in Draenor with her as your bodyguard" },
	[1740] = { "Unlock Aeda through her quest, then fight in Draenor with her as your bodyguard" },
	[1741] = { "Unlock Leorajh through his quest, then fight in Draenor with him as your bodyguard" },
	-- Mists of Pandaria
	[1228] = { "Quests in the Jade Forest (Horde)" },
	[1242] = { "Quests in the Jade Forest (Alliance)" },
	[1269] = { "Daily quests in the Vale of Eternal Blossoms" },
	[1270] = { "Daily quests at the Shado-Pan Garrison in Townlong Steppes" },
	[1271] = { "Daily quests at the Arboretum in the Jade Forest", "Onyx Eggs on Windward Isle" },
	[1272] = { "Daily quests and your farm in Halfhill, Valley of the Four Winds" },
	[1302] = { "Daily quests at Anglers Wharf in Krasarang Wilds" },
	[1337] = { "Daily quests at Klaxxi'vess in the Dread Wastes" },
	[1341] = { "Daily quests at the four temples, from Sage Lotusbloom or Sage Whiteheart" },
	[1345] = { "Read the lore scrolls all over Pandaria, then go to the Seat of Knowledge" },
	[1358] = { "Turn in rare Pandaria fish to Nat Pagle" },
	[1359] = { "Kill the world bosses on the Timeless Isle", "His legendary quest line can't be started any more" },
	[1375] = { "Daily quests in Krasarang Wilds (Horde)" },
	[1376] = { "Daily quests in Krasarang Wilds (Alliance)" },
	[1387] = { "Daily quests on the Isle of Thunder (Alliance)" },
	[1388] = { "Daily quests on the Isle of Thunder (Horde)" },
	[1435] = { "Kill enemies in the Throne of Thunder raid" },
	[1492] = { "Kill the elites in Ordon Sanctuary on the Timeless Isle" },
	-- Cataclysm
	[1135] = { "Quests in Vashj'ir, then its tabard in Cataclysm dungeons" },
	[1158] = { "Quests in Mount Hyjal and the Molten Front, then its tabard in Cataclysm dungeons" },
	[1171] = { "Quests in Deepholm, then daily quests at Therazane's Throne", "Its tabard in Cataclysm dungeons" },
	[1172] = { "Quests in Twilight Highlands, then its tabard in Cataclysm dungeons (Horde)" },
	[1174] = { "Quests in Twilight Highlands, then its tabard in Cataclysm dungeons (Alliance)" },
	[1173] = { "Quests in Uldum, then its tabard in Cataclysm dungeons" },
	[1177] = { "Daily quests on Tol Barad (Alliance)" },
	[1178] = { "Daily quests on Tol Barad (Horde)" },
	[1204] = { "Kill enemies in the Firelands raid" },
	-- Wrath of the Lich King
	[1037] = { "Quests in Northrend, or its dungeons with no tabard on (Alliance)" },
	[1052] = { "Quests in Northrend, or its dungeons with no tabard on (Horde)" },
	[1064] = { "Daily quests at Camp Tunka'lo in the Storm Peaks" },
	[1126] = { "Daily quests at Frosthold in the Storm Peaks" },
	[1085] = { "Daily quests in Grizzly Hills and Icecrown (Horde)" },
	[1068] = { "Daily quests in Grizzly Hills and Icecrown (Alliance)" },
	[1067] = { "Quests in Howling Fjord", "Northrend dungeons with no tabard, once the other Horde groups there are exalted" },
	[1050] = { "Quests in Borean Tundra", "Northrend dungeons with no tabard, once the other Alliance groups there are exalted" },
	[1094] = { "Daily quests at the Argent Tournament in Icecrown (Alliance)" },
	[1124] = { "Daily quests at the Argent Tournament in Icecrown (Horde)" },
	[1073] = { "Daily quests at the three Kalu'ak camps: Kaskala, Moa'ki Harbor and Kamagua" },
	[1090] = { NORTHREND, "Daily quests in Dalaran" },
	[1091] = { NORTHREND, "Daily quests in Dragonblight" },
	[1098] = { NORTHREND, "Daily quests in Icecrown" },
	[1106] = { NORTHREND, "Daily quests in Icecrown" },
	[1119] = { "Daily quests at Dun Niffelem in the Storm Peaks", "You first have to finish the story there" },
	[1156] = { "Kill enemies in the Icecrown Citadel raid" },
	-- The Burning Crusade
	[922] = { "Quests in the old Ghostlands" },
	[932] = { "Repeatable turn-ins in Shattrath City, such as Marks of Sargeras", "Raising it lowers the Scryers" },
	[934] = { "Repeatable turn-ins in Shattrath City, such as Sunfury Signets", "Raising it lowers the Aldor" },
	[933] = { "The Mana-Tombs dungeon", "Turn-ins in Nagrand and Netherstorm" },
	[935] = { "Tempest Keep dungeons: the Mechanar, the Botanica and the Arcatraz" },
	[941] = { "Kill ogres in Nagrand, and turn in their Obsidian Warbeads (Horde)" },
	[978] = { "Kill ogres in Nagrand, and turn in their Obsidian Warbeads (Alliance)" },
	[942] = { "Coilfang dungeons: the Slave Pens, the Underbog and the Steamvault" },
	[946] = { "Hellfire Citadel dungeons, above all the Shattered Halls (Alliance)" },
	[947] = { "Hellfire Citadel dungeons, above all the Shattered Halls (Horde)" },
	[967] = { "Kill enemies in the Karazhan raid" },
	[970] = { "Turn-ins at Sporeggar in Zangarmarsh" },
	[989] = { "Caverns of Time dungeons: Old Hillsbrad Foothills and the Black Morass" },
	[990] = { "Kill enemies in the Battle for Mount Hyjal raid" },
	[1011] = { "Auchindoun dungeons: Auchenai Crypts, Sethekk Halls and Shadow Labyrinth" },
	[1012] = { "Kill enemies in the Black Temple raid" },
	[1015] = { "Daily quests on Netherwing Ledge in Shadowmoon Valley, after the story there" },
	[1031] = { "Daily quests and kills at Skettis in Terokkar Forest" },
	[1038] = { "Quests and daily quests at Ogri'la in Blade's Edge Mountains" },
	[1077] = { "Quests on the old Isle of Quel'Danas", "The old Magisters' Terrace dungeon" },
	-- Classic
	[59] = { "Daily quests in Searing Gorge, then quests for Blackrock Depths" },
	[70] = { "Kill Ravenholdt members. Killing the Syndicate lowers it" },
	[349] = { "Kill Syndicate members at Stromgarde Keep", "Rogues can turn in Heavy Junkboxes" },
	[87] = { "Kill Booty Bay Bruisers. This makes the goblin towns hostile to you" },
	[92] = { "Talk to Karnum Marshweaver after the quests in Desolace" },
	[93] = { "Talk to Karnum Marshweaver after the quests in Desolace" },
	[270] = { "Can't be raised the normal way: the old Zul'Gurub raid is gone" },
	[809] = { "Can't be raised any more: it was removed in Cataclysm" },
	[529] = { "Enemies and turn-ins in Stratholme" },
	[576] = { "Quests in Felwood, then daily quests in Winterspring" },
	[589] = { "Daily quests in Winterspring, for about three weeks (Alliance)" },
	[609] = { "The Ruins of Ahn'Qiraj raid", "Encrypted Twilight Texts in Silithus" },
	[749] = { "Kill enemies in the Molten Core raid" },
	[1168] = { "Quests, dungeons and bosses. Its tabard makes it faster" },
	[909] = { "Quests at the Darkmoon Faire, open for a week each month" },
	[910] = { "Kill enemies in the Temple of Ahn'Qiraj raid, and turn in Qiraji Lord's Insignias" },
}
for _, id in ipairs({ 1273, 1275, 1276, 1277, 1278, 1279, 1280, 1281, 1282, 1283 }) do   -- the Tillers' people
	NOTES[id] = { "Gifts, favorite meals and quests in Halfhill, Valley of the Four Winds" }
end
for _, id in ipairs({ 47, 54, 68, 69, 72, 76, 81, 530, 911, 930, 1133, 1134, 1352, 1353 }) do   -- home cities
	NOTES[id] = { "Wear its tabard in dungeons", "Quests in its home zones" }
end

function ns.RepNotes(id) return NOTES[id] or {} end

---------------------------------------------------------------------------------------------
-- What has raised it for you: the quest just turned in, or else the place you were in.

local MAX_PLACES, JUST_NOW = 6, 5   -- kept for each faction; seconds
local lastQuest, lastQuestAt

ns.On("QUEST_TURNED_IN", ns.Guard("reputation guide", function(quest)
	if ns.IsSecret(quest) then return end
	lastQuest, lastQuestAt = C_QuestLog.GetTitleForQuestID(quest), GetTime()
end))

function ns.NoteRepGain(id, gain)
	local label = lastQuest and GetTime() - lastQuestAt <= JUST_NOW and "Quest: " .. lastQuest or GetRealZoneText()
	if not label or label == "" then return end
	local places = ns.db.repFrom[id] or {}
	ns.db.repFrom[id] = places
	local place = places[label] or { n = 0 }
	places[label] = place
	place.n, place.at = place.n + gain, GetServerTime()
	local count, oldest = 0, nil
	for name, p in pairs(places) do
		count = count + 1
		if not oldest or p.at < places[oldest].at then oldest = name end
	end
	if count > MAX_PLACES then places[oldest] = nil end
end

-- { { name, n, at }, ... }, the most first
function ns.RepPlaces(id)
	local list = {}
	for name, p in pairs(ns.db.repFrom[id] or {}) do list[#list + 1] = { name = name, n = p.n, at = p.at } end
	table.sort(list, function(a, b)
		if a.n ~= b.n then return a.n > b.n end
		return a.name < b.name
	end)
	return list
end

---------------------------------------------------------------------------------------------
-- World quests up now that raise it. The game only answers for the character you're on.

local COSMIC, KEEP = 946, 60   -- the map above all others; seconds to remember the answer
local quests, questsAt, byFaction

local function allQuests()
	if quests and GetTime() - questsAt < KEEP then return quests end
	quests, questsAt, byFaction = {}, GetTime(), {}
	local seen = {}
	for _, map in ipairs(C_Map.GetMapChildrenInfo(COSMIC, Enum.UIMapType.Zone, true) or {}) do
		for _, q in ipairs(C_TaskQuest.GetQuestsOnMap(map.mapID) or {}) do
			if not seen[q.questID] then
				seen[q.questID] = true
				quests[#quests + 1] = { id = q.questID, map = q.mapID or map.mapID, x = q.x, y = q.y }
			end
		end
	end
	return quests
end

function ns.RepQuests(id)
	local all = allQuests()
	if byFaction[id] then return byFaction[id] end
	local list = {}
	for _, q in ipairs(all) do
		if C_QuestLog.DoesQuestAwardReputationWithFaction(q.id, id) then
			local title = C_TaskQuest.GetQuestInfoByQuestID(q.id)
			if title then
				list[#list + 1] = { title = title, map = q.map, x = q.x, y = q.y, minutes = C_TaskQuest.GetQuestTimeLeftMinutes(q.id) }
			end
		end
	end
	table.sort(list, function(a, b) return a.title < b.title end)
	byFaction[id] = list
	return list
end
