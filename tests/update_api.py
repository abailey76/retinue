"""Records which of the game functions Retinue uses exist in each version of the game.

    python tests/update_api.py <folder>

<folder> holds, for each version, two checkouts named api_<version> and ui_<version>:
  github.com/Ketho/BlizzardInterfaceResources  (lists of functions, events and enums)
  github.com/Gethe/wow-ui-source               (Blizzard's own interface code)
on the matching branch: live, forever, classic, classic_era, classic_anniversary.

Run it after a game patch, or after using a function that isn't in api.json yet.
"""
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).parent
ADDON = HERE.parent / "Retinue"
VERSIONS = ["live", "forever", "classic", "classic_era", "classic_anniversary"]
LUA = set("and break do else elseif end false for function if in local nil not or repeat return then true until while".split())


def names_used():
    """Every identifier, event and method in the addon that could refer to the game."""
    names, methods = set(), set()
    for path in ADDON.glob("*.lua"):
        code = re.sub(r"--[^\n]*", "", path.read_text(encoding="utf-8"))
        names |= set(re.findall(r'"([A-Za-z]\w+)"', code))   # events, templates, hooked functions
        code = re.sub(r'"(?:\\.|[^"\\])*"', '""', code)
        methods |= set(re.findall(r":(\w+)\(", code))
        names |= set(re.findall(r"(?<![\w.:])((?:C_\w+|Enum|MenuUtil|ScrollUtil|TooltipDataProcessor)(?:\.\w+)+)", code))
        names |= set(re.findall(r"(?<![\w.:])([A-Za-z_]\w*)", code))
    return names - LUA, methods


def main(root):
    names, methods = names_used()
    everywhere, result = set(), {}
    for version in VERSIONS:
        api, ui = root / f"api_{version}" / "Resources", root / f"ui_{version}" / "Interface"
        known = set()
        for file in ("GlobalAPI.lua", "FrameXML.lua", "Events.lua", "Mixins.lua", "Frames.lua", "Templates.lua"):
            text = (api / file).read_text(encoding="utf-8")
            known |= set(re.findall(r'"([\w.]+)"', text)) | set(re.findall(r"^\t(?:\[\")?(\w+)(?:\"\])? = ", text, re.M))
        known |= set(re.findall(r"^(\w+) = ", (api / "GlobalStrings" / "enUS.lua").read_text(encoding="utf-8"), re.M))
        text = (api / "LuaEnum.lua").read_text(encoding="utf-8")
        for enum, body in re.findall(r"\n\t(\w+) = \{(.*?)\n\t\}", text, re.S):
            known |= {f"Enum.{enum}"} | {f"Enum.{enum}.{m}" for m in re.findall(r"\n\t\t(\w+) =", body)}
        widget = set(re.findall(r'"(\w+)"', (api / "WidgetAPI.lua").read_text(encoding="utf-8")))
        for file in ui.rglob("*"):
            if file.suffix == ".lua":
                text = file.read_text(encoding="utf-8", errors="ignore")
                known |= set(re.findall(r"^(\w+)\s*=", text, re.M))
                known |= set(re.findall(r"^function ([\w.]+)\(", text, re.M))
                widget |= set(re.findall(r"^function \w+:(\w+)\(", text, re.M))
                widget |= set(re.findall(r"\bGameTooltip:(\w+)\(", text))   # some are generated, not declared
            elif file.suffix == ".xml":
                text = file.read_text(encoding="utf-8", errors="ignore")
                known |= set(re.findall(r'name="(\w+)"', text))
        build = re.search(r"(\d+)\.(\d+)\.(\d+)", (root / f"ui_{version}" / "version.txt").read_text()) if (root / f"ui_{version}" / "version.txt").exists() else None
        result[version] = {
            "version": build.group(0) if build else "",
            "names": sorted(n for n in names if n in known),
            "methods": sorted(m for m in methods if m in widget),
        }
        everywhere |= known
    (HERE / "api.json").write_text(json.dumps(result, indent=0) + "\n")
    union = set().union(*(set(v["methods"]) for v in result.values()))
    print("Methods found in no version:", sorted(methods - union))
    print("Dotted names or events found in no version:", sorted(n for n in names if n not in everywhere and ("." in n or re.fullmatch(r"[A-Z]+_[A-Z_]+", n))))
    for n in sorted(names & everywhere):
        have = [v for v in VERSIONS if n in result[v]["names"]]
        if len(have) < len(VERSIONS):
            print(f"  {n}: only {', '.join(have)}")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
