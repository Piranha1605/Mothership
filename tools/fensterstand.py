#!/usr/bin/env python3
"""Hält fest, was der Mac über Tagwerks Fenster und Spalten gespeichert hat, und legt es nach einem Prüflauf zurück.
Prüfläufe teilen sich diese Einstellungen mit dem Tagwerk der Person; auch ein abgestürzter Lauf darf ihre
Fenstergröße nicht ändern (FIXLOG 2026-12-01). Die App legt selbst zurück, wenn sie normal endet; dies hier deckt
den Absturz ab.
Aufruf: fensterstand.py merken <datei>   |   fensterstand.py zuruecklegen <datei>"""
import json, plistlib, subprocess, sys

DOMAIN = "com.mothership.mac"
VORSILBEN = ("NSWindow Frame", "NSSplitView", "NSToolbar", "NSTableView", "NSOutlineView")

def jetzt():
    roh = subprocess.run(["defaults", "export", DOMAIN, "-"], capture_output=True).stdout
    alles = plistlib.loads(roh) if roh else {}
    return {k: v for k, v in alles.items() if k.startswith(VORSILBEN)
            and (isinstance(v, str) or (isinstance(v, list) and all(isinstance(x, str) for x in v)))}

was, datei = sys.argv[1], sys.argv[2]
if was == "merken":
    json.dump(jetzt(), open(datei, "w"))
elif was == "zuruecklegen":
    vorher = json.load(open(datei))
    nachher = jetzt()
    for k in nachher:
        if k not in vorher:
            subprocess.run(["defaults", "delete", DOMAIN, k], capture_output=True)
    for k, v in vorher.items():
        if nachher.get(k) == v:
            continue
        if isinstance(v, str):
            subprocess.run(["defaults", "write", DOMAIN, k, "-string", v])
        elif all(isinstance(x, str) for x in v):
            subprocess.run(["defaults", "write", DOMAIN, k, "-array", *v])
