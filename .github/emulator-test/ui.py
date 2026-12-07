"""Reads a window dump of `uiautomator dump`.

  ui.py has <dump.xml> <text>       exit 0 if a node holds the text (case ignored)
  ui.py button <dump.xml> <label>   prints "x y enabled" for the button with that label
  ui.py texts <dump.xml>            prints every text on screen, one per line
"""
import re
import sys
import xml.etree.ElementTree as ET


def nodes(path):
    try:
        return list(ET.parse(path).getroot().iter("node"))
    except (ET.ParseError, OSError):
        return []


command, path = sys.argv[1], sys.argv[2]
if command == "has":
    wanted = sys.argv[3].lower()
    sys.exit(0 if any(wanted in node.get("text", "").lower() for node in nodes(path)) else 1)
elif command == "button":
    wanted = sys.argv[3].lower()
    for node in nodes(path):
        if node.get("text", "").lower() == wanted and "Button" in node.get("class", ""):
            x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds", "")))
            print((x1 + x2) // 2, (y1 + y2) // 2, node.get("enabled"))
            sys.exit(0)
    sys.exit(1)
elif command == "texts":
    for node in nodes(path):
        if node.get("text"):
            print(node.get("text").replace("\n", " | "))
