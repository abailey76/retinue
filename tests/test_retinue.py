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


def rep(c, value, faction=2650):
    """Sets a faction's standing and lets Retinue notice."""
    c.do(f"for _, f in ipairs(world.factions) do if f.id == {faction} then f.value = {value} end end W.Fire('UPDATE_FACTION') W.Advance(1)")


def gained(c):
    return {r[0]: r[1:] for r in c.rows("reputations", mode="Gained")}


@pytest.fixture
def factions(client):
    client.do("table.insert(world.factions, { name = 'Ravens', id = 2650, value = 100 }) table.insert(world.factions, { name = 'Shared', id = 2651, value = 100, wide = true })"
              "table.insert(world.factions, { name = 'Paragons', id = 2700, value = 0 }) W.Fire('UPDATE_FACTION') W.Advance(1)")
    return client


def test_reputation_gained_each_day(factions):
    c = factions
    assert gained(c) == {}   # the first look is only a starting point
    rep(c, 350)
    rep(c, 400)
    assert gained(c)["Ravens"] == ["+300", "", "+300", "Aldra"]
    c.w.Advance(86400)
    rep(c, 390)
    assert gained(c)["Ravens"] == ["-10", "+300", "+290", "Aldra"]
    c.w.Advance(86400 * 6)
    rep(c, 391)
    assert gained(c)["Ravens"] == ["+1", "", "-9", "Aldra"]
    c.w.Advance(86400 * 8)
    rep(c, 392)
    assert gained(c)["Ravens"] == ["+1", "", "+1", "Aldra"] and len(list(c.ns.me.repDays)) == 1
    c.rows("reputations", mode="Gained")
    press(c, 1)
    assert lines(c)[1] == "  Aldra | +1 | +1"


def opened(c, name):
    """What a faction opens to on the Reputations page."""
    c.rows("reputations", search=name, mode="Standing")
    at = next(i for i, text in enumerate(lines(c), 1) if text.startswith(name))
    press(c, at)
    found = lines(c)[at:]
    press(c, at)
    return [x.strip() for x in found]


def test_how_to_raise_a_reputation(factions):
    c = factions
    c.do("""table.insert(world.factions, { name = "Magisters", id = 2711, value = 100, wide = true })
        world.tasks = { [1] = { { questID = 801, mapID = 1, x = 0.4, y = 0.6 }, { questID = 802, mapID = 1, x = 0.1, y = 0.1 } }, [2] = { { questID = 801, mapID = 1, x = 0.4, y = 0.6 } } }
        world.taskRep = { [801] = 2711, [802] = 5 } W.Fire('UPDATE_FACTION') W.Advance(1)""")
    shown = opened(c, "Magisters")
    assert any("Saltheril's Soiree" in x and x.startswith("How to raise it") for x in shown)
    assert [x for x in shown if "Task" in x] == ["World quests now | Task 801  Elwynn Forest  1h 30m left"]
    assert shown[-1] == "Look it up on Wowhead..."
    assert any("No notes" in x for x in opened(c, "Ravens"))
    assert [r[0] for r in c.rows("reputations", search="soiree")] == ["Magisters"]   # the notes can be searched


def test_what_raised_a_reputation(factions):
    c = factions
    rep(c, 150)
    c.w.Fire("QUEST_TURNED_IN", 77, 0, 0)
    rep(c, 400)
    c.w.Advance(60)
    rep(c, 410)
    rep(c, 300)   # a loss isn't recorded
    assert [x for x in opened(c, "Ravens") if "+" in x] == ["Raised so far by | Quest: Errand 77  +250", "Stormwind City  +60"]
    for i in range(9):
        c.do(f"W.env.GetRealZoneText = function() return 'Zone {i}' end")
        rep(c, 500 + i)
        c.w.Advance(60)
    assert c.eval("(function() local n = 0 for _ in pairs(db.repFrom[2650]) do n = n + 1 end return n end)()") == 6


def test_gains_from_elsewhere_have_no_place(factions):
    d = alt(factions)
    d.do("table.insert(world.factions, { name = 'Shared', id = 2651, value = 900, wide = true })")
    d.login()
    assert gained(d)["Shared"][0] == "+800" and d.eval("next(db.repFrom)") is None
    rep(d, 950, 2651)
    assert d.eval("db.repFrom[2651]['Stormwind City'].n") == 50


def test_notes_fit_on_a_line(client):
    ids = client.eval("(function() local t = {} for id = 1, 4000 do for _, note in ipairs(ns.RepNotes(id)) do t[#t + 1] = note end end return t end)()")
    notes = list(ids.values())
    assert len(notes) > 150 and max(len(n) for n in notes) <= 95


def test_account_wide_reputation_counts_once(factions):
    rep(factions, 600, 2651)
    d = alt(factions).login()
    d.do("table.insert(world.factions, { name = 'Shared', id = 2651, value = 600, wide = true }) W.Fire('UPDATE_FACTION') W.Advance(1)")
    assert gained(d)["Shared"] == ["+500", "", "+500", "Whole account"]


def test_renown_and_paragon_gains(factions):
    c = factions
    c.do("world.renown = { renownLevel = 15, renownReputationEarned = 200, renownLevelThreshold = 2500 } W.Fire('UPDATE_FACTION') W.Advance(1)")
    assert gained(c)["Silvermoon Court"][0] == "+2,200"   # across the new level
    # Not loaded yet, then loaded: neither is a gain or a loss.
    c.do("world.renown = { renownLevel = 0, renownReputationEarned = 0, renownLevelThreshold = 0 } W.Fire('UPDATE_FACTION') W.Advance(1)")
    c.do("world.renown = { renownLevel = 15, renownReputationEarned = 300, renownLevelThreshold = 2500 } W.Fire('UPDATE_FACTION') W.Advance(1)")
    assert gained(c)["Silvermoon Court"][0] == "+2,300"
    # Reaching paragon starts a new total; only what follows counts.
    c.do("world.paragon = 4000 W.Fire('UPDATE_FACTION') W.Advance(1)")
    assert "Paragons" not in gained(c)
    c.do("world.paragon = 12500 W.Fire('UPDATE_FACTION') W.Advance(1)")
    assert gained(c)["Paragons"][0] == "+8,500"


GATHER = """world.items[700] = { name = 'Argentleaf', quality = 1, class = 7, subclass = 9 } world.items[701] = { name = 'Copper Ore', quality = 1, class = 7, subclass = 7 }
    world.items[702] = { name = 'Odd Mote', quality = 1, class = 7, subclass = 10 }"""


def gather(c, guid, loot, x=0.5, y=0.5, name="Wild Argentleaf"):
    """Picks a node: the cast, then the loot window, which the game announces twice."""
    c.do(f"{GATHER} world.spot = {{ x = {x}, y = {y} }} world.loot = {{ {', '.join('{ %r, %s }' % (guid, item) for item in loot)} }}")
    c.w.Fire("UNIT_SPELLCAST_SENT", "player", name, "cast", 1)
    c.w.Fire("LOOT_READY", True)
    c.w.Fire("LOOT_OPENED", True, False)


def nodes(c, map=1):
    found = c.ns.db.nodes[map]
    return [(n.name, n.kind, n.count) for n in found.values()] if found else []


def test_lockouts_refresh_after_a_boss(client):
    client.do("world.locks[1].done = 4")
    client.w.Fire("ENCOUNTER_END", 1, "Boss", 1, 5, 1)
    client.w.Fire("BOSS_KILL", 1, "Boss")
    client.w.Advance(7)
    assert client.ns.me.locks[1].done == 4


def test_gathered_nodes_are_remembered(client):
    gather(client, "GameObject-0-1", [702, 700])
    assert nodes(client) == [("Wild Argentleaf", "herb", 1)]
    gather(client, "GameObject-0-2", [700], x=0.505)           # the same place, another day
    gather(client, "GameObject-0-3", [701], name="Copper Vein")   # ore in the same place is its own node
    gather(client, "GameObject-0-4", [700], x=0.8, name="")    # no name given: use the item's
    assert nodes(client) == [("Wild Argentleaf", "herb", 2), ("Copper Vein", "ore", 1), ("Argentleaf", "herb", 1)]


def test_a_zone_without_a_picture_still_shows_its_nodes(client):
    gather(client, "GameObject-0-1", [700])
    client.do("W.env.C_Map.GetMapArtLayers = function() end")
    client.rows("nodes")
    press(client, 1)
    canvas = client.env.RetinueWindow.canvases.map
    assert canvas.note.shown and canvas.top.children[1].shown


def pile(c, size, stuck=0, auto=True):
    """Opens a corpse with that many items, some of which can't be taken."""
    c.do(f"world.asked = {{}} world.loot = {{}} for i = 1, {size} do world.loot[i] = {{ 'Creature-0-1', 2592, stuck = i <= {stuck} }} end")
    c.w.Fire("LOOT_READY", auto)
    c.w.Fire("LOOT_OPENED", auto, False)


def hidden(c):
    return c.eval("W.env.LootFrame:GetParent() ~= W.env.UIParent")


def asked(c):
    return len(list(c.world.asked.values()))


def test_fast_loot_takes_everything(client):
    client.do("W.env.LootFrame:SetParent(W.env.UIParent) W.env.LootFrame:SetFrameStrata('HIGH')")
    pile(client, 4)
    assert asked(client) == 4 and hidden(client) and client.eval("W.env.LootFrame.parent.alpha") == 0
    client.w.Fire("LOOT_CLOSED")
    client.w.Advance(1)
    assert not hidden(client) and client.eval("W.env.LootFrame.strata") == "HIGH"
    # A large pile goes in batches.
    pile(client, 22)
    assert asked(client) == 10
    client.w.Advance(1)
    assert asked(client) == 22 and hidden(client)
    assert client.ns.errors["fast loot"] is None and client.problems() == ({}, {})


def test_fast_loot_brings_the_window_back(client):
    client.do("W.env.LootFrame:SetParent(W.env.UIParent) W.env.LootFrame:SetFrameStrata('HIGH')")
    for event in (None, ("LOOT_BIND_CONFIRM", 1), ("UI_ERROR_MESSAGE", 3, "Inventory is full.")):
        pile(client, 3, stuck=1)
        assert hidden(client)
        if event:
            client.w.Fire(*event)
        else:
            client.w.Advance(3)
        assert not hidden(client)
        client.w.Fire("LOOT_CLOSED")
        client.w.Advance(1)


def test_fast_loot_leaves_the_game_alone(client):
    client.do("W.env.LootFrame:SetParent(W.env.UIParent) W.env.LootFrame:SetFrameStrata('HIGH')")
    pile(client, 3, auto=False)   # Auto Loot is off, or its key is held
    assert asked(client) == 0 and not hidden(client)
    client.world.speedy = True
    pile(client, 3)
    client.world.speedy = False
    client.ns.options.fastLoot = False
    pile(client, 3)
    assert asked(client) == 0 and not hidden(client)


FISH = "CLICK RetinueFishButton:LeftButton"


def cast_line(c):
    c.w.Fire("UNIT_SPELLCAST_CHANNEL_START", "player", "cast", 131476)


def reel_in(c, *items, x=0.5):
    """Ends the cast. Each item is (id, how many)."""
    c.w.Fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", "cast", 131476)
    if items:
        c.do(f"world.items[900] = {{ name = 'Lynxfish', quality = 1, class = 7, subclass = 8 }} world.items[901] = {{ name = 'Old Boot', quality = 0, class = 15, subclass = 0 }} world.spot = {{ x = {x}, y = 0.5 }} "
             f"world.fishing = true world.loot = {{ {', '.join('{ %r, %d, count = %d }' % ('GameObject-0-9', i, n) for i, n in items)} }}")
        c.w.Fire("LOOT_READY", True)
        c.w.Fire("LOOT_OPENED", True, False)
        c.w.Fire("LOOT_CLOSED")
        c.do("world.fishing = false")


def test_one_key_casts_and_reels_in(client):
    c = client
    c.do(f"world.bindings = {{ ['{FISH}'] = 'F' }}")
    button = c.env.RetinueFishButton
    assert (button.attributes.type, button.attributes.spell) == ("spell", 131474)
    cast_line(c)
    assert c.world.overrides.F == "INTERACTTARGET"
    assert (c.world.cvars.SoftTargetInteract, c.world.cvars.Sound_SFXVolume, c.world.cvars.Sound_MusicVolume) == ("3", "1", "0")
    reel_in(c)
    assert c.world.overrides.F is None          # the next press casts again
    c.w.Advance(5)
    cast_line(c)
    c.w.Advance(6)
    assert c.world.cvars.Sound_MusicVolume == "0"   # still fishing, so nothing flickers between casts
    reel_in(c)
    c.do("world.cvars.Sound_AmbienceVolume = '0.9'")   # changed by you meanwhile: it stays
    c.w.Advance(20)
    v = c.world.cvars
    assert (v.SoftTargetInteract, v.SoftTargetInteractRange, v.Sound_SFXVolume, v.Sound_MusicVolume, v.Sound_AmbienceVolume) == ("1", "10.000000", "0.5", "0.4", "0.9")
    assert c.ns.errors.fishing is None and c.problems() == ({}, {})


def test_fishing_lets_go_for_combat(client):
    c = client
    c.do(f"world.bindings = {{ ['{FISH}'] = 'F' }}")
    cast_line(c)
    c.w.Fire("PLAYER_REGEN_DISABLED")
    assert c.world.overrides.F is None and c.world.cvars.Sound_MusicVolume == "0.4"
    c.do("W.env.InCombatLockdown = function() return true end")
    reel_in(c)
    cast_line(c)
    reel_in(c)
    c.do("W.env.InCombatLockdown = function() return false end")
    c.w.Fire("PLAYER_REGEN_ENABLED")
    assert c.ns.errors.fishing is None and c.world.overrides.F is None


def test_borrowed_settings_come_back_after_a_crash(client):
    cast_line(client)
    assert client.world.cvars.Sound_MusicVolume == "0" and client.eval("W.env.RetinueDB.fishing.before.Sound_MusicVolume.old") == "0.4"
    d = Client(client.w.serialize(client.env["RetinueDB"]))   # no logout, so nothing was put back
    d.do("world.cvars.Sound_MusicVolume, world.cvars.Sound_SFXVolume = '0', '1'")
    d.login()
    assert d.world.cvars.Sound_MusicVolume == "0.4" and d.eval("db.fishing.before") is None


def test_fishing_without_the_key_or_the_setting(client):
    c = client
    cast_line(c)                                # cast from the spellbook, with no key chosen
    assert c.eval("next(world.overrides)") is None and c.world.cvars.SoftTargetInteract == "1" and c.ns.me.fish.casts == 1
    c.w.Fire("UNIT_SPELLCAST_CHANNEL_START", "player", "cast", 12345)     # some other spell
    c.w.Fire("UNIT_SPELLCAST_CHANNEL_START", "party1", "cast", 131476)
    assert c.ns.me.fish.casts == 1
    reel_in(c)
    c.w.Advance(20)
    c.do(f"world.bindings = {{ ['{FISH}'] = 'F' }} world.locked = 'SoftTargetInteract' ns.options.fishSound = false")
    cast_line(c)
    assert "Enable Interact Key" in list(c.w.chat.values())[-1] and c.world.cvars.Sound_MusicVolume == "0.4"
    c.ns.ChooseFishingKey()
    assert c.world.settingsPage == 7


def test_fishing_log(client):
    c = client
    assert c.rows("nodes", mode="Fish caught") == []
    cast_line(c)
    reel_in(c, (900, 2), (901, 1))
    cast_line(c)
    reel_in(c)                                  # it got away
    cast_line(c)
    reel_in(c, (900, 1))
    assert [r[:2] + r[3:] for r in c.rows("nodes", mode="Fish caught")] == [["Lynxfish", "3", "Aldra"], ["Old Boot", "1", "Aldra"]]
    assert headings(c) == ["Elwynn Forest"] and c.env.RetinueWindow.footer.text == "3 casts so far"
    assert c.rows("nodes", mode="Places")[0][:4] == ["Elwynn Forest", "", "", "1"]
    assert map_icons(c).startswith("Fishing spot 500")
    c.ns.options.mapNodes = "herb"
    assert map_icons(c) == ""
    press(c, 1)
    assert "Fishing|r 1" in c.env.RetinueWindow.canvases.map.info.text
    d = Client()
    d.world.guid = "Player-1-0999"
    d.login()
    d.ns.Import(c.ns.Export(), "Other")
    assert len(d.rows("nodes", mode="Fish caught")) == 2


def test_nothing_fishes_for_you():
    """The line this must not cross: every cast and catch is a key press. Nothing may cast, interact or look for a bite."""
    import re
    from pathlib import Path
    code = re.sub(r"--.*", "", "\n".join(p.read_text() for p in Path("Retinue").glob("*.lua")))
    for name in ("CastSpell", "InteractUnit", "UseItemByName", "RunMacro", "RunBinding", "SoundHandle", "UNIT_SPELLCAST_INTERRUPTED", ":Click(", "PLAYER_SOFT_INTERACT_CHANGED"):
        assert name not in code, name


def test_other_loot_is_not_a_node(client):
    gather(client, "Creature-0-1", [700])                # a herbalist's corpse
    gather(client, "GameObject-0-1", [700, "'money'"])   # a chest
    gather(client, "GameObject-0-2", [2589])             # a crate of cloth
    client.do("world.fishing = true")
    gather(client, "GameObject-0-3", [700])              # a herb on a hook counts as fishing
    client.do("world.fishing = false")
    client.do("W.env.C_Map.GetPlayerMapPosition = function() end")   # in a dungeon
    gather(client, "GameObject-0-4", [700])
    assert [n[1] for n in nodes(client)] == ["fish"]


def map_icons(c):
    c.do("local layer = world.canvas.children[1] layer.scripts.OnUpdate(layer, 0.1)")
    return c.eval("""(function() local out = {} for _, i in ipairs(world.canvas.children[1].children) do
        if i.shown then out[#out + 1] = i.node.name .. " " .. i.points.CENTER.x * i.scale .. " " .. i.points.CENTER.y * i.scale end end return table.concat(out, ", ") end)()""")


def test_nodes_are_drawn_on_the_map(client):
    gather(client, "GameObject-0-1", [700], x=0.25, y=0.5, name="Leaf")
    gather(client, "GameObject-0-2", [701], x=0.75, y=0.1, name="Vein")
    assert map_icons(client) == "Leaf 250 -300, Vein 750 -60"
    client.do("world.canvas.scale = 2")   # zooming keeps them in place
    assert map_icons(client) == "Leaf 250 -300, Vein 750 -60"
    client.do("local i = world.canvas.children[1].children[1] i.scripts.OnEnter(i)")
    client.ns.options.mapNodes = "ore"
    assert map_icons(client) == "Vein 750 -60"
    client.do("world.viewing = 2")
    assert map_icons(client) == ""
    client.do("world.viewing = nil ns.options.mapNodes = 'off'")
    assert map_icons(client) == ""


AREA = "table.insert(world.maps, { mapID = 5, name = 'Goldshire', mapType = 5, parentMapID = 1 }) world.areas = { [5] = { 1, 0.4, 0.4, 0.2 } }"


def test_a_small_area_counts_as_its_zone(client):
    """Places in an area with a map of its own, such as Atal'Aman in Zul'Aman, are kept under the zone."""
    client.do(AREA + " world.map = 5")
    gather(client, "GameObject-0-1", [700], x=0.5, y=0.25, name="Leaf")
    client.do("world.map = 1")
    gather(client, "GameObject-0-2", [701], x=0.9, y=0.9, name="Vein")
    assert nodes(client, 5) == [] and nodes(client, 1) == [("Leaf", "herb", 1), ("Vein", "ore", 1)]
    assert client.eval("ns.db.nodes[1][1].x"), client.eval("ns.db.nodes[1][1].y") == pytest.approx((0.5, 0.45))
    assert [r[0] for r in client.rows("nodes")] == ["Elwynn Forest"]
    client.do("world.viewing = 5")   # zoomed in on the area, its places still show, the rest don't
    assert map_icons(client) == "Leaf 500 -150"
    client.do("world.viewing = nil")
    assert map_icons(client).startswith("Leaf 500 -270")


def test_an_area_shown_as_a_zone_counts_too(client):
    client.do(AREA.replace("mapType = 5", "mapType = 3") + " world.map = 5")
    gather(client, "GameObject-0-1", [700], name="Leaf")
    assert nodes(client, 5) == [] and nodes(client, 1) == [("Leaf", "herb", 1)]


def test_places_kept_apart_before_are_moved_to_their_zone(client):
    client.do(AREA)
    gather(client, "GameObject-0-1", [700], x=0.5, y=0.45, name="Leaf")
    cast_line(client)
    reel_in(client, (900, 2))
    # As 0.5.1 kept them: under the area's own map.
    client.do("""ns.db.nodes[5] = { { x = 0.5, y = 0.25, kind = 'herb', name = 'Leaf', item = 700, count = 2, last = 50 },
        { x = 0.9, y = 0.9, kind = 'ore', name = 'Vein', item = 701, count = 1, last = 60 } }
        ns.me.fish.caught[5] = { [900] = { n = 3, last = 70 } }""")
    d = Client(client.w.serialize(client.env["RetinueDB"]))
    d.do(AREA)
    d.login()
    assert nodes(d, 5) == [] and sorted(nodes(d, 1)) == [("Fishing spot", "fish", 1), ("Leaf", "herb", 3), ("Vein", "ore", 1)]
    assert [r[1] for r in d.rows("nodes", mode="Fish caught")] == ["5"]   # 2 caught in the zone, 3 in the area
    assert d.problems() == ({}, {})


def test_two_places_with_one_name_are_told_apart(client):
    client.do("table.insert(world.maps, { mapID = 6, name = 'Elwynn Forest', mapType = 4 })")
    gather(client, "GameObject-0-1", [700])
    client.do("world.map = 6")
    gather(client, "GameObject-0-2", [700])
    assert sorted(r[0] for r in client.rows("nodes")) == ["Elwynn Forest", "Elwynn Forest  cave, delve or dungeon"]
    # A delve inside the zone, on a map of its own that doesn't line up with the zone's, stays apart too.
    client.do("table.insert(world.maps, { mapID = 7, name = 'Elwynn Forest', mapType = 4, parentMapID = 1 }) world.map = 7")
    gather(client, "GameObject-0-3", [700])
    assert len(nodes(client, 7)) == 1


def placed(canvas):
    """Where each shown place is in the map's view, rounded to a tenth of a pixel."""
    out = []
    for i in canvas.top.children.values():
        if i.shown:
            x = canvas.px + i.points.CENTER.x * i.scale * canvas.scale
            y = canvas.py - i.points.CENTER.y * i.scale * canvas.scale
            out.append((i.node.name, round(x, 1), round(y, 1)))
    return out


def test_one_map_that_zooms_and_moves(client):
    gather(client, "GameObject-0-1", [700], x=0.25, name="Leaf")
    client.do("world.map = 2")
    gather(client, "GameObject-0-2", [701], x=0.5, y=0.5, name="Vein")     # in the zone below
    client.ns.Open("nodes", "")
    press(client, 1)                                                          # Elwynn Forest
    canvas = client.env.RetinueWindow.canvases.map
    assert [p[0] for p in placed(canvas)] == ["Leaf", "Vein"]               # both zones, on one map
    fit = 516 / 668
    def spot(x, y):   # the spot on the continent under a point in the view
        return ((x - canvas.px) / canvas.scale / 1002, (y - canvas.py) / canvas.scale / 668)
    before = spot(300, 200)
    canvas.zoomAt(300, 200, 4)                                                # scrolling in keeps the spot under the pointer
    assert spot(300, 200) == pytest.approx(before) and canvas.scale == pytest.approx(866 / 1002 * 1.25 ** 4)
    assert canvas.overlay.shown and canvas.overlay.map == 1                   # zoomed in, the zone is sharp
    assert [t.texture for t in canvas.overlay.art.children.values() if t.shown][:2] == [101, 102]
    # Dragging moves it.
    client.do("W.env.GetCursorPosition = function() return 100, 0 end W.env.IsMouseButtonDown = function() return true end")
    client.do("local v = W.env.RetinueWindow.canvases.map.view v.scripts.OnMouseDown(v, 'LeftButton')")
    px, py = canvas.px, canvas.py
    client.do("W.env.GetCursorPosition = function() return 150, -20 end local v = W.env.RetinueWindow.canvases.map.view v.scripts.OnUpdate(v, 0.1)")
    assert (canvas.px, canvas.py) == pytest.approx((px + 50, py + 20))
    client.do("W.env.IsMouseButtonDown = function() return false end local v = W.env.RetinueWindow.canvases.map.view v.scripts.OnUpdate(v, 0.1)")
    assert canvas.drag is None
    # It can't be dragged off the screen, or zoomed out past the whole continent.
    canvas.zoomAt(0, 0, -20)
    assert canvas.scale == pytest.approx(fit) and not canvas.overlay.shown
    assert (canvas.px, canvas.py) == pytest.approx(((866 - 1002 * fit) / 2, 0))
    client.do("local b = W.env.RetinueWindow.canvases.map.zoomIn b.scripts.OnClick(b)")
    assert canvas.scale == pytest.approx(fit * 1.25 ** 2)
    assert client.problems() == ({}, {})


def test_a_map_off_the_continent_opens_on_its_own(client):
    client.do("world.map = 3")   # a Nagrand that isn't on the continent's map
    gather(client, "GameObject-0-1", [700], name="Leaf")
    client.ns.Open("nodes", "")
    press(client, 1)
    canvas = client.env.RetinueWindow.canvases.map
    assert canvas.atlas == 3 and placed(canvas) == [("Leaf", 433.0, 258.0)]


def test_gathering_page(client):
    assert client.rows("nodes") == []
    gather(client, "GameObject-0-1", [700], x=0.25, name="Leaf")
    gather(client, "GameObject-0-2", [701], x=0.75, name="Vein")
    assert client.rows("nodes") == [["Elwynn Forest", "1", "1", "", "Just now"]]
    assert len(client.rows("nodes", search="vein")) == 1
    client.ns.Open("nodes", "")
    press(client, 1)
    canvas = client.env.RetinueWindow.canvases.map
    # One map for the whole continent, opened zoomed in so the zone fills it. Elwynn is its top half.
    assert (canvas.view.width, canvas.view.height) == (866, 516) and canvas.atlas == 8
    assert canvas.scale == pytest.approx(866 / 1002)
    assert placed(canvas) == [("Leaf", 216.5, 144.3), ("Vein", 649.5, 144.3)]   # at the top: it stops at the edge
    tiles = [t for t in canvas.art.children.values() if t.shown]
    assert [t.texture for t in tiles] == [101, 102, 103, 104, 105, 106, 201, 202]
    assert (tiles[7].points.TOPLEFT.x, tiles[7].width, tiles[7].height) == (356, 44, 128)   # the second half of an explored area
    client.do("local i = W.env.RetinueWindow.canvases.map.top.children[2] i.scripts.OnEnter(i) i.scripts.OnMouseUp(i)")
    assert look(client)[1] == "Vein"
    gather(client, "GameObject-0-3", [700], x=0.1, name="Leaf")   # it keeps up while it's open
    client.w.Advance(1)
    assert sum(1 for i in canvas.top.children.values() if i.shown) == 3
    client.do("local b = W.env.RetinueWindow.canvases.map.forget b.scripts.OnClick(b)")
    client.do("local d = W.env.RetinueDialog d.box:SetText('forget') d.accept.scripts.OnClick()")
    assert client.rows("nodes") == []
    assert "Leaf" not in client.ns.Export()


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
    assert lines(client)[3:] == ["    Midnight | 80 / 100 | 1", "      Mageweave Bag", "        Linen Cloth | 5 needed | 20 owned", "        The Scarlet Key | 3 needed | 0 owned",
                                 "        Add to shopping list...", "        Open in the profession window", "        Look it up on Wowhead...", "    Classic | 1"]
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


BOOK = """
    local function slot(n, ...) local list = {} for i, id in ipairs({ ... }) do list[i] = { itemID = id } end return { required = true, quantityRequired = n, reagents = list } end
    world.recipes = {
        { id = 1, name = "Bag", item = 10050, learned = true, first = true, up = 0, mats = { slot(5, 2589, 2592) } },
        { id = 2, name = "Robe", item = 14046, learned = true, up = 1, mats = { slot(10, 2589, 2592), slot(1, 7146) } },
        { id = 3, name = "Hood", learned = false, source = "|cFFFFD200Vendor: |rTam|n|cFFFFD200Cost: |r50|TINTERFACE\\\\MONEYFRAME\\\\UI-GOLDICON.BLP:0|t" },
        { id = 4, name = "Belt", learned = true },
    }"""   # 20 Linen Cloth in the bags, and no keys


def shop(c, row, text):
    """Clicks an Add to shopping list line, and answers the question."""
    press(c, row)
    c.do(f"local d = W.env.RetinueDialog d.box:SetText('{text}') d.accept.scripts.OnClick()")
    c.w.Advance(1)


def test_where_to_get_missing_recipes(client):
    client.do(BOOK)
    open_profession(client)
    assert client.rows("professions", mode="Missing recipes") == [["Hood", "Aldra", "Vendor: Tam   Cost: 50g"]]
    assert len(client.rows("professions", search="vendor")) == 1
    press(client, 3)
    assert [x.strip() for x in lines(client)[3:5]] == ["Where | Vendor: Tam", "Where | Cost: 50g"]


def test_every_missing_recipe_says_something(client):
    client.do(BOOK + """ world.recipes[5] = { id = 5, name = "Sash", learned = false, cat = 1 }
        world.categories = { [1] = { name = "Garments", uiOrder = 1 } }""")
    open_profession(client)
    rows = {r[0]: r[2] for r in client.rows("professions", mode="Missing recipes")}
    assert rows == {"Hood": "Vendor: Tam   Cost: 50g", "Sash": "The game doesn't say. It's listed under Garments"}
    assert lines(client) is not None and client.eval("db.unlearned[5].tier") == "Midnight"
    # Recorded by an older version: the game is asked, and if it won't answer, the page says what to do.
    client.do("db.sources = {} db.unlearned = {} W.env.C_TradeSkillUI.GetRecipeSourceText = function(id) return id == 3 and 'Trainer' or nil end")
    d = alt(client).login()
    d.do("W.env.C_TradeSkillUI.GetRecipeSourceText = function(id) return id == 3 and 'Trainer' or nil end")
    rows = {r[0]: r[2] for r in d.rows("professions", mode="Missing recipes")}
    assert rows["Recipe 3"] == "Trainer" and rows["Recipe 5"] == "Open the Tailoring window to find out"
    # Learning one takes it off the list.
    client.do("world.recipes[5].learned = true")
    open_profession(client)
    assert client.eval("db.unlearned[5]") is None


def test_wowhead_link(client):
    client.do(BOOK)
    open_profession(client)
    client.rows("professions", search="hood", mode="Missing recipes")
    press(client, 3)
    assert lines(client)[-1].strip() == "Look it up on Wowhead..."
    press(client, len(lines(client)))
    assert client.eval("W.env.RetinueDialog.box:GetText()") == "https://www.wowhead.com/spell=3"


def test_expansions_not_learned(client):
    client.do("""W.env.C_TradeSkillUI.GetChildProfessionInfos = function() return { { professionID = 2900, expansionName = "Midnight", skillLevel = 80, maxSkillLevel = 100 },
        { professionID = 2800, expansionName = "Khaz Algar", skillLevel = 0, maxSkillLevel = 0 } } end""")
    open_profession(client)
    client.rows("professions", search="tailoring", mode="Skills")
    press(client, 2)
    press(client, 3)
    assert lines(client)[4] == "    Khaz Algar | Not learned | Trainer: Dornogal"


def test_can_make_now(client):
    client.do(BOOK)
    open_profession(client)
    assert client.rows("professions", mode="Can make now") == [["Bag", "4", "Aldra"]]
    client.do("world.bags[1][6] = { 7146, 7 } W.Fire('BAG_UPDATE_DELAYED') W.Advance(1)")
    assert client.rows("professions", mode="Can make now") == [["Bag", "4", "Aldra"], ["Robe", "2", "Aldra"]]
    d = alt(client).login()   # another character sees it too, but can't open it
    client = d
    assert client.rows("professions", search="bag", mode="Can make now")[0] == ["Bag", "8", "Aldra"]   # both bring 20 cloth
    press(client, 3)
    assert lines(client)[3:] == ["    5 x Linen Cloth | 40 owned", "    Add to shopping list...", "    Look it up on Wowhead..."]


def test_worth_making(client):
    client.do(BOOK)
    open_profession(client)
    assert client.rows("professions", mode="Worth making") == [["Bag", "Aldra", "Aldra"], ["Robe", "", "Aldra"]]
    client.rows("professions", search="tailoring", mode="Skills")
    for row in (2, 3, 4):
        press(client, row)
    assert lines(client)[4:] == ["      Bag | First craft + skill | Materials for 4", "      Belt", "      Robe | Likely skill-up"]
    client.do("world.recipes[1].first = false world.recipes[1].up = 3 world.recipes[2].up = nil")
    open_profession(client)
    assert client.rows("professions", search="", mode="Worth making") == []


def test_knowledge_to_spend(client):
    client.do(BOOK + " world.knowledge = 5")
    open_profession(client)
    client.rows("professions", search="tailoring")
    press(client, 2)
    press(client, 3)
    assert lines(client)[2].startswith("  Aldra  5 knowledge | 80 / 100") and "5 knowledge to spend" in lines(client)[3]
    client.ns.PrintAlerts()
    assert "Profession knowledge to spend" in list(client.w.chat.values())[-1]
    client.world.knowledge = 0   # spent, without the profession's window
    client.w.Fire("SKILL_LINE_SPECS_RANKS_CHANGED")
    client.w.Advance(1)
    assert lines(client)[2].startswith("  Aldra | 80 / 100")


def test_shopping_list(client):
    client.do(BOOK)
    open_profession(client)
    assert client.rows("professions", mode="Shopping list") == []
    client.rows("professions", search="bag", mode="Known recipes")
    press(client, 3)
    assert lines(client)[-3:-1] == ["    Add to shopping list...", "    Open in the profession window"]
    press(client, len(lines(client)) - 1)
    assert client.world.openedRecipe == 1
    shop(client, len(lines(client)) - 2, "3")
    client.do("ns.SetShopping(2, 2)")
    # 3 bags need 15 cloth and 2 robes need 20, so the two share what's owned.
    assert client.rows("professions", search="", mode="Shopping list") == [["Linen Cloth", "35", "20", "15"], ["The Scarlet Key", "2", "0", "2"], ["Bag", "x3", "", "Aldra"], ["Robe", "x2", "", "Aldra"]]
    assert "Shopping list: 15 more needed" in client.tooltip(2592)   # either quality counts
    press(client, 2)
    assert lines(client)[2] == "  Aldra | 20 | Bags 20"
    press(client, 2)
    # Crafting takes one off; other spells don't.
    client.w.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 1)
    client.w.Fire("UNIT_SPELLCAST_SUCCEEDED", "party1", "cast", 1)
    client.w.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 999)
    client.do("world.secret = 1 W.Fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast', 1) world.secret = nil")
    assert client.eval("db.shopping[1]") == 2
    client.do("ns.SetShopping(2, 0) ns.SetShopping(1, 1)")
    assert "Shopping list: you have enough" in client.tooltip(2589)
    client.w.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 1)
    assert client.eval("next(db.shopping)") is None and "off the shopping list" in list(client.w.chat.values())[-1]
    assert not any("Shopping" in line for line in client.tooltip(2589))


def test_shopping_list_takes_only_numbers(client):
    for text in ("lots", "-3", "", "0"):
        client.lua.eval("function(ns, t) ns.SetShopping(1, t) end")(client.ns, text)
        assert client.eval("next(db.shopping)") is None


def test_recipes_are_split_by_category(client):
    client.do("""world.categories = { [1] = { name = "Garments", uiOrder = 20 }, [2] = { name = "Bags", uiOrder = 10 } }
        world.recipes = { { id = 1, name = "Robe", item = 1, learned = true, cat = 1 }, { id = 2, name = "Hood", item = 2, learned = true, cat = 1 },
            { id = 3, name = "Big Bag", item = 3, learned = true, cat = 2 }, { id = 4, name = "Oddity", item = 4, learned = true },
            { id = 5, name = "Old Robe", item = 5, learned = true, cat = 1, tier = "Classic" } }""")
    open_profession(client)
    client.rows("professions", search="tailoring")
    for row in (2, 3, 4):
        press(client, row)
    # In the game's order, with anything uncategorised last.
    assert lines(client)[3:] == ["    Midnight | 80 / 100 | 4", "      Bags | 1", "      Garments | 2", "      Other | 1", "    Classic | 1"]
    press(client, 6)
    assert lines(client)[5:8] == ["      Garments | 2", "        Hood", "        Robe"]
    press(client, 10)   # only one category here, so no extra step
    assert lines(client)[9:] == ["    Classic | 1", "      Old Robe"]
    # The list of known recipes is split by expansion.
    client.rows("professions", mode="Known recipes")
    press(client, 1)
    assert lines(client) == ["# Tailoring  5", "# Classic  1", "# Midnight  4"]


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


def tree(c):
    """What the open talent tree shows: talent -> (ranks, colored in), and the pairs of talents joined by a line."""
    nodes, joined = {}, set()
    for w in c.env.RetinueWindow.canvases.tree.children.values():
        if w.shown and w.node:
            nodes[w.node.e[1].id // 10] = (w.rank, not w.icon.grey)
        if w.shown and w.kind == "Line":
            joined.add((w["from"].node.e[1].id // 10, w.to.node.e[1].id // 10))
    return nodes, joined


def talent(c, number):
    """The tooltip of a talent in the open tree."""
    c.do(f"""W.env.GameTooltip.lines = {{}}
        for _, w in ipairs(W.env.RetinueWindow.canvases.tree.children) do if w.shown and w.node and w.node.e[1].id == {number}1 then w.scripts.OnEnter(w) end end""")
    return [line[1] for line in c.env.GameTooltip.lines.values()]


def test_talent_tree(client):
    build = client.ns.me.build
    assert (build.specName, build.name, build.hero, build.code) == ("Fire", "Raid", "Sunfury", "C4DAactive")
    assert client.rows("talents") == [["Aldra", "Fire", "Sunfury", "Raid"]]
    assert len(client.rows("talents", search="mage fire")) == 1
    press(client, 1)
    window = client.env.RetinueWindow
    canvas = window.canvases.tree
    assert canvas.shown and not window.list.shown and canvas.code.text == "C4DAactive"
    assert "Raid" in canvas.info.text and "PvP 70" in canvas.info.text
    nodes, joined = tree(client)
    assert nodes == {10: (1, True), 11: (2, True), 12: (0, False), 13: (1, True), 14: (0, False), 20: (1, True), 21: (3, True), 30: (1, True)}
    assert joined == {(10, 11), (10, 12), (11, 13), (20, 21)}
    assert [x.text for x in canvas.captions.values()] == ["Class", "Sunfury", "Fire"]
    # Back to the list, and any page on the left closes the tree too.
    client.do("local b = W.env.RetinueWindow.back b.scripts.OnClick(b)")
    assert window.list.shown and not canvas.shown and not window.back.shown
    press(client, 1)
    client.rows("gear")
    assert window.list.shown and not canvas.shown
    assert client.problems() == ({}, {})


def test_talents_keep_their_places(client):
    client.rows("talents")
    press(client, 1)
    at = {w.node.e[1].id // 10: (w.points.TOPLEFT.x, w.points.TOPLEFT.y) for w in client.env.RetinueWindow.canvases.tree.children.values() if w.shown and w.node}
    assert at[11][0] == at[13][0] < at[10][0] < at[12][0] < at[30][0] < at[20][0] == at[21][0]
    assert at[10][1] == at[20][1] > at[11][1] == at[21][1] > at[13][1]
    canvas = client.env.RetinueWindow.canvases.tree
    assert all(0 <= x <= canvas.width - 28 and 0 <= -y <= canvas.height - 28 - 30 for x, y in at.values())


def test_talent_tooltips(client):
    client.rows("talents")
    press(client, 1)
    assert talent(client, 11) == ["Talent 11", "Rank 2 of 2", "GetTraitEntry 111 rank 2"]
    assert talent(client, 12) == ["Talent 12", "Not taken", "GetTraitEntry 121 rank 1"]
    assert talent(client, 13) == ["Other 13", "GetTraitEntry 132 rank 1", "Instead of Talent 13"]
    assert talent(client, 14)[-1] == "A choice of these. None taken."
    assert talent(client, 21)[1:] == ["Rank 3 of 4", "Tier 1: 2 of 2", "GetTraitEntry 211 rank 2", "Tier 2: 1 of 2", "GetTraitEntry 212 rank 1"]
    client.world.noTip = 121
    assert talent(client, 12)[-1] == "GetSpellByID 500121"


def test_import_code_cannot_be_typed_over(client):
    client.rows("talents")
    press(client, 1)
    client.do("local code = W.env.RetinueWindow.canvases.tree.code code.text = 'oops' code.scripts.OnTextChanged(code, true)")
    assert client.env.RetinueWindow.canvases.tree.code.text == "C4DAactive"


def test_an_open_tree_follows_the_character(client):
    client.rows("talents")
    press(client, 1)
    client.do("world.talents[12].rank = 1 world.loadouts[900].code = 'C4DAnext'")
    client.w.Fire("TRAIT_CONFIG_UPDATED", 900)
    client.w.Advance(1)
    assert tree(client)[0][12] == (1, True) and client.env.RetinueWindow.canvases.tree.code.text == "C4DAnext"
    client.do("W.env.C_SpecializationInfo.GetSpecialization = function() return 3 end")
    client.w.Fire("PLAYER_SPECIALIZATION_CHANGED")
    client.w.Advance(1)
    assert tree(client) == ({}, set()) and client.env.RetinueWindow.canvases.tree.code.text == ""


def test_builds_recorded_before_trees_still_show_their_code(client):
    client.do("ns.me.build.picks = nil ns.Touch()")
    client.rows("talents")
    press(client, 1)
    canvas = client.env.RetinueWindow.canvases.tree
    assert canvas.code.text == "C4DAactive" and "Log in to this character" in canvas.note.text and tree(client) == ({}, set())


def test_characters_without_a_build_do_not_open(client):
    client.do("ns.me.build = nil ns.Touch()")
    assert client.rows("talents")[0][3] == "Log in to record"
    press(client, 1)
    assert client.env.RetinueWindow.list.shown


def test_trees_travel_with_an_export(client):
    other = Client().login()
    other.do("db.chars = {} db.trees = {}")
    other.lua.eval("function(ns, text) return ns.Import(text) end")(other.ns, client.ns.Export())
    other.rows("talents")
    press(other, 1)
    assert tree(other)[0][11] == (2, True)
    client.do("ns.me.hidden = true")
    other.do("db.chars = {} db.trees = {}")
    other.lua.eval("function(ns, text) return ns.Import(text) end")(other.ns, client.ns.Export())
    assert list(other.ns.db.trees.keys()) == []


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
    assert "older patch" in client.env.RetinueWindow.canvases.tree.info.text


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
    assert nav == 12


def test_totals_and_tooltip_across_characters(client):
    client.w.Visit("GuildBanker")
    d = alt(client).login()
    rows = d.rows("items", search="linen", mode="By item")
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


def test_one_class_at_a_time_on_the_talents_page(client):
    d = alt(client).login()
    e = alt(d, guid="Player-1-0003", name="Cyra").login()   # a second warrior
    e.rows("talents")
    e.do("local b = W.env.RetinueWindow.scope b.scripts.OnClick(b)")
    menu = [m.text for m in e.w.menu.values()]
    assert menu[-3:] == ["One class", "|cff3fc7ebMage|r", "|cffc69b6dWarrior|r"]
    e.do("W.menu[#W.menu].run()")
    assert e.ns.options.talentClass == "WARRIOR" and e.ns.options.scope == "all"
    assert sorted(r[0] for r in e.rows("talents")) == ["Borin", "Cyra"]
    assert "Warrior" in e.env.RetinueWindow.scope.text.text
    # Every other page is left alone, and its menu has no classes.
    assert len(e.rows("characters")) == 3 and "All characters" in e.env.RetinueWindow.scope.text.text
    e.do("local b = W.env.RetinueWindow.scope b.scripts.OnClick(b)")
    assert "One class" not in [m.text for m in e.w.menu.values()]
    # Back on Talents, All characters shows everyone again.
    e.rows("talents")
    e.do("local b = W.env.RetinueWindow.scope b.scripts.OnClick(b) W.menu[1].run()")
    assert len(e.rows("talents")) == 3 and e.ns.options.talentClass is None
    assert e.problems() == ({}, {})


def test_a_class_left_in_the_filter_by_a_test_build_is_cleared(client):
    client.do("ns.options.scope = 'class:MAGE'")
    d = Client(client.logout())
    d.login()
    assert d.ns.options.scope == "all"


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
    d.rows("items", mode="By item")
    assert lines(d) == ["# x  2"]                     # groups start closed
    press(d, 1)
    assert len(lines(d)) == 3
    number = next(i for i, text in enumerate(lines(d), 1) if text.startswith("Linen"))
    press(d, number)
    assert sorted(lines(d)[number:number + 3]) == ["  <Night Watch> | 200 | Tab 1 200", "  Aldra | 20 | Bags 20", "  Borin | 20 | Bags 20"]
    # A search looks inside closed groups.
    press(d, 1)
    assert len(lines(d)) == 1
    d.rows("items", search="linen")
    assert len(lines(d)) == 5
    assert d.problems() == ({}, {})


def test_items_open_under_each_character(client):
    client.w.Visit("GuildBanker")
    d = alt(client).login()
    d.rows("items")
    # Whoever is playing first, then other characters, then the banks, all closed.
    assert lines(d) == ["# Borin  2", "# Aldra  2", "# <Night Watch>  1"]
    press(d, 2)
    assert lines(d)[1:] == ["# Aldra  2", "# Bags  2", "# <Night Watch>  1"]   # worn gear is on the Gear page
    press(d, 3)
    assert lines(d)[2:5] == ["# Bags  2", "  Hearthstone | 1 | x", "  Linen Cloth | 20 | x"]
    press(d, 2)
    assert len(lines(d)) == 3
    # A search opens every place with a match, and leaves out the rest.
    d.rows("items", search="linen")
    assert lines(d) == ["# Borin  1", "# Bags  1", "  Linen Cloth | 20 | x", "# Aldra  1", "# Bags  1", "  Linen Cloth | 20 | x", "# <Night Watch>  1", "# Tab 1  1", "  Linen Cloth | 200 | x"]
    d.rows("items", search="aldra bags hearth")
    assert lines(d) == ["# Aldra  1", "# Bags  1", "  Hearthstone | 1 | x"]
    assert d.rows("items", search="thunderfury") == []
    assert "Aldra = Worn 1" in d.tooltip(19019)


def test_the_warband_bank_is_split_by_kind(client):
    client.do("""world.items[10050] = { name = 'Peacebloom', type = 'Tradeskill', subType = 'Herb', class = 7 }
        world.items[118] = { name = 'Minor Healing Potion', type = 'Consumable', subType = 'Potion', class = 0 }
        ns.db.banks.warband = { name = 'Warband bank', store = { bank = { items = { [10050] = 3, [118] = 2 } }, tab2 = { items = { [10050] = 4 } } } }
        ns.Touch()""")
    client.rows("items", search="warband")
    assert lines(client)[-4:] == ["# Consumable  1", "  Minor Healing Potion | 2 | Potion", "# Tradeskill  1", "  Peacebloom | 7 | Herb"]
    assert [l for l in (client.rows("items", search="herb")) if l[0] == "Peacebloom"] == [["Peacebloom", "7", "Herb"]]
    assert client.problems() == ({}, {})


def test_an_item_in_two_places_is_listed_in_both(client):
    client.do("ns.me.store.bank = { items = { [2589] = 5 } } ns.Touch()")
    client.rows("items", search="linen")
    assert lines(client) == ["# Aldra  2", "# Bags  1", "  Linen Cloth | 20 | x", "# Bank  1", "  Linen Cloth | 5 | x"]
    client.ns.Open("items", "")
    client.do("local w = W.env.RetinueWindow w.expand.scripts.OnClick(w.expand)")
    assert len(lines(client)) == 6
    assert client.problems() == ({}, {})


def test_gear_shows_the_lowest_piece_and_opens_to_all(client):
    client.do("world.gear[4] = 2589 world.items[2589].ilvl = 1 world.items[7146].ilvl = 200 world.gear[8] = 7146")
    client.w.Fire("PLAYER_EQUIPMENT_CHANGED")
    client.w.Advance(1)
    assert client.rows("gear")[0] == ["Aldra", "Fire", "258.4", "Feet  200"]
    press(client, 1)
    shown = lines(client)
    # Two columns, as on the character sheet. Empty slots say so; a missing shirt or off hand doesn't.
    assert shown[1:5] == ["  Head | Empty | Hands | Empty", "  Neck | Empty | Waist | Empty", "  Shoulder | Empty | Legs | Empty", "  Back | Empty | Feet | [The Scarlet Key]   200"]
    assert shown[-1] == "  Main hand | [Thunderfury]   260"
    # Each half shows its own item.
    client.do("""W.tip = nil W.env.GameTooltip.SetHyperlink = function(_, link) W.tip = link end
        for _, b in ipairs(W.DrawList(W.env.RetinueWindow.list, 30)) do
            if b.row and b.row.pair and tostring(b.row[3]):find('Feet') then b.halves[2].scripts.OnEnter(b.halves[2]) end
        end""")
    assert "Scarlet Key" in client.eval("W.tip")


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
    assert client.rows("items", search="linen", mode="By item")[0][2].endswith("+20 more")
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
    assert len(other.rows("items", search="linen")) == 2   # yours and the imported one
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
