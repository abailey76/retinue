"""Draws the addon's window to a PNG without the game, to check the layout.

    python tests/preview.py <folder>

The positions, sizes, colours and text come from the addon itself. Fonts and the game's own
parts (icons, scroll bar, search box) are stand-ins, so this is a sketch, not a screenshot.
The characters are invented.
"""
import colorsys
import re
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).parent))
from harness import Client  # noqa: E402

DEMO = """
local H = 3600 local D = 86400
local names = { [3316] = "Voidlight Marl", [3383] = "Champion Dawncrest", [3284] = "Hero Dawncrest" }
for id, name in pairs(names) do db.currencies[id] = { name = name, group = id == 3316 and "Midnight" or "Season 2", order = id == 3316 and 1 or 5 } end
local goods = { { 251285, "Argentleaf", 1 }, { 251283, "Tranquility Bloom", 1 }, { 2589, "Linen Cloth", 1 }, { 237364, "Refulgent Copper Ore", 1 }, { 238371, "Sunfire Silk Bolt", 3 }, { 6948, "Hearthstone", 1 }, { 19019, "Thunderfury, Blessed Blade of the Windseeker", 5 }, { 242650, "Flask of the Shattered Sun", 3 }, { 245881, "Thalassian Phoenix Oil", 2 }, { 239656, "Bright Linen", 1 } }
for _, g in ipairs(goods) do db.items[g[1]] = { name = g[2], quality = g[3] } world.items[g[1]] = { name = g[2], quality = g[3], type = g[3] > 1 and "Consumable" or "Tradeskill", class = g[3] > 1 and 0 or 7 } end
local function alt(i, name, class, level, spec, ilvl, gold, seen, prof1, prof2, group)
	local c = { name = name, realm = "Stormrage", class = class, race = "Human", faction = "Alliance", level = level, capped = level == 90, spec = spec, ilvl = ilvl, money = gold * 10000,
		played = (i * 37 + 12) * D / 3, seen = W.now - seen, xp = 300, xpMax = 1000, rested = i * 120, resting = i % 2 == 0, guild = "Night Watch", zone = "Silvermoon City", bind = "Stormwind", group = group,
		store = { bags = { size = 160, free = 140 - i * 17, items = {} }, bank = { size = 196, free = 60, items = {} } }, gear = {}, mail = {}, locks = {}, currencies = {}, reps = {}, recipes = {}, cooldowns = {},
		profs = { [prof1] = { rank = 100 - i * 4, max = 100, primary = true, scanned = 1 }, [prof2] = { rank = 100 - i * 9, max = 100, primary = true, scanned = 1 } },
		concentration = { [prof1] = { currency = 1, amount = i * 130, max = 1000, at = W.now, perSecond = 1 / 360 } } }
	c.build = level > 60 and { spec = 1, specName = spec, name = i % 2 == 0 and "Raid" or "Mythic+", hero = ({ "Trickster", "Archon", "Colossus", "Elune's Chosen" })[i], code = "x", patch = i == 4 and 120105 or 120107 } or nil
	for g, good in ipairs(goods) do if (g + i) % 3 ~= 0 then c.store[(g + i) % 2 == 0 and "bags" or "bank"].items[good[1]] = good[3] > 2 and 1 or g * i * 7 % 190 + 3 end end
	for _, slot in ipairs({ 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17 }) do
		if level > 60 and not (slot == 17 and i % 2 == 0) then c.gear[slot] = { link = world.link(slot % 4 == 0 and 238371 or 19019), ilvl = math.floor(ilvl + (slot * 7 + i) % 14 - 7) } end
	end
	for id in pairs(names) do c.currencies[id] = (id * i) % 900 end
	if level == 90 then
		c.weekly = { resets = W.now + 3 * D, rating = 2900 - i * 310, keyLevel = 14 - i, keyName = "Windrunner Spire", claim = i == 3 or nil,
			vault = { [1] = { { progress = 9 - i, threshold = 1 }, { progress = 9 - i, threshold = 4 }, { progress = 9 - i, threshold = 8 } }, [3] = { { progress = i, threshold = 2 }, { progress = i, threshold = 4 }, { progress = i, threshold = 6 } }, [6] = { { progress = 4, threshold = 2 }, { progress = 4, threshold = 4 }, { progress = 4, threshold = 8 } } } }
		c.locks[1] = { name = "The Voidspire", difficulty = "Heroic", expires = W.now + 3 * D, done = 9 - i * 2, total = 9 }
	end
	if i % 2 == 0 then c.mail[1] = { sender = "Auction House", subject = "Auction successful", money = 1250000, cod = 0, expires = W.now + i * D - 5 * H, items = {} } end
	if i == 3 then c.mail[1] = { sender = "Aldra", subject = "Cloth for the tailor", money = 0, cod = 0, expires = W.now + 1.6 * D, items = { [2589] = 40 } } end
	db.chars["Player-1-100" .. i] = c
end
alt(1, "Corvane", "ROGUE", 90, "Outlaw", 272, 48210, 5 * H, "Skinning", "Leatherworking")
alt(2, "Maelis", "PRIEST", 90, "Holy", 265, 12904, 1 * D, "Tailoring", "Enchanting")
alt(3, "Borin", "WARRIOR", 90, "Arms", 251, 3377, 3 * D, "Mining", "Blacksmithing")
alt(4, "Thistlewick", "DRUID", 83, "Balance", 190, 820, 9 * D, "Herbalism", "Alchemy")
alt(5, "Pennyworth", "MAGE", 12, "Frost", 24, 913455, 2 * D, "Tailoring", "Enchanting", "Bankers")
world.items[19019].quality = 5
local book = {}
for i, r in ipairs({ { "Arcanoweave Bandage", 239656, 4 }, { "Bright Linen Bag", 239656, 12, 238371, 2 }, { "Sunfire Robe", 238371, 8, 239656, 20 }, { "Weavercloth Hood", 2589, 10, tier = "The War Within" }, { "Azureweave Bag", 2589, 6, tier = "Dragonflight" } }) do
	book[90000 + i] = true
	db.recipes[90000 + i] = { name = r[1], prof = "Tailoring", tier = r.tier or "Midnight", cat = i == 1 and "Consumables" or i == 2 and "Bags" or "Garments", order = i, mats = { { r[2], n = r[3] }, r[4] and { r[4], n = r[5] } or nil } }
end
db.chars["Player-1-1002"].recipes.Tailoring = book
db.chars["Player-1-1002"].profs.Tailoring.tiers = { { name = "Midnight", rank = 92, max = 100 }, { name = "The War Within", rank = 100, max = 100 }, { name = "Dragonflight", rank = 71, max = 100 } }
ns.me.capped, ns.me.level, ns.me.weekly = true, 90, ns.me.weekly
db.banks.warband = { name = "Warband bank", money = 250000000, store = { bank = { size = 98, free = 20, items = { [2589] = 400, [251285] = 220 } } }, seen = 1 }
-- A tree about the size of a real one: ten rows each for class and spec, and five for the hero.
local nodes, picks, chosen = {}, {}, {}
local function grow(first, left, rows, side, sub, taken)
	local above, id = {}, first
	for row, columns in ipairs(rows) do
		local here = {}
		for _, column in ipairs(columns) do
			local choice, pick = (id % 7 == 3) and "choice" or nil, (id * 5) % 11 < taken
			local max = not choice and id % 4 == 1 and 2 or 1
			nodes[id] = { x = left + column * 600, y = 1200 + row * 600, max = max, side = side, sub = sub, kind = choice, round = id % 3 ~= 0 or nil, to = {},
				e = { { id = id * 10 + 1, name = "Talent " .. id, icon = 1000 + id * 13, max = max }, choice and { id = id * 10 + 2, name = "Other", icon = 1500 + id * 7, max = 1 } or nil } }
			if pick then picks[id] = max if choice then chosen[id] = id * 10 + 1 end end
			for _, up in ipairs(above) do if math.abs(up[2] - column) <= 1 then table.insert(nodes[up[1]].to, id) end end
			here[#here + 1] = { id, column }
			id = id + 1
		end
		above = here
	end
end
local big = { { 2, 4, 6 }, { 1, 3, 5, 7 }, { 0, 2, 4, 6, 8 }, { 1, 3, 4, 5, 7 }, { 0, 2, 4, 6, 8 }, { 1, 3, 5, 7 }, { 0, 2, 4, 6, 8 }, { 1, 3, 4, 5, 7 }, { 0, 2, 4, 6, 8 }, { 2, 4, 6 } }
grow(100, 1800, big, 1, nil, 7)
grow(200, 9000, big, 2, nil, 7)
grow(300, 7000, { { 1 }, { 0, 1, 2 }, { 0, 1, 2 }, { 0, 1, 2 }, { 1 } }, nil, 39, 99)
db.trees[62] = { patch = 120107, nodes = nodes }
local build = ns.me.build
build.picks, build.chosen, build.heroID = picks, chosen, 39
build.code = "C4DA" .. ("AAAzMzMjZmZmBGzMLzMmZMDAAAAAAAAAwsNzMzMDzyMzMjZmx"):rep(2) .. "AAYmZGYDMG"
for day, gains in pairs({ [0] = { [2600] = 650, [2640] = 150 }, [1] = { [2600] = 1200 }, [4] = { [2640] = 475 } }) do ns.me.repDays[ns.Today() - day] = gains end
db.chars["Player-1-1002"].repDays = { [ns.Today()] = { [2600] = 300 } }
db.nodes = { [1] = {
	{ x = 0.412, y = 0.553, kind = "herb", name = "Wild Argentleaf", item = 251285, count = 4, last = W.now - 3000 }, { x = 0.587, y = 0.318, kind = "herb", name = "Lush Tranquility Bloom", item = 251283, count = 1, last = W.now - 90000 },
	{ x = 0.725, y = 0.64, kind = "ore", name = "Refulgent Copper", item = 237364, count = 2, last = W.now - 7200 } }, [4] = { { x = 0.3, y = 0.3, kind = "ore", name = "Rich Refulgent Copper", item = 237364, count = 1, last = W.now - 200000 } } }
ns.Touch()
"""
# Lines to click on each page first, so the pictures show rows opened. Counted from 1, in order.
OPEN = {"characters": [2], "items": [2, 4, 3], "gear": [1], "talents": [1], "professions": [9, 10, 11, 13, 14], "currencies": [2, 8], "weekly": [2], "nodes": []}

FONT = next(p for p in ("/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf") if Path(p).exists())
SIZES = {"GameFontHighlightLarge": 16, "GameFontNormalLarge": 16, "GameFontHighlightSmall": 10}
COLORS = {"GameFontNormalLarge": (255, 209, 0), "GameFontDisable": (128, 128, 128)}
LAYERS = {"BACKGROUND": 0, "BORDER": 1, "ARTWORK": 2, "OVERLAY": 3}
SCALE = 2


def scale_of(w):
    return (w.scale or 1) * (scale_of(w.parent) if w.parent else 1)


def clipped(w, box, cache):
    """Cuts a box down to the frames around it that clip what's inside them."""
    parent = w.parent
    while parent:
        if parent.clips:
            l, t, r, b = rect(parent, cache)
            box = (max(box[0], l), max(box[1], t), min(box[2], r), min(box[3], b))
        parent = parent.parent
    return box


def rect(w, cache):
    """Resolves a widget's anchors to (left, top, right, bottom), with y growing downwards."""
    key = id_of(w)
    if key in cache:
        return cache[key]
    edges = {}
    for point, p in w.points.items():
        left, top, right, bottom = rect(p.rel or w.parent, cache)
        rp = p.relPoint
        x = left if "LEFT" in rp else right if "RIGHT" in rp else (left + right) / 2
        y = top if "TOP" in rp else bottom if "BOTTOM" in rp else (top + bottom) / 2
        x, y = x + p.x * scale_of(w), y - p.y * scale_of(w)
        edges["l" if "LEFT" in point else "r" if "RIGHT" in point else "cx"] = x
        edges["t" if "TOP" in point else "b" if "BOTTOM" in point else "cy"] = y
    width, height = w.width or 0, w.height or (14 if w.kind == "FontString" else 0)
    width, height = width * scale_of(w), height * scale_of(w)
    l, r, t, b = edges.get("l"), edges.get("r"), edges.get("t"), edges.get("b")
    if l is None and r is None:
        l = edges.get("cx", 0) - width / 2
    if l is None:
        l = r - width
    if r is None:
        r = l + width
    if t is None and b is None:
        t = edges.get("cy", 0) - height / 2
    if t is None:
        t = b - height
    if b is None:
        b = t + height
    cache[key] = (l, t, r, b)
    return cache[key]


def id_of(w):
    return str(w)


def draw_text(draw, w, box, warnings):
    text = re.sub(r"\|T.*?\|t", "", w.text if isinstance(w.text, str) else str(w.text))
    text = re.sub(r"\|H.*?\|h(.*?)\|h", r"\1", text)
    text = re.sub(r"\|cnIQ(\d):", lambda m: "|cff" + ("9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000")[int(m[1])], text)
    font = ImageFont.truetype(FONT, int(SIZES.get(w.template, 12) * SCALE))
    runs, color = [], COLORS.get(w.template, (255, 255, 255))
    base = color
    for part in re.split(r"(\|c[0-9a-fA-F]{8}|\|r)", text):
        if part.startswith("|c"):
            color = tuple(int(part[i:i + 2], 16) for i in (4, 6, 8))
        elif part == "|r":
            color = base
        elif part:
            runs.append((part, color))
    total = sum(draw.textlength(t, font) for t, _ in runs)
    left, top, right, bottom = (v * SCALE for v in box)
    room = right - left if w.width or right > left else total
    if total > room + 8 and w.justify != "CENTER":
        warnings.append(re.sub(r"\|c\w{8}|\|r", "", text)[:50])
    x = right - total if w.justify == "RIGHT" else (left + right - total) / 2 if w.justify == "CENTER" else left
    x = max(x, left) if room else x
    for t, c in runs:
        for ch in t:
            size = draw.textlength(ch, font)
            if x + size > left + room + 8 and w.justify != "CENTER":
                return
            draw.text((x, (top + bottom) / 2), ch, c, font, anchor="lm")
            x += size


def paint(image, w, cache, warnings):
    if not w.shown:
        return
    draw = ImageDraw.Draw(image, "RGBA")
    children = list(w.children.values())
    regions = [c for c in children if c.kind in ("Texture", "FontString", "Line") and w.template != "SearchBoxTemplate"]
    for c in sorted(regions, key=lambda c: LAYERS.get(c.layer, -1)):
        if not c.shown or c.layer == "HIGHLIGHT":
            continue
        if c.kind == "Line":
            ends = []
            for end in (c["from"], c.to):
                l, t, r, b = rect(end, cache)
                ends.append(((l + r) / 2 * SCALE, (t + b) / 2 * SCALE))
            draw.line(ends, fill=tuple(int(c.color[i] * 255) for i in (1, 2, 3, 4)), width=2 * SCALE)
            continue
        box = clipped(c, rect(c, cache), cache)
        if c.kind == "FontString" and c.text:
            draw_text(draw, c, box, warnings)
        elif c.color:
            color = tuple(int(c.color[i] * 255) for i in (1, 2, 3, 4))
            draw.rectangle([v * SCALE for v in box], fill=color)
        elif isinstance(c.texture, str) and "Button-Up" in c.texture:
            l, t, r, b = (v * SCALE for v in box)
            draw.rounded_rectangle([l, t, r, b], 4, fill=(70, 60, 40), outline=(170, 140, 70), width=2)
            draw.line([l + 7, (t + b) / 2, r - 7, (t + b) / 2], fill=(255, 209, 0), width=3)
            if "Plus" in c.texture:
                draw.line([(l + r) / 2, t + 7, (l + r) / 2, b - 7], fill=(255, 209, 0), width=3)
        elif isinstance(c.texture, (int, float)) and 101 <= c.texture <= 202:   # a made-up zone map
            shade = (150, 130, 95) if c.texture < 200 else (95, 115, 70)
            draw.rectangle([v * SCALE for v in box], fill=shade, outline=tuple(v - 8 for v in shade))
        elif c.vertex and c.texture:   # talent pictures: a made-up color for each icon, dark when not taken
            color = tuple(int(v * 255) for v in list(c.vertex.values())[:3])
            if isinstance(c.texture, (int, float)):
                hue = int(c.texture) * 47 % 360
                color = (45, 50, 55) if c.grey else tuple(int(v * 200) for v in colorsys.hsv_to_rgb(hue / 360, 0.55, 0.85))
            shape = draw.ellipse if c.mask else draw.rectangle
            shape([v * SCALE for v in box], fill=color)
        elif c.texture:
            draw.rounded_rectangle([v * SCALE for v in box], 4, fill=(90, 80, 60))
    if w.kind == "EditBox" and w.template is None and w.parent.kind != "ScrollFrame" and w.text:
        l, t, r, b = rect(w, cache)
        text, font = w.text, ImageFont.truetype(FONT, 10 * SCALE)
        while draw.textlength(text, font) > (r - l - 16) * SCALE:
            text = text[:-1]
        draw.text(((l + 8) * SCALE, (t + b) / 2 * SCALE), text, (255, 255, 255), font, anchor="lm")
    if w.template == "SearchBoxTemplate":
        box = [v * SCALE for v in rect(w, cache)]
        draw.rounded_rectangle(box, 8, fill=(10, 14, 18), outline=(80, 95, 105), width=2)
        font = ImageFont.truetype(FONT, 10 * SCALE)
        draw.text((box[0] + 16, (box[1] + box[3]) / 2), w.text or w.Instructions.text or "", (200, 210, 215) if w.text else (110, 125, 135), font, anchor="lm")
    if w.template == "UIPanelCloseButton":
        l, t, _, _ = rect(w, cache)
        draw.text((l * SCALE - 30, t * SCALE + 12), "x", (200, 170, 120), ImageFont.truetype(FONT, 16 * SCALE))
    for c in children:
        if c.kind not in ("Texture", "FontString", "Line"):
            paint(image, c, cache, warnings)


def render(client, name="RetinueWindow"):
    w = client.env[name]
    if name == "RetinueWindow":
        client.w.DrawList(w.list, 20)
    cache = {str(client.env.UIParent): (-220, -120, 1180, 680)}
    cache[str(w)] = (0, 0, w.width, w.height)
    image, warnings = Image.new("RGB", (int(w.width * SCALE), int(w.height * SCALE))), []
    paint(image, w, cache, warnings)
    return image, warnings


def main(folder):
    folder.mkdir(parents=True, exist_ok=True)
    client = Client().login()
    client.do(DEMO)
    client.do("""table.insert(world.errors, { message = "Interface/AddOns/SomeAddon/Main.lua:120: attempt to index field 'frame' (a nil value)", stack = "", locals = "", time = "Fri Dec 18 11:52:40 2026", count = 4 })
        W.env.RetinueErrors = { { message = "Interface/AddOns/OtherAddon/Bags.lua:57: bad argument #1 to 'ipairs' (table expected, got nil)", addon = "OtherAddon", time = "Thu Dec 17 20:15:02 2026", count = 1 } }""")
    for view in ("characters", "items", "gear", "talents", "weekly", "timers", "professions", "currencies", "reputations", "nodes", "errors", "options"):
        client.ns.Open(view)
        client.w.Advance(1)
        for number in OPEN.get(view, []):
            client.do(f"local b = W.DrawList(W.env.RetinueWindow.list, 30)[{number}] if b.line.key then W.env.IsModifiedClick = function() return false end b.scripts.OnClick(b, 'LeftButton') end")
            client.w.Advance(1)
        image, cut = render(client)
        image.save(folder / f"{view}.png")
        if cut:
            print(f"{view}: text cut short: {sorted(set(cut))[:8]}")
    client.do("""for id in pairs(db.recipes) do db.sources[id] = "Vendor: Tam Silverbloom\\nZone: Silvermoon City" end
        db.sources[90009] = "Trainer" db.sources[90010] = "Drop: The Voidspire" db.catalog.Tailoring = { 90009, 90010 }
        db.recipes[90009] = { name = "Moonlit Cloak", prof = "Tailoring", tier = "Midnight" } db.recipes[90010] = { name = "Voidwoven Sash", prof = "Tailoring", tier = "Midnight" }
        db.chars["Player-1-1005"].recipes.Tailoring = { [90001] = true, [90002] = true }
        db.chars["Player-1-1002"].todo = { Tailoring = { first = { [90003] = true, [90002] = true }, skill = { [90001] = 1, [90002] = 0 } } }
        db.chars["Player-1-1005"].todo = { Tailoring = { first = { [90002] = true }, skill = {} } }
        ns.SetShopping(90003, 3) ns.SetShopping(90002, 4)""")
    for mode, name in (("Missing recipes", "missing"), ("Can make now", "ready"), ("Worth making", "worth"), ("Shopping list", "shopping")):
        client.rows("professions", search="" if mode == "Shopping list" else "tailoring", mode=mode)
        client.w.Advance(1)
        render(client)[0].save(folder / f"recipes-{name}.png")
    client.ns.Open("talents")
    client.do("local b = W.DrawList(W.env.RetinueWindow.list, 30)[1] W.env.IsModifiedClick = function() return false end b.scripts.OnClick(b, 'LeftButton')")
    render(client)[0].save(folder / "talent-tree.png")
    client.ns.Open("nodes")
    client.do("world.art = { 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112 }")
    client.do("local b = W.DrawList(W.env.RetinueWindow.list, 30)[1] b.scripts.OnClick(b, 'LeftButton')")
    render(client)[0].save(folder / "node-map.png")
    client.ns.ShowExport()
    render(client, "RetinueDialog")[0].save(folder / "dialog.png")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
