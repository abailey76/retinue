"""Draws the addon's window to a PNG without the game, to check the layout.

    python tests/preview.py <folder>

The positions, sizes, colours and text come from the addon itself. Fonts and the game's own
parts (icons, scroll bar, search box) are stand-ins, so this is a sketch, not a screenshot.
The characters are invented.
"""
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
	db.recipes[90000 + i] = { name = r[1], prof = "Tailoring", tier = r.tier or "Midnight", mats = { { r[2], n = r[3] }, r[4] and { r[4], n = r[5] } or nil } }
end
db.chars["Player-1-1002"].recipes.Tailoring = book
db.chars["Player-1-1002"].profs.Tailoring.tiers = { { name = "Midnight", rank = 92, max = 100 }, { name = "The War Within", rank = 100, max = 100 }, { name = "Dragonflight", rank = 71, max = 100 } }
ns.me.capped, ns.me.level, ns.me.weekly = true, 90, ns.me.weekly
db.banks.warband = { name = "Warband bank", money = 250000000, store = { bank = { size = 98, free = 20, items = { [2589] = 400, [251285] = 220 } } }, seen = 1 }
ns.Touch()
"""
# Lines to click on each page first, so the pictures show rows opened. Counted from 1, in order.
OPEN = {"characters": [2], "items": [1, 5], "gear": [1], "talents": [1], "professions": [9, 10, 11, 13], "currencies": [2, 8], "weekly": [2]}

FONT = next(p for p in ("/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf") if Path(p).exists())
SIZES = {"GameFontHighlightLarge": 16, "GameFontNormalLarge": 16, "GameFontHighlightSmall": 10}
COLORS = {"GameFontNormalLarge": (255, 209, 0), "GameFontDisable": (128, 128, 128)}
LAYERS = {"BACKGROUND": 0, "BORDER": 1, "ARTWORK": 2, "OVERLAY": 3}
SCALE = 2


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
        x, y = x + p.x, y - p.y
        edges["l" if "LEFT" in point else "r" if "RIGHT" in point else "cx"] = x
        edges["t" if "TOP" in point else "b" if "BOTTOM" in point else "cy"] = y
    width, height = w.width or 0, w.height or (14 if w.kind == "FontString" else 0)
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
    regions = [c for c in children if c.kind in ("Texture", "FontString") and w.template != "SearchBoxTemplate"]
    for c in sorted(regions, key=lambda c: LAYERS.get(c.layer, -1)):
        if not c.shown or c.layer == "HIGHLIGHT":
            continue
        box = rect(c, cache)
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
        elif c.texture:
            draw.rounded_rectangle([v * SCALE for v in box], 4, fill=(90, 80, 60))
    if w.template == "SearchBoxTemplate":
        box = [v * SCALE for v in rect(w, cache)]
        draw.rounded_rectangle(box, 8, fill=(10, 14, 18), outline=(80, 95, 105), width=2)
        font = ImageFont.truetype(FONT, 10 * SCALE)
        draw.text((box[0] + 16, (box[1] + box[3]) / 2), w.text or w.Instructions.text or "", (200, 210, 215) if w.text else (110, 125, 135), font, anchor="lm")
    if w.template == "UIPanelCloseButton":
        l, t, _, _ = rect(w, cache)
        draw.text((l * SCALE - 30, t * SCALE + 12), "x", (200, 170, 120), ImageFont.truetype(FONT, 16 * SCALE))
    for c in children:
        if c.kind not in ("Texture", "FontString"):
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
    for view in ("characters", "items", "gear", "talents", "weekly", "timers", "professions", "currencies", "reputations", "errors", "options"):
        client.ns.Open(view)
        client.w.Advance(1)
        for number in OPEN.get(view, []):
            client.do(f"local b = W.DrawList(W.env.RetinueWindow.list, 30)[{number}] if b.line.key then W.env.IsModifiedClick = function() return false end b.scripts.OnClick(b, 'LeftButton') end")
            client.w.Advance(1)
        image, cut = render(client)
        image.save(folder / f"{view}.png")
        if cut:
            print(f"{view}: text cut short: {sorted(set(cut))[:8]}")
    client.ns.ShowExport()
    render(client, "RetinueDialog")[0].save(folder / "dialog.png")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
