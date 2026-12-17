"""Starts the addon inside the simulated client. Used by the tests and by preview.py."""
import base64
import json
from pathlib import Path

from lupa import lua51

HERE = Path(__file__).parent
ADDON = HERE.parent / "Retinue"
API = json.loads((HERE / "api.json").read_text())
VERSIONS = list(API)
FILES = [line.strip() for line in (ADDON / "Retinue.toc").read_text().splitlines() if line.strip().endswith(".lua")]

WORLD = """
local world = ...
world.guid, world.name, world.realm, world.class = "Player-1-0001", "Aldra", "Stormrage", "MAGE"
world.level, world.xp, world.rested, world.resting, world.money = 85, 250, 300, true, 12345678
world.items = {
	[2589] = { name = "Linen Cloth", quality = 1 }, [2592] = { name = "Wool Cloth", quality = 1 },
	[19019] = { name = "Thunderfury", quality = 4, slot = "INVTYPE_WEAPON", ilvl = 260 },
	[10050] = { name = "Mageweave Bag", quality = 2 }, [6948] = { name = "Hearthstone", quality = 1 },
	[14468] = { name = "Pattern: Runecloth Bag", quality = 1, class = 9, subType = "Tailoring" },
	[14046] = { name = "Runecloth Bag", quality = 2 }, [7146] = { name = "The Scarlet Key", quality = 2 },
}
world.gear = { [16] = 19019 }
world.bags = { [0] = { [1] = { 2589, 12 }, [2] = { 6948, 1 } }, [1] = { [5] = { 2589, 8 } } }
world.guildbank = { [1] = { [3] = { 2589, 200 } } }
world.inbox, world.sending, world.auctions = {}, {}, {}
world.currencies = { { name = "Midnight", header = true }, { name = "Voidlight Marl", id = 3316, n = 750 }, { name = "Warband Coin", id = 9, n = 40, wide = true } }
world.factions = { { name = "Midnight", header = true }, { name = "Silvermoon Court", id = 2600, reaction = 5, value = 1200 }, { name = "The Anglers", id = 2640, reaction = 6, value = 10 } }
world.skills = { { "Professions", header = true }, { "Tailoring", 80, 100 }, { "Enchanting", 100, 300 }, { "Secondary Skills", header = true }, { "Cooking", 50, 75 }, { "Weapon Skills", header = true }, { "Staves", 5, 5 } }
world.recipes = { { id = 18405, name = "Runecloth Bag", item = 14046 }, { id = 12065, name = "Mageweave Bag", item = 10050, learned = true, cooldown = 7200 } }
world.classicRecipes = { { name = "Bags", header = true }, { id = 12065, name = "Mageweave Bag", item = 10050, cooldown = 7200 } }
world.locks = { { name = "The Voidspire", reset = 200000, done = 3 }, { name = "Old Raid", reset = 0, done = 0 } }
world.vault = { { type = 1, index = 1, threshold = 1, progress = 4, level = 10 }, { type = 1, index = 2, threshold = 4, progress = 4, level = 8 }, { type = 1, index = 3, threshold = 8, progress = 4, level = 0 }, { type = 3, index = 1, threshold = 2, progress = 1, level = 0 } }
world.key = 12
world.quests = { { title = "Eversong", header = true }, { title = "A Light in the Dark", id = 100 }, { title = "Old Debts", id = 101 } }
"""


class Client:
    def __init__(self, version="live", saved=None):
        self.version = version
        self.lua = lua51.LuaRuntime(unpack_returned_tuples=True, encoding="latin-1")
        as_set = self.lua.eval("function(s) local t = {} for w in s:gmatch('%S+') do t[w] = true end return t end")
        load = self.lua.eval("function(path, ...) return assert(loadfile(path))(...) end")
        self.w = load(str(HERE / "wow.lua"), version, as_set(" ".join(API[version]["names"])), as_set(" ".join(API[version]["methods"])),
                      as_set(" ".join(n for v in API.values() for n in v["names"])))
        self.env, self.world = self.w.env, self.w.world
        self.run(WORLD, self.world)
        # A stand-in for the game's serializer that keeps only plain data, as the real one does.
        self.lua.execute("""
            local W, b64e, b64d = ...
            local function dump(v)
                if type(v) == "table" then
                    local parts = {}
                    for k, x in pairs(v) do parts[#parts + 1] = "[" .. dump(k) .. "]=" .. dump(x) end
                    return "{" .. table.concat(parts, ",") .. "}"
                end
                assert(type(v) ~= "function" and type(v) ~= "userdata", "can't serialize a " .. type(v))
                return type(v) == "string" and string.format("%q", v) or tostring(v)
            end
            W.serialize = dump
            W.deserialize = function(s) return setfenv(assert(loadstring("return " .. s)), {})() end
            W.encode, W.decode = b64e, b64d
        """, self.w, lambda s: base64.b64encode(s.encode("latin-1")).decode(), lambda s: base64.b64decode(s).decode("latin-1"))
        if saved:
            self.env["RetinueDB"] = self.w.deserialize(saved)
        self.ns = self.w.Load(self.lua.table_from([str(ADDON / f) for f in FILES]))

    def run(self, code, *args):
        return self.lua.execute(code, *args)

    def eval(self, code):
        """Evaluates Lua with ns, W, world and db in reach."""
        return self.lua.eval("function(ns, W, world, db) return " + code + " end")(self.ns, self.w, self.world, self.ns.db)

    def do(self, code):
        return self.lua.eval("function(ns, W, world, db) " + code + " end")(self.ns, self.w, self.world, self.ns.db)

    def login(self):
        self.w.Fire("ADDON_LOADED", "Retinue")
        self.w.Fire("PLAYER_LOGIN")
        self.w.Fire("PLAYER_ENTERING_WORLD")
        self.w.Advance(2)
        return self

    def logout(self):
        self.w.Fire("PLAYER_LOGOUT")
        return self.w.serialize(self.env["RetinueDB"])

    def rows(self, view, search="", mode=None):
        """The rows a view shows, as lists of plain text."""
        self.ns.Open(view, search)
        if mode:
            self.do("for _, f in ipairs(W.frames) do if f.name == 'RetinueWindow' then f.mode.scripts.OnClick(f.mode) end end "
                    f"for _, m in ipairs(W.menu) do if m.text == '{mode}' then m.run() end end")
        rows, _, _ = self.ns.VisibleRows()
        plain = self.lua.eval("function(r, i) local c = r[i] if type(c) == 'table' then c = c[1] end c = tostring(c or '') "
                              "return (c:gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '')) end")
        return [[plain(r, i) for i in range(1, len(r) + 1)] for r in rows.values()]

    def tooltip(self, item):
        self.do(f"W.env.GameTooltip:SetItemByID({item})")
        lines = self.eval("W.env.GameTooltip.lines")
        strip = self.lua.eval("function(s) return s and (tostring(s):gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '')) end")
        return [" = ".join(strip(x) for x in line.values()) for line in lines.values()]

    def problems(self):
        return dict(self.ns.errors), dict(self.w.missing)
