import base64
import re
import subprocess
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).parent))
from harness import ADDON, API, FILES, Client  # noqa: E402
import update_api  # noqa: E402


@pytest.fixture
def client():
    c = Client().login()
    yield c
    errors, missing = c.problems()
    assert errors == {} and missing == {}


def alt(c, guid="Player-1-0002", name="Borin", realm="Stormrage", cls="WARRIOR"):
    """Logs out and in again as another character, keeping the saved data."""
    saved = c.logout()
    d = Client(saved)
    d.world.guid, d.world.name, d.world.realm, d.world["class"] = guid, name, realm, cls
    return d


# --- Helpers

def merchant(c, shift=False, **world):
    """Opens a merchant and returns what the addon did there."""
    for key, value in world.items():
        c.world[key] = value
    c.world.shift = shift
    c.do("W.calls = {}")
    c.w.Fire("MERCHANT_SHOW")
    c.w.Advance(3)
    c.w.Fire("MERCHANT_CLOSED")
    return list(c.w.calls.values())


def test_helpers_that_act_for_you_start_off(client):
    o = client.ns.options
    assert (o.autoSell, o.autoRepair, o.tooltipPosition) == (False, "off", "game")
    assert merchant(client, junk=5, damage=900) == []


def test_sells_junk_then_repairs(client):
    client.do("ns.options.autoSell, ns.options.autoRepair = true, 'own'")
    # The 500 from the junk is what makes the repair affordable.
    assert merchant(client, junk=5, damage=900, money=450) == ["sell", "repair own"]
    assert client.world.money == 50
    assert "Selling 5 junk items" in client.w.chat[1]
    assert merchant(client, junk=5, damage=40, shift=True) == []
    assert merchant(client, junk=0, damage=99999) == []
    assert "can't afford" in client.w.chat[len(client.w.chat)]
    assert merchant(client, damage=0) == []
    assert merchant(client, damage=10, noRepair=True) == []


def test_guild_repairs_fall_back_to_your_gold(client):
    client.do("ns.options.autoRepair = 'guild'")
    assert merchant(client, damage=100, guildRepair=-1) == ["repair guild"]
    assert "from the guild bank" in client.w.chat[len(client.w.chat)]
    assert merchant(client, damage=100, guildRepair=100) == ["repair guild"]
    assert merchant(client, damage=100, guildRepair=99) == ["repair own"]
    assert merchant(client, damage=100, guildRepair=-1, guildBankEmpty=True) == ["repair guild", "repair own"]
    client.world.guildRepair = None
    assert merchant(client, damage=100) == ["repair own"]


def test_walking_away_cancels_the_repair(client):
    client.do("ns.options.autoRepair = 'own' world.damage = 100 W.calls = {}")
    client.w.Fire("MERCHANT_SHOW")
    client.w.Fire("MERCHANT_CLOSED")
    client.w.Advance(3)
    assert len(client.w.calls) == 0


def test_mail_menu_fills_in_the_right_address(client):
    d = alt(client, name="Zed").login()
    d = alt(d, guid="Player-2-0003", name="Cara", realm="Azjol-Nerub").login()
    d = alt(d, guid="Player-2-0004", name="Dorn", realm="Azjol-Nerub").login()
    d.do("db.chars.gone = { name = 'Import', realm = 'Azjol-Nerub', from = 'Other' }")
    d.w.Fire("MAIL_SHOW")
    d.do("local b = W.env.SendMailNameEditBox.children[1] b.scripts.OnClick(b)")
    names = [m.text for m in d.w.menu.values()]
    assert len(names) == 4 and "Cara" in names[1] and "Aldra" in names[2] and "Zed" in names[3]
    d.w.menu[2].run()
    assert d.eval("W.env.SendMailNameEditBox.text") == "Cara"
    d.w.menu[3].run()
    assert d.eval("W.env.SendMailNameEditBox.text") == "Aldra-Stormrage"
    # From the other realm, the hyphen comes out of the realm name, as the game expects.
    e = alt(d, guid="Player-1-0001", name="Aldra").login()
    e.w.Fire("MAIL_SHOW")
    e.do("local b = W.env.SendMailNameEditBox.children[1] b.scripts.OnClick(b) for _, m in ipairs(W.menu) do if m.text:find('Dorn') then m.run() end end")
    assert e.eval("W.env.SendMailNameEditBox.text") == "Dorn-AzjolNerub"
    e.do("ns.options.mailRecipients = false")
    e.w.Fire("MAIL_SHOW")
    assert not e.eval("W.env.SendMailNameEditBox.children[1].shown")
    assert d.problems() == e.problems() == ({}, {})


def test_known_items_are_tinted(client):
    client.do("""
        world.stock = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 }
        world.mounts = { [2] = 20, [3] = 30 } world.pets = { [4] = 40, [5] = 50 } world.secret = "hidden"
        world.have = { [1] = "spell", [20] = "mount", pet40 = true, [6] = "toy", [11] = "spell" }
        W.env.MerchantFrame_UpdateMerchantInfo()""")
    assert list(client.w.tints.values()) == [1, 2, 4, 6]
    client.do("W.env.MerchantFrame.page = 2 W.env.MerchantFrame_UpdateMerchantInfo()")
    assert list(client.w.tints.values()) == [1]
    client.do("ns.options.knownItems = false W.env.MerchantFrame_UpdateMerchantInfo()")
    assert len(client.w.tints) == 0


def test_auction_rows_are_tinted_and_cleared(client):
    client.do("world.have = { [1] = 'toy', pet40 = true }")
    client.w.Fire("ADDON_LOADED", "Blizzard_AuctionHouseUI")
    client.do("cell = { Icon = W.env.CreateFrame('Frame') }")
    for key, green in (("itemID = 1", True), ("itemID = 2", False), ("itemID = 9, battlePetSpeciesID = 40", True), ("itemID = 1, battlePetSpeciesID = 41", False)):
        client.do("W.env.AuctionHouseTableCellItemDisplayMixin.UpdateDisplay(cell, { %s })" % key)
        assert (client.eval("cell.Icon.vertex[1]") == 0) is green


@pytest.mark.parametrize("where, world, button", [
    ("game", "ANCHOR_NONE", "ANCHOR_NONE"), ("world", "ANCHOR_CURSOR_RIGHT", "ANCHOR_NONE"), ("all", "ANCHOR_CURSOR_RIGHT", "ANCHOR_CURSOR_RIGHT")])
def test_tooltip_position(client, where, world, button):
    client.ns.options.tooltipPosition = where
    anchor = "(function(p) W.env.GameTooltip_SetDefaultAnchor(W.env.GameTooltip, p) return W.env.GameTooltip.anchor end)"
    assert client.eval(anchor + "(W.env.UIParent)") == world
    assert client.eval(anchor + "(W.env.Minimap)") == button


def walk(c, north, west, facing=0):
    """Moves the player, and returns the arrow's rotation (None if hidden) and its two lines of text."""
    c.do(f"world.at, world.facing = {{ {north}, {west} }}, {facing}")
    return look(c)


def look(c):
    c.do("local d = W.env.RetinueArrow.parent if d.shown then d.scripts.OnUpdate(d, 1) end")
    if not c.eval("W.env.RetinueArrow.parent.shown"):
        return None
    texts = [w.text for w in c.env.RetinueArrow.children.values() if w.kind == "FontString"]
    pointer = c.env.RetinueArrow.pointer
    return (round(pointer.rotation, 2) if pointer.shown else None, *texts)


def slash(c, text):
    c.env.SlashCmdList.RETINUEWAY(text)
    return c.w.chat[len(c.w.chat)]


def test_arrow_points_the_right_way(client):
    # The player is in the middle of the zone. Map y grows southwards and x grows eastwards.
    slash(client, "50 10 North")
    assert look(client) == (0, "North", "400 yards")
    slash(client, "10 50 West")
    assert look(client) == (1.57, "West", "400 yards")   # a quarter turn left
    assert walk(client, 4500, 4500, facing=1.5708) == (0, "West", "400 yards")   # now facing it
    slash(client, "90 50 East")
    assert walk(client, 4500, 4500) == (-1.57, "East", "400 yards")


@pytest.mark.parametrize("text, expected", [
    ("45.2 63.1", (1, 45.2, 63.1, None)), ("45.2, 63.1 A title", (1, 45.2, 63.1, "A title")), ("45.2,63.1", (1, 45.2, 63.1, None)),
    ("45,2 63,1", (1, 45.2, 63.1, None)), ("elwynn forest 45 63 Old Man 3", (1, 45, 63, "Old Man 3")), ("elwynn 45 63", (1, 45, 63, None)),
    ("#4 45 63 Boss", (4, 45, 63, "Boss")), ("/way #2 1 2", (2, 1, 2, None)), ("Nagrand 45 63", (3, 45, 63, None))])
def test_way_reads_what_people_type(client, text, expected):
    assert slash(client, text).startswith("|cff2e8a7eRetinue|r Going to")
    p = client.ns.db.waypoints["Player-1-0001"][1]
    assert (p.map, round(p.x * 100, 4), round(p.y * 100, 4), p.title) == expected


def test_a_shared_zone_name_means_the_one_you_are_in(client):
    client.world.map = 2
    slash(client, "Nagrand 45 63")
    assert client.ns.db.waypoints["Player-1-0001"][1].map == 2


@pytest.mark.parametrize("text", ["hello", "45", "145 20", "Atlantis 45 63", "#77 45 63", "Azeroth 45 63"])
def test_way_explains_what_it_cannot_read(client, text):
    reply = slash(client, text)
    assert "Type it like this" in reply or "no zone called" in reply
    assert look(client) is None


def test_arriving_moves_on_to_the_nearest(client):
    for spot in ("50 10 Far", "50 45 Near", "Nagrand 50 50 Elsewhere", "50 60 First"):
        slash(client, spot)
    assert look(client)[1] == "First" and client.world.pin.position.y == 0.6
    walk(client, 4405, 4500)
    assert "Arrived at First" in client.w.chat[len(client.w.chat)]
    assert look(client)[1] == "Near" and client.world.pin.position.y == 0.45
    walk(client, 4550, 4500)
    walk(client, 4900, 4500)
    # The last one is on another continent, so there's no direction to show.
    assert look(client) == (None, "Elsewhere", "Nagrand")
    slash(client, "clear")
    assert look(client) is None and client.world.pin is None


def test_dungeons_hide_the_arrow(client):
    slash(client, "50 10")
    client.do("world.at, world.facing = nil, nil")
    assert look(client) == (None, "Elwynn Forest", "Not reachable from here")


def test_arrow_follows_the_games_own_pin(client):
    pin = "W.env.C_Map.SetUserWaypoint(W.env.UiMapPoint.CreateFromCoordinates(1, 0.5, %s))"
    client.do(pin % 0.1)
    assert look(client) == (0, "Map pin", "400 yards")
    client.do(pin % 0.3)   # moved, not added
    assert look(client) == (0, "Map pin", "200 yards") and len(client.ns.db.waypoints["Player-1-0001"]) == 1
    # A loading screen that loses the pin doesn't lose the waypoint...
    client.do("W.env.C_Map.ClearUserWaypoint()")
    assert look(client)[1] == "Map pin"
    client.w.Fire("PLAYER_ENTERING_WORLD")
    assert client.world.pin is not None
    # ...but removing it on the map does.
    client.do("W.env.WorldMapFrame.shown = true W.env.C_Map.ClearUserWaypoint()")
    assert look(client) is None


def test_a_tracked_quest_is_left_alone(client):
    client.world.tracking = "quest"
    slash(client, "50 10")
    assert client.world.tracking == "quest" and client.world.pin is not None


def test_places_without_a_game_pin_still_get_an_arrow(client):
    slash(client, "#4 50 10 Inside")
    assert client.world.pin is None and look(client)[1] == "Inside"


def test_pasting_a_list(client):
    client.ns.Way("paste")
    client.do("local d = W.env.RetinueDialog d.box:SetText('/way 50 10 A\\n\\nway nonsense\\r\\n50 40 B\\n') d.accept.scripts.OnClick()")
    assert "Added 2 waypoints. 1 lines" in client.w.chat[len(client.w.chat)]
    assert look(client)[1] == "B"


def test_arrow_menu(client):
    slash(client, "50 10 A")
    slash(client, "50 90 B")
    client.do("W.env.RetinueArrow.scripts.OnClick(W.env.RetinueArrow)")
    menu = {m.text: m.run for m in client.w.menu.values()}
    menu["A (Elwynn Forest, 50.0, 10.0)"]()
    assert look(client)[1] == "A"
    menu["Remove this one"]()
    assert look(client)[1] == "B"
    menu["Remove all"]()
    assert look(client) is None


def test_waypoints_are_kept_per_character(client):
    slash(client, "50 10 Mine")
    d = alt(client).login()
    assert look(d) is None
    e = alt(d, guid="Player-1-0001", name="Aldra").login()
    assert look(e)[1] == "Mine"
    e.do("ns.options.waypoints = false ns.UpdateWaypoints()")
    assert look(e) is None and "switched off" in slash(e, "50 50")
    e.do("ns.options.waypoints = true ns.UpdateWaypoints()")
    assert look(e)[1] == "Mine"
    assert "Mine" not in e.ns.Export()
    assert d.problems() == e.problems() == ({}, {})


BORIN = """world.units.mouseover = { guid = 'Player-1-0002', name = 'Borin', class = 'WARRIOR', className = 'Warrior', level = 90, guild = 'Night Watch', rank = 'Officer',
    health = 150, ilvl = 301.6, score = 2150, mount = 20, speed = 14, afk = true, grouped = true, map = 2 }"""
BORIN_LINES = "{ { 'Sir Borin', 2 }, { 'Night Watch' }, { 'Level 90 Dwarf', 47 }, { 'Fury Warrior' } }"


def point(c, unit="mouseover", lines=BORIN_LINES):
    c.do(f"W.PointAt('{unit}', {lines})")
    return tip(c)


def tip(c):
    strip = c.lua.eval("function(s) return (s:gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '')) end")
    return [strip(line[1]) for line in c.env.GameTooltip.lines.values()]


def watch(c, seconds=1):
    """Keeps pointing at the same unit for a while."""
    c.w.Advance(seconds)
    c.do("W.env.GameTooltip.scripts.OnUpdate(W.env.GameTooltip, 1)")
    return tip(c)


def test_player_tooltip(client):
    client.do(BORIN + " world.have[20] = 'mount' W.calls = {}")
    lines = point(client)
    assert lines == ["Sir Borin <Away>", "<Night Watch> Officer", "Level 90 Dwarf", "Fury Warrior", "Note: Main tank", "Mythic+ rating: 2150",
                     "Location: Nagrand", "Mount: Mount (you have it)", "Speed: 200%"]
    warrior = [0.78, 0.61, 0.43]
    ink = client.eval("function(x) return x.ink end")
    assert list(ink(client.env.GameTooltipTextLeft1).values()) == list(ink(client.env.GameTooltipTextLeft4).values()) == warrior
    assert list(client.env.GameTooltip.NineSlice.ink.values()) == list(client.env.GameTooltipStatusBar.bar.values()) == warrior
    # The item level comes from the server a moment later.
    watch(client)
    assert list(client.w.calls.values()) == ["inspect mouseover"]
    client.w.Fire("INSPECT_READY", "Player-1-0002")
    assert tip(client)[-1] == "Item level: 302"
    assert "150 / 200  (75%)" in [w.text for w in client.env.GameTooltipStatusBar.children.values()]
    # It's remembered, so pointing again shows it at once without asking again.
    assert "Item level: 302" in point(client)
    watch(client, 5)
    assert len(client.w.calls) == 1
    # The next tooltip starts with the game's own colours.
    client.do("W.env.GameTooltip.scripts.OnTooltipCleared(W.env.GameTooltip)")
    assert list(client.env.GameTooltip.NineSlice.ink.values()) == [0.9, 0.9, 0.9]


def test_tooltip_follows_the_target(client):
    client.do("""world.units.mouseover = { guid = 'Creature-1', name = 'Ogre', level = 92, enemy = true, health = 10 }
        world.group = 3 world.units.party1 = { guid = 'P1', name = 'Cara', class = 'MAGE' } world.units.party1target = { guid = 'Creature-1', name = 'Ogre' }
        world.units.party2 = { guid = 'P2', name = 'Dorn', class = 'MAGE' }""")
    assert point(client, lines="{ { 'Ogre', 2 }, { 'Level 92 Elite', 47 } }") == ["Ogre", "Level 92 Elite", "Targeted by: Cara"]
    assert "|cffffff0092|r" in client.eval("W.env.GameTooltip.lines[2][1]")   # coloured by difficulty
    client.do("world.units.mouseovertarget = { guid = world.guid, name = 'Aldra', class = 'MAGE' }")
    assert watch(client)[-1] == "Target: <You>"
    client.do("world.units.mouseovertarget = { guid = 'P2', name = 'Dorn', class = 'MAGE' }")
    assert watch(client)[-1] == "Target: Dorn"
    client.do("world.units.mouseovertarget = nil world.units.party1target = nil")
    assert watch(client)[2:] == ["Targeted by: none", "Target: none"]


def test_hidden_units_keep_the_games_tooltip(client):
    """In some fights names are secret. Reading one is an error, which the simulation copies."""
    client.do(BORIN + """ world.secret = newproxy(true)
        local u = world.units.mouseover
        u.hidden, u.name, u.class, u.className, u.guid = true, world.secret, world.secret, world.secret, world.secret""".replace("newproxy(true)", "{}"))
    assert point(client) == ["Sir Borin", "Night Watch", "Level 90 Dwarf", "Fury Warrior"]
    assert len(watch(client)) == 4
    # Someone else whose target is hidden
    client.do(BORIN + " world.units.mouseovertarget = { guid = world.secret, name = world.secret, hidden = true }")
    assert "Target: hidden by the game" in point(client)


def test_inspecting_is_polite(client):
    client.do(BORIN + " W.calls = {} world.combat = true")
    point(client)
    watch(client, 3)
    client.do("world.combat = false W.env.InspectFrame = { IsShown = function() return true end }")
    point(client)
    watch(client, 3)
    client.do("W.env.InspectFrame = nil")
    point(client)
    client.do("W.env.GameTooltip.scripts.OnTooltipCleared(W.env.GameTooltip)")   # only passing over
    client.w.Advance(3)
    assert len(client.w.calls) == 0


def test_unit_tooltips_can_be_off_and_yield_to_tiptac(client):
    client.do(BORIN + " ns.options.unitTooltips = false")
    assert point(client) == ["Sir Borin", "Night Watch", "Level 90 Dwarf", "Fury Warrior"]
    client.do("ns.options.unitTooltips = true world.tiptac = true")
    assert len(point(client)) == 4


def fail(c, message, stack="", count=1, kind=0):
    """What the game does with an error: adds it to its own list."""
    c.do(f"table.insert(world.errors, {{ message = {message}, stack = '{stack}', locals = 'x = |cff000000y|r', time = 'Today', count = {count}, messageType = {kind} }})")


PAWN = "'Interface/AddOns/Pawn/Pawn.lua:10: attempt to index nil'"


def test_errors_are_logged(client):
    assert client.rows("errors") == []
    client.w.Advance(1)
    assert client.env.RetinueWindow.empty.text == "No errors. That's good news."
    client.do("world.secret = 'secret'")
    fail(client, PAWN, count=3)
    fail(client, "'bad argument'", "[Interface/AddOns/Blizzard_Menu/Menu.lua]:1 [Interface/AddOns/RareScanner/Core.lua]:5")
    fail(client, "'Interface/AddOns/Blizzard_Menu/Menu.lua:2: oops'")
    fail(client, "'old thing'", kind=1)
    fail(client, "world.secret")
    client.w.Fire("ADDON_ACTION_BLOCKED", "Pawn", "Cast()")
    client.w.Fire("ADDON_ACTION_BLOCKED", "Pawn", "Cast()")
    client.w.Advance(4)
    rows = client.rows("errors")
    assert [(r[0], r[2]) for r in rows[:-1]] == [("The game", "1"), ("The game", "1"), ("The game", "1"), ("RareScanner", "1"), ("Pawn", "3"), ("Pawn", "2")]
    assert rows[0][1] == "(hidden by the game)" and rows[1][1] == "Warning: old thing" and "Cast()" in rows[5][1]
    said = [line for line in client.w.chat.values() if "had an error" in line]
    assert len(said) == 3   # once for each of Pawn, RareScanner and the game
    assert client.env.RetinueMinimapButton.mark.shown
    # The whole error, with colour codes shown as text
    client.do("local rows = ns.VisibleRows() rows[5].click()")
    text = client.env.RetinueDialog.box.text
    assert text.startswith("Interface/AddOns/Pawn/Pawn.lua:10") and "x = ||cff000000y||r" in text


def test_errors_are_kept_between_sessions_and_can_be_cleared(client):
    fail(client, PAWN)
    client.logout()
    saved = client.w.serialize(client.env["RetinueErrors"])
    d = Client()
    d.env["RetinueErrors"] = d.w.deserialize(saved)
    d.login()
    assert [r[0] for r in d.rows("errors")] == ["Pawn", "Clear the log"]
    assert not d.env.RetinueMinimapButton.mark.shown   # an old error isn't news
    fail(d, PAWN)
    d.logout()
    assert len(d.env["RetinueErrors"]) == 1   # the same error isn't kept twice
    d.do("ns.ClearErrors()")
    assert d.rows("errors") == []
    fail(d, "'Interface/AddOns/Pawn/Pawn.lua:99: another'")
    d.w.Advance(4)
    assert len(d.rows("errors")) == 2
    assert d.problems() == ({}, {})


def test_errors_before_retinue_loads_are_found():
    c = Client()
    fail(c, PAWN)
    c.login()
    c.w.Advance(4)
    assert c.rows("errors")[0][0] == "Pawn"


def test_error_notices_can_be_off(client):
    client.do("ns.options.errorNotices = false")
    fail(client, PAWN)
    client.w.Advance(4)
    assert not any("had an error" in line for line in client.w.chat.values())
    assert not client.env.RetinueMinimapButton.mark.shown and len(client.rows("errors")) == 2


def test_report_includes_only_retinues_own_errors(client):
    fail(client, PAWN)
    fail(client, "'Interface/AddOns/Retinue/Units.lua:5: oops'", count=2)
    report = client.ns.Report()
    assert "uncaught (2): Interface/AddOns/Retinue/Units.lua:5: oops" in report and "Pawn" not in report


def test_item_appearances(client):
    client.do("""world.looks = { [501] = { 1, 10 }, [502] = { 1, 11 }, [503] = { 2, 12 }, [504] = { 3, 99 }, [505] = { 4, 14 }, heroic = { 5, 15 } }
        world.sources = { { 10, 11 }, { 12 }, { 99 }, { 14 }, { 15 } } world.have.look10 = true world.have.look15 = true""")

    def lines(item, link="nil", game="nil"):
        client.do(f"W.env.GameTooltip.lines = {{}} W.ItemTooltip(W.env.GameTooltip, {item}, {link}, {game})")
        return [line for line in tip(client) if "ppearance" in line]
    assert lines(501) == ["Appearance collected"]
    assert lines(502) == ["Appearance collected from another item"]
    assert lines(503) == ["Appearance not collected (this character can't)"]
    assert lines(504) == []   # nobody can collect it
    assert lines(505) == ["Appearance not collected"]
    assert lines(505, "'heroic'") == ["Appearance collected"]   # the difficulty you're looking at
    assert lines(777) == []   # not something you wear
    assert lines(505, game='"You haven\'t collected this appearance"') == []   # the game already says so
    client.do("ns.options.tooltipAppearance = false")
    assert lines(501) == []


def test_item_level_is_not_shown_twice(client):
    """TipTacTalents works without TipTac, and has its own item level line."""
    client.do(BORIN + " W.calls = {} world.tiptalents = true")
    lines = point(client)
    assert "Mythic+ rating: 2150" in lines and not any("Item level" in line for line in lines)
    watch(client, 3)
    assert len(client.w.calls) == 0


def test_restricted_health_is_left_out(client):
    client.do(BORIN + " world.units.mouseover.health = nil")
    point(client)
    watch(client)
    assert all(not w.text for w in client.env.GameTooltipStatusBar.children.values())


def test_tomtom_keeps_its_command():
    c = Client()
    c.world.tomtom = True
    c.login()
    assert c.env.SlashCmdList.RETINUEWAY is None
    c.env.SlashCmdList.RETINUE("way 50 10 Both")
    assert look(c)[1] == "Both"


def test_a_broken_helper_is_reported_and_contained():
    c = Client().login()
    c.do("ns.options.autoSell, ns.options.autoRepair = true, 'own' world.junk = 'boom' world.damage = 10")
    c.w.Fire("MERCHANT_SHOW")
    c.w.Advance(2)
    assert "repair own" in list(c.w.calls.values())   # the next helper still ran
    assert "\njunk: " in c.ns.Report()


def test_options_step_through_their_choices(client):
    for label, key, values in (("Repair", "autoRepair", ["own", "guild", "off"]), ("Position", "tooltipPosition", ["world", "all", "game"])):
        for value in values:
            client.ns.Open("options", "")
            client.do("local rows = ns.VisibleRows() for _, r in ipairs(rows) do if r[1] == '%s' then r.click() end end" % label)
            assert client.ns.options[key] == value


# --- What gets recorded

def test_login_records_the_character(client):
    me = client.ns.me
    assert (me.name, me.realm, me["class"], me.level, me.money) == ("Aldra", "Stormrage", "MAGE", 85, 12345678)
    assert me.played >= 360000 and me.spec == "Fire"
    assert me.store.bags["items"][2589] == 20
    assert me.store.bags.free == 37 and me.store.bags.size == 40
    assert me.gear[16].ilvl == 260
    assert me.currencies[3316] == 750
    assert me.locks[1].name == "The Voidspire" and me.locks[2].name == "Old Ironjaw" and len(me.locks) == 2
    # Printing /played to chat is suppressed, then restored.
    assert client.env.ChatFrame1.events.TIME_PLAYED_MSG


def test_bank_is_only_read_while_open(client):
    client.do("world.bags[6] = { [1] = { 2592, 40 } } world.bags[15] = { [1] = { 10050, 2 } }")
    client.w.Fire("BAG_UPDATE_DELAYED")
    client.w.Advance(1)
    assert client.ns.me.store.bank is None
    client.w.Visit("Banker")
    assert client.ns.me.store.bank["items"][2592] == 40
    assert client.ns.db.banks.warband.store.bank["items"][10050] == 2
    assert client.ns.db.banks.warband.money == 5000000
    # Leaving the bank must not wipe it.
    client.w.Fire("BAG_UPDATE_DELAYED")
    client.w.Advance(1)
    assert client.ns.me.store.bank["items"][2592] == 40


def test_mail(client):
    client.do("""world.inbox = {
        { sender = "Auction House", subject = "Sold", money = 5000, cod = 0, days = 2.5, items = { { 2592, 10 }, { 2592, 5 } } },
        { sender = "Stranger", subject = "Buy this", money = 0, cod = 900, days = 1, items = { { 19019, 1 } } } } world.inboxTotal = 60""")
    client.w.Visit("MailInfo", lambda: client.w.Fire("MAIL_INBOX_UPDATE"))
    me = client.ns.me
    assert me.store.mail["items"][2592] == 15
    assert me.store.mail["items"][19019] is None      # unpaid cash on delivery isn't yours
    assert me.mailWaiting == 58
    rows = client.rows("timers", search="mail")
    assert len(rows) == 2 and rows[0][2] == "Buy this"   # soonest first
    client.ns.PrintAlerts(True)
    assert any("Mail running out" in line for line in client.w.chat.values())


def test_visiting_a_mailbox_before_it_loads_keeps_old_mail(client):
    client.do("world.inbox = { { sender = 'x', subject = 'y', money = 0, cod = 0, days = 20, items = { { 2592, 1 } } } }")
    client.w.Visit("MailInfo", lambda: client.w.Fire("MAIL_INBOX_UPDATE"))
    client.do("world.inbox = {}")
    client.w.Visit("MailInfo")
    assert client.ns.me.store.mail["items"][2592] == 1


def test_mail_to_your_own_character(client):
    d = alt(client).login()
    d.do("world.sending = { { 2589, 7 } }")
    d.env.SendMail("aldra", "cloth")
    d.w.Fire("MAIL_SEND_SUCCESS")
    assert d.eval("db.chars['Player-1-0001'].store.mail.items[2589]") == 7
    d.env.SendMail("someone else", "cloth")
    d.w.Fire("MAIL_SEND_SUCCESS")
    assert d.eval("#db.chars['Player-1-0001'].mail") == 1
    assert d.problems() == ({}, {})


def test_auctions(client):
    client.do("world.auctions = { { 2592, 20, 30000 }, { 10050, 1, 99999, sold = true } }")
    client.w.Visit("Auctioneer", lambda: client.w.Fire("OWNED_AUCTIONS_UPDATED"))
    me = client.ns.me
    assert me.store.auctions["items"][2592] == 20 and me.store.auctions["items"][10050] is None
    rows = client.rows("timers", search="auction")
    assert len(rows) == 2 and any("Sold" in r[3] for r in rows)


def test_guild_bank_keeps_tabs_that_have_not_arrived(client):
    client.w.Visit("GuildBanker")
    bank = client.eval("db.banks['guild:Night Watch-Stormrage']")
    assert bank.store.tab1["items"][2589] == 200 and bank.money == 123456789
    assert list(client.w.calls.values()) == ["query2"]
    client.do("world.guildbank[2] = { [1] = { 2592, 3 } }")
    client.w.Visit("GuildBanker")
    client.do("world.guildbank[2] = nil")
    client.w.Visit("GuildBanker")
    assert bank.store.tab2["items"][2592] == 3


def test_collapsed_headings_do_not_lose_data(client):
    client.do("world.currencies = { { name = 'Midnight', header = true, collapsed = true } } world.factions = { { name = 'Midnight', header = true, collapsed = true } }")
    for event in ("CURRENCY_DISPLAY_UPDATE", "UPDATE_FACTION"):
        client.w.Fire(event)
    client.w.Advance(1)
    me = client.ns.me
    assert me.currencies[3316] == 750 and me.reps[2640]
    client.do("world.currencies[1].collapsed = false")
    client.w.Fire("CURRENCY_DISPLAY_UPDATE")
    client.w.Advance(1)
    assert me.currencies[3316] is None


def test_quests_from_older_versions_are_removed(client):
    client.do("ns.me.quests = { [100] = { title = 'A Light in the Dark' } } db.chars.other = { name = 'Borin', quests = {} }")
    c = Client(client.logout()).login()
    assert c.ns.me.quests is None and c.eval("db.chars.other.quests") is None
    assert c.ns.views.quests is None and "quests" not in c.ns.Report()


def test_only_transferable_currencies_are_kept(client):
    scan = "W.Fire('CURRENCY_DISPLAY_UPDATE') W.Advance(1)"
    # Shared by the whole account, so never recorded.
    assert client.ns.db.currencies[9] is None and client.ns.me.currencies[9] is None
    # Left over from an earlier version, on this character and another.
    client.do("""db.currencies[50] = { name = 'Old Token' } ns.me.currencies[50] = 4
        db.chars.other = { name = 'Borin', level = 80, currencies = { [50] = 7, [3316] = 20 } } world.fixed[50] = true""")
    # An empty list may only mean the game hasn't loaded it.
    client.do("saved = world.currencies world.currencies = {} " + scan)
    assert client.ns.db.currencies[50] is not None
    client.do("world.currencies = saved " + scan)
    other = client.ns.db.chars.other.currencies
    assert client.ns.db.currencies[50] is None and client.ns.me.currencies[50] is None and other[50] is None
    assert other[3316] == 20
    assert [r[:2] for r in client.rows("currencies")] == [["Voidlight Marl", "770"]]


def test_reputations(client):
    reps = client.ns.me.reps
    assert reps[2640].label == "Good Friend"
    rows = {r[0]: r for r in client.rows("reputations")}
    assert rows["Silvermoon Court"][1] == "Renown 14"


def lines(c):
    """What the open page shows, line by line: # for headings, indented by depth."""
    c.w.Advance(1)
    strip = re.compile(r"\|c[0-9a-f]{8}|\|r|\|H.*?\|h|\|h|\|cnIQ\d:")
    out = []
    for line in c.env.RetinueWindow.list.data.values():
        if line.heading:
            out.append("# " + strip.sub("", line.heading))
        else:
            cells = [line.row[i] for i in range(1, len(line.row) + 1)]
            cells = [x if isinstance(x, (str, int, float)) or x is None else x[1] for x in cells]
            out.append("  " * line.depth + " | ".join(strip.sub("", str(x)) for x in cells if x not in (None, "")))
    return out


def press(c, number, button="LeftButton"):
    """Clicks a line of the open page, without Shift held."""
    c.do(f"local b = W.DrawList(W.env.RetinueWindow.list, 500)[{number}] local old = W.env.IsModifiedClick "
         f"W.env.IsModifiedClick = function() return false end b.scripts.OnEnter(b) b.scripts.OnClick(b, '{button}') W.env.IsModifiedClick = old")
    c.w.Advance(1)


def open_profession(c):
    c.w.Fire("TRADE_SKILL_LIST_UPDATE")
    c.w.Advance(1)


def test_professions_and_recipes(client):
    profs = client.ns.me.profs
    assert profs.Tailoring.rank == 80 and profs.Tailoring.primary and profs.Cooking
    open_profession(client)
    assert client.ns.me.recipes.Tailoring[12065]
    assert client.ns.me.recipes.Tailoring[18405] is None
    assert client.eval("db.recipes[12065].item") == 10050
    assert client.rows("professions", mode="Known recipes")[0] == ["Mageweave Bag", "Aldra"]
    assert len(client.rows("timers", search="cooldown")) >= 1
    assert "Crafted by Aldra" in client.tooltip(10050)
    missing = client.rows("professions", mode="Missing recipes")
    assert [r[0] for r in missing] == ["Runecloth Bag"] and "Aldra" in missing[0][1]
    assert "Not known by Aldra" in client.tooltip(14468)
    client.rows("professions", search="tailoring", mode="Skills")
    assert lines(client) == ["# Main professions  1", "Tailoring  1 character | Best 80"]
    press(client, 2)
    assert lines(client)[2] == "  Aldra | 80 / 100 | 1 | 400 / 1000"
    press(client, 3)
    assert lines(client)[3] == "    Midnight | 80 / 100 | 1"
    press(client, 2)
    assert len(lines(client)) == 2


def test_recipes_open_to_their_materials(client):
    client.do("""
        local function slot(n, required, ...) local list = {} for i, id in ipairs({ ... }) do list[i] = { itemID = id } end return { required = required, quantityRequired = n, reagents = list } end
        world.recipes[2].mats = { slot(5, true, 2589, 2592), slot(3, true, 7146), slot(1, false, 19019) }
        world.recipes[3] = { id = 77, name = "Ancient Robe", item = 14046, learned = true, tier = "Classic" }""")
    open_profession(client)
    client.rows("professions", search="tailoring")
    for row in (2, 3, 4, 5):
        press(client, row)
    # Qualities count together, and the optional part is left out.
    assert lines(client)[3:] == ["    Midnight | 80 / 100 | 1", "      Mageweave Bag", "        Linen Cloth | 5 needed | 20 owned", "        The Scarlet Key | 3 needed | 0 owned", "    Classic | 1"]
    # Expand all stops short of the recipes, which can run to thousands.
    client.ns.Open("professions", "")
    client.do("local w = W.env.RetinueWindow w.expand.scripts.OnClick(w.expand)")
    assert "    Classic | 1" in lines(client) and "      Ancient Robe" not in lines(client)
    client.do("local w = W.env.RetinueWindow w.expand.scripts.OnClick(w.expand)")
    client.rows("professions", search="tailoring")
    for row in (2, 3, 4, 5):
        press(client, row)
    client.do("world.bags[1][6] = { 7146, 7 } W.Fire('BAG_UPDATE_DELAYED') W.Advance(1)")
    assert lines(client)[4] == "      Mageweave Bag | Materials for 2"
    # They travel with an export
    d = Client()
    d.world.guid = "Player-1-0999"
    d.login()
    assert d.ns.Import(client.ns.Export(), "Other") == 1
    assert d.eval("db.recipes[12065].tier") == "Midnight" and d.eval("db.recipes[12065].mats[1].n") == 5


def test_recipes_from_older_versions_are_filled_in(client):
    client.do("world.recipes[2].mats = { { required = true, quantityRequired = 2, reagents = { { itemID = 2589 } } } }")
    open_profession(client)
    client.do("local r = db.recipes[12065] r.tier, r.mats = nil, nil ns.Touch()")
    client.rows("professions", search="tailoring")
    press(client, 2)
    press(client, 3)
    assert lines(client)[3:] == ["    Midnight | 80 / 100", "    Recipes | 1"]
    press(client, 5)
    assert lines(client)[5] == "      Mageweave Bag"
    open_profession(client)
    assert lines(client)[3:] == ["    Midnight | 80 / 100 | 1"] and client.eval("db.recipes[12065].mats[1][1]") == 2589


def test_professions_not_loaded_yet_does_not_erase_them(client):
    open_profession(client)
    client.do("W.realProfessions = W.env.GetProfessions W.env.GetProfessions = function() end")
    client.w.Fire("SKILL_LINES_CHANGED")
    client.w.Advance(1)
    assert client.ns.me.recipes.Tailoring[12065]
    # Really dropping one profession does clear it.
    client.do("W.env.GetProfessions = function() return nil, nil, nil, 4, 5 end")
    client.w.Fire("SKILL_LINES_CHANGED")
    client.w.Advance(1)
    assert client.ns.me.recipes.Tailoring is None and client.ns.me.profs.Cooking


def test_someone_elses_linked_profession_is_ignored(client):
    client.world.linked = True
    open_profession(client)
    assert client.ns.me.recipes.Tailoring is None


def test_weekly(client):
    row = client.rows("weekly")[0]
    assert row[2] == "2/3" and row[4] == "+12  Windrunner Spire" and row[5] == "2150"
    # After the reset: the key is gone and the earned reward is waiting.
    d = alt(client).login()
    d.w.Advance(4 * 86400)
    d.do("ns.Touch()")
    row = next(r for r in d.rows("weekly") if r[0] == "Aldra")
    assert row[4] == "" and row[6] == "Waiting" and row[2] == ""
    assert d.problems() == ({}, {})


def code_for(spec, rest=""):
    """The start of an import string, packed the way Blizzard's ExportUtil.lua does it."""
    digits = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    bits = 2 + spec * 256          # 8 bits of version, then 16 of spec
    return "".join(digits[bits >> shift & 63] for shift in (0, 6, 12, 18)) + rest


def test_simulated_codes_match_blizzards_format(client):
    for build in client.world.loadouts.values():
        assert build.code.startswith(code_for(build.spec))


def test_talents_in_use(client):
    build = client.ns.me.build
    assert (build.specName, build.name, build.hero, build.code) == ("Fire", "Raid", "Sunfury", "C4DAactive")
    assert client.rows("talents") == [["Aldra", "Fire", "Sunfury"]]
    assert len(client.rows("talents", search="mage fire")) == 1
    press(client, 1)
    assert lines(client)[1:] == ["  Loadout | Raid", "  PvP talent | PvP 70", "  Import code | Click to copy"]
    press(client, 4)
    assert client.env.RetinueDialog.box.text == "C4DAactive"


def test_switching_spec_replaces_the_build(client):
    client.do("W.env.C_SpecializationInfo.GetSpecialization = function() return 3 end")
    client.w.Fire("PLAYER_SPECIALIZATION_CHANGED")
    client.w.Advance(1)
    assert client.ns.me.build is None            # the code is still the old spec's, so it isn't kept
    client.do("world.loadouts[900] = { spec = 63, code = 'C8DAnow' }")
    client.w.Fire("TRAIT_CONFIG_UPDATED", 900)
    client.w.Advance(1)
    assert client.ns.me.build.code == "C8DAnow" and client.ns.me.build.specName == "Frost"


def test_codes_from_an_older_patch_are_marked(client):
    client.do("ns.me.build.patch = 120105 ns.Touch()")
    client.rows("talents")
    press(client, 1)
    assert "older patch" in lines(client)[-1]


def test_loadouts_saved_by_earlier_builds_are_removed(client):
    client.do("""ns.me.build = nil ns.me.specPlaying = 62
        ns.me.builds = { spec62 = { spec = 62, specName = "Fire", code = "C4DAold" }, saved901 = { spec = 62, specName = "Fire", code = "x" } }""")
    d = alt(client).login()
    old = d.eval("db.chars['Player-1-0001']")
    assert old.builds is None and old.specPlaying is None and old.build.code == "C4DAold"
    assert d.problems() == ({}, {})


# --- What gets shown

def test_every_view_draws(client):
    client.w.Visit("GuildBanker")
    open_profession(client)
    shown = [v.key for v in client.ns.views.values() if v.key]
    for key in dict.fromkeys(shown):
        view = client.ns.views[key]
        modes = [m[1] for m in view.modes.values()] if view.modes else [None]
        for mode in modes:
            rows = client.rows(key, mode=mode)
            columns = view.columns
            if mode:
                columns = next(m for m in view.modes.values() if m[1] == mode).columns or columns
            assert all(len(r) == len(columns) for r in rows), key
            client.w.Advance(1)
            client.do("""local w = W.env.RetinueWindow
                for _, b in ipairs(W.DrawList(w.list, 20)) do if b.row then b.scripts.OnEnter(b) b.scripts.OnClick(b, 'RightButton') end end""")
    nav = sum(1 for b in client.env.RetinueWindow.nav.values() if b.shown)
    assert nav == 11


def test_totals_and_tooltip_across_characters(client):
    client.w.Visit("GuildBanker")
    d = alt(client).login()
    rows = d.rows("items", search="linen")
    assert rows[0][0] == "Linen Cloth" and rows[0][1] == "240"
    assert [r[0] for r in d.rows("items", search="linen borin")] == ["Linen Cloth"]
    assert d.rows("items", search="linen zzz") == []
    tip = d.tooltip(2589)
    assert "Aldra = Bags 20" in tip and "<Night Watch> = Tab 1 200" in tip and "Total = 240" in tip
    assert len(d.rows("characters")) == 2
    d.ns.options.tooltipCounts = False
    assert not any("Bags" in line for line in d.tooltip(2589))
    assert d.problems() == ({}, {})


def test_items_can_be_searched_when_the_game_has_not_cached_them(client):
    client.world.uncached = True
    assert client.rows("items", search="linen")[0][0] == "Linen Cloth"


def test_sorting_by_header_click(client):
    d = alt(client)
    d.world.money = 5
    d.login()
    d.rows("characters")
    d.do("local h = W.env.RetinueWindow.headers[5] h.scripts.OnClick(h)")
    assert [r[0] for r in d.rows("characters")] == ["Borin", "Aldra"]
    d.do("local h = W.env.RetinueWindow.headers[5] h.scripts.OnClick(h)")
    assert [r[0] for r in d.rows("characters")] == ["Aldra", "Borin"]


def test_rested_estimate_for_logged_out_characters(client):
    d = alt(client).login()
    d.w.Advance(8 * 3600)
    rested = d.eval("ns.Rested(db.chars['Player-1-0001'])")
    assert rested == pytest.approx(0.35, abs=0.01)      # 30% plus 5% for eight hours in an inn
    d.w.Advance(90 * 86400)
    assert d.eval("ns.Rested(db.chars['Player-1-0001'])") == 1.5


def test_filters_groups_hide_and_forget(client):
    d = alt(client, realm="Argent Dawn").login()
    assert {r[0] for r in d.rows("characters")} == {"Aldra", "Borin"}
    d.do("ns.options.scope = 'realm' ns.Touch()")
    assert [r[0] for r in d.rows("characters")] == ["Borin"]
    d.do("db.chars['Player-1-0001'].group = 'Bankers' ns.options.scope = 'group:Bankers' ns.Touch()")
    assert [r[0] for r in d.rows("characters")] == ["Aldra"]
    d.do("ns.options.scope = 'all' db.chars['Player-1-0001'].hidden = true ns.Touch()")
    assert [r[0] for r in d.rows("characters")] == ["Borin"]


def test_realm_is_shown_only_for_shared_names(client):
    d = alt(client, name="Aldra", realm="Argent Dawn").login()
    assert {r[0] for r in d.rows("characters")} == {"Aldra-Stormrage", "Aldra-Argent Dawn"}


def headings(c):
    c.w.Advance(1)
    return [d.heading.split("  ")[0] for d in c.env.RetinueWindow.list.data.values() if d.heading]


def test_currencies_and_reputations_are_grouped(client):
    client.do("""world.currencies = { { name = "Midnight", header = true }, { name = "Zeta", id = 1, n = 5 }, { name = "Legacy", header = true }, { name = "Alpha", id = 2, n = 5 } }""")
    client.w.Fire("CURRENCY_DISPLAY_UPDATE")
    client.w.Advance(1)
    # Another character has the headings in different places.
    client.do("db.currencies[3] = { name = 'Beta', group = 'Midnight', order = 40 } ns.me.currencies[3] = 1 ns.Touch()")
    assert [r[0] for r in client.rows("currencies")][:3] == ["Beta", "Zeta", "Alpha"]
    shown = headings(client)
    assert shown[:2] == ["Midnight", "Legacy"] and len(shown) == len(set(shown))
    client.do("local h = W.env.RetinueWindow.headers[2] h.scripts.OnClick(h)")
    shown = headings(client)
    assert len(shown) == len(set(shown))
    client.do("local b = W.DrawList(W.env.RetinueWindow.list, 5)[1] b.scripts.OnEnter(b) b.scripts.OnClick(b, 'LeftButton')")


def test_items_open_to_who_has_them_and_where(client):
    client.w.Visit("GuildBanker")
    d = alt(client).login()
    d.rows("items")
    assert lines(d) == ["# x  3"]                     # groups start closed
    press(d, 1)
    assert len(lines(d)) == 4
    number = next(i for i, text in enumerate(lines(d), 1) if text.startswith("Linen"))
    press(d, number)
    assert sorted(lines(d)[number:number + 3]) == ["  <Night Watch> | 200 | Tab 1 200", "  Aldra | 20 | Bags 20", "  Borin | 20 | Bags 20"]
    # A search looks inside closed groups.
    press(d, 1)
    assert len(lines(d)) == 1
    d.rows("items", search="linen")
    assert len(lines(d)) == 5
    assert d.problems() == ({}, {})


def test_gear_shows_the_lowest_piece_and_opens_to_all(client):
    client.do("world.gear[4] = 2589 world.items[2589].ilvl = 1 world.items[7146].ilvl = 200 world.gear[8] = 7146")
    client.w.Fire("PLAYER_EQUIPMENT_CHANGED")
    client.w.Advance(1)
    assert client.rows("gear")[0] == ["Aldra", "Fire", "258.4", "Feet  200"]
    press(client, 1)
    assert lines(client)[2] == "  Feet | [The Scarlet Key]   200"


def test_expand_and_collapse_all(client):
    client.w.Visit("GuildBanker")
    open_profession(client)
    for view in client.ns.views.values():
        if view.key and view.key != "options":
            client.rows(view.key)
            before = lines(client)
            client.do("local w = W.env.RetinueWindow if w.expand.shown then w.expand.scripts.OnClick(w.expand) end")
            opened = lines(client)
            assert len(opened) >= len(before)
            client.do("for _, b in ipairs(W.DrawList(W.env.RetinueWindow.list, 500)) do b.scripts.OnEnter(b) end")
            client.do("local w = W.env.RetinueWindow if w.expand.shown then w.expand.scripts.OnClick(w.expand) end")
            assert lines(client) == before, view.key


def test_older_expansions_start_closed(client):
    client.do("""world.currencies = { { name = "Midnight", header = true }, { name = "Zeta", id = 1, n = 5 }, { name = "Legacy", header = true }, { name = "Alpha", id = 2, n = 5 } }""")
    client.w.Fire("CURRENCY_DISPLAY_UPDATE")
    client.w.Advance(1)
    client.do("db.currencies[3316], db.currencies[9] = nil, nil")
    client.rows("currencies")
    assert lines(client) == ["# Midnight  1", "Zeta | 5 | Aldra", "# Legacy  1"]


def test_long_lists_of_owners_stay_short(client):
    client.do("for i = 1, 20 do db.chars['Player-9-' .. i] = { name = 'Alt' .. i, realm = 'R', class = 'MAGE', level = 1, store = { bags = { items = { [2589] = i } } } } end ns.Touch()")
    assert client.rows("items", search="linen")[0][2].endswith("+20 more")
    assert len(client.rows("items", search="linen alt7")) == 1


def test_forgetting_needs_confirmation(client):
    d = alt(client).login()
    d.rows("characters", search="aldra")
    script = """W.Advance(1) local w = W.env.RetinueWindow local b = W.DrawList(w.list, 5)[1] b.scripts.OnClick(b, 'RightButton')
        for _, m in ipairs(W.menu) do if m.text:find('Forget') then m.run() end end
        local dialog = W.env.RetinueDialog dialog.box:SetText('%s') dialog.accept.scripts.OnClick(dialog.accept)"""
    d.do(script % "no")
    assert d.eval("db.chars['Player-1-0001']")
    d.do(script % "forget")
    assert d.eval("db.chars['Player-1-0001']") is None


# --- Sharing

def test_export_and_import(client):
    open_profession(client)
    client.do("ns.me.group = 'Mains'")
    text = client.ns.Export()
    other = Client()
    other.world.guid, other.world.name = "Player-1-0099", "Corin"
    other.login()
    added = other.ns.Import(text)
    assert added == 1
    copy = other.eval("db.chars['Player-1-0001']")
    assert copy["from"] and copy.group is None and copy.store.bags["items"][2589] == 20
    assert len(other.rows("characters")) == 2
    assert len(other.rows("items", search="linen")) == 1
    other.ns.Import(other.ns.Export())       # your own characters are never overwritten
    assert other.ns.me["from"] is None
    assert other.problems() == ({}, {})


def test_export_leaves_out_hidden_characters_and_banks(client):
    client.do("world.guildbank[1][4] = { 7146, 1 }")
    client.w.Visit("GuildBanker")
    d = alt(client)
    d.do("world.bags[0][3] = { 10050, 1 }")
    d.login()
    d.do("ns.me.hidden = true")
    payload = base64.b64decode(d.ns.Export().removeprefix("RETINUE1:")).decode("latin-1")
    assert "Aldra" in payload and "Linen Cloth" in payload
    for private in ("Borin", "Mageweave Bag", "The Scarlet Key", "guild:"):
        assert private not in payload


@pytest.mark.parametrize("text", ["", "hello", "RETINUE1:", "RETINUE1:!!!!", "RETINUE1:aGVsbG8="])
def test_bad_imports_are_refused(text):
    c = Client().login()
    added, reason = c.ns.Import(text)
    assert added is None and reason


def test_import_drops_anything_unexpected():
    c = Client().login()
    cleaned = c.lua.eval("""function(ns) return ns.CleanCharacter({ name = "Eve|TInterface\\\\x:500|t", realm = "R", class = "MAGE", level = 10,
        money = 0 / 0, evil = true, hidden = true, store = { bags = { items = { [1] = 5, [2] = "x" } }, bank = "x", mail = {} },
        gear = { [1] = { link = "|cffffffff|Hitem:1::|h[Hat]|h|r", ilvl = 5 }, [2] = { ilvl = 5 }, [3] = { link = "|Tbad|t" } },
        mail = { { expires = 5, items = {} }, { subject = "no expiry" } } }) end""")(c.ns)
    assert "|" not in cleaned.name
    assert cleaned.money is None and cleaned.evil is None and cleaned.hidden is None
    assert dict(cleaned.store.bags["items"]) == {1: 5}
    assert cleaned.store.bank is None and cleaned.store.mail is None
    assert cleaned.gear[1].link.startswith("|c") and cleaned.gear[2] is None and "|" not in cleaned.gear[3].link
    assert len(cleaned.mail) == 1
    assert c.lua.eval("function(ns) return ns.CleanCharacter({ name = 'x' }) end")(c.ns) is None


def test_a_minimal_import_shows_in_every_view():
    c = Client().login()
    c.do("db.chars['Player-1-0050'] = ns.CleanCharacter({ name = 'Bare', realm = 'R', class = 'NOPE', level = 1 }) ns.Touch()")
    for view in c.ns.views.values():
        if view.key:
            c.rows(view.key)
            c.w.Advance(1)
            c.do("for _, b in ipairs(W.DrawList(W.env.RetinueWindow.list, 20)) do if b.row then b.scripts.OnEnter(b) end end")
    assert c.problems() == ({}, {})


def test_schema_covers_everything_recorded(client):
    """Share.lua's schema is the documentation of the database, so it must not fall behind."""
    client.do("world.inbox = { { sender = 'x', subject = 'y', money = 0, cod = 0, days = 20, items = { { 2592, 1 } } } } world.auctions = { { 2592, 20, 30000 } }")
    client.w.Visit("Banker")
    client.w.Visit("MailInfo", lambda: client.w.Fire("MAIL_INBOX_UPDATE"))
    client.w.Visit("Auctioneer", lambda: client.w.Fire("OWNED_AUCTIONS_UPDATED"))
    open_profession(client)
    lost = client.lua.eval("""function(ns)
        local lost = {}
        local function compare(a, b, path)
            for k, v in pairs(a) do
                if b[k] == nil then lost[#lost + 1] = path .. "." .. tostring(k)
                elseif type(v) == "table" then compare(v, b[k], path .. "." .. tostring(k)) end
            end
        end
        compare(ns.me, ns.CleanCharacter(ns.me), "character")
        return table.concat(lost, " ")
    end""")(client.ns)
    assert set(lost.split()) <= {"character.guid"}


# --- Robustness

def test_nothing_is_collected_in_combat(client):
    client.world.combat = True
    client.world.money = 1
    client.w.Fire("PLAYER_MONEY")
    client.w.Advance(5)
    assert client.ns.me.money == 12345678
    client.world.combat = False
    client.w.Fire("PLAYER_REGEN_ENABLED")
    assert client.ns.me.money == 1


def test_one_broken_collector_does_not_stop_the_rest():
    c = Client()
    c.do("W.env.GetInventoryItemLink = function() error('changed in a patch') end")
    c.login()
    assert c.ns.me.money == 12345678 and c.ns.me.store.bags
    assert "changed in a patch" in c.ns.Report()


def test_secret_values_are_left_alone():
    c = Client()
    c.world.secret = "Player-1-0001"
    c.login()
    assert c.ns.me is None
    c.world.secret = None
    c.w.Advance(6)
    assert c.ns.me.name == "Aldra"
    c.world.secret = 2589
    assert c.tooltip(2589) == []


def test_report_holds_no_names(client):
    report = client.ns.Report()
    for private in ("Aldra", "Stormrage", "Night Watch", "Player-"):
        assert private not in report


def test_report_tells_worked_from_never_ran(client):
    assert "bags: ok" in client.ns.Report() and "bank: not run since login" in client.ns.Report()
    client.do("world.bags[6] = { [1] = { 2592, 40 } }")
    client.w.Visit("Banker")
    assert "bank: ok" in client.ns.Report()


def test_report_includes_tooltip_and_export_errors():
    c = Client().login()
    c.do("ns.CountItem = function() error('tooltip broke') end W.env.C_EncodingUtil.CompressString = function() error('export broke') end")
    c.tooltip(2589)
    c.ns.ShowExport()
    assert "tooltip broke" in c.ns.Report() and "export broke" in c.ns.Report()


def test_minimap_tooltip_is_just_the_name_and_count(client):
    d = alt(client, realm="Argent Dawn").login()
    d.do("ns.options.scope = 'realm' ns.Touch() local b = W.env.RetinueMinimapButton W.env.GameTooltip.lines = {} b.scripts.OnEnter(b)")
    assert [line[1] for line in d.env.GameTooltip.lines.values()] == ["Retinue", "2 characters"]


def test_commands(client):
    slash = client.env.SlashCmdList.RETINUE
    for text in ("", "", "linen", "options", "help", "alerts", "export", "import", "report"):
        slash(text)
        client.w.Advance(1)
    client.env.Retinue_OnCompartmentClick()


# --- The package

def test_every_file_is_listed():
    assert sorted(FILES) == sorted(p.name for p in ADDON.glob("*.lua"))


def test_api_list_is_up_to_date():
    """Fails when the code uses a game function that update_api.py hasn't checked yet."""
    names, _ = update_api.names_used()
    known = set(API["names"])
    namespaced = {n for n in names if re.match(r"(C_\w+|Enum|MenuUtil|ScrollUtil|TooltipDataProcessor)\.\w+", n) and n.count(".") >= 1}
    leaf = {n for n in namespaced if not any(o.startswith(n + ".") for o in namespaced)}
    assert sorted(leaf - known) == []


def test_no_network_or_addon_messages():
    """PRIVACY.md promises this."""
    code = "".join(p.read_text(encoding="utf-8") for p in ADDON.glob("*.lua"))
    for banned in ("SendAddonMessage", "SendChatMessage", "BNSend", "JoinChannel", "loadstring", "RunScript"):
        assert banned not in code
