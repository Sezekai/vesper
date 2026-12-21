"""Builds the Tampermonkey version of the Serializd exporter from the add-on's files.

Run from the repo root: python3 tools/build_userscript.py
"""
import json
from pathlib import Path

root = Path(__file__).resolve().parent.parent / 'extensions' / 'serializd-export'
manifest = json.loads((root / 'manifest.json').read_text())
css = (root / 'panel.css').read_text()
js = (root / 'export.js').read_text()
header = f"""// ==UserScript==
// @name         Serializd export for Vesper
// @namespace    https://github.com/Sezekai/vesper
// @version      {manifest['version']}
// @description  {manifest['description']}
// @match        https://www.serializd.com/*
// @match        https://serializd.com/*
// @icon         https://raw.githubusercontent.com/Sezekai/vesper/main/extensions/serializd-export/icons/icon-48.png
// @grant        GM_registerMenuCommand
// @grant        GM_addStyle
// @grant        GM_xmlhttpRequest
// @connect      serializddesktop.onrender.com
// @connect      serializd.com
// @run-at       document-idle
// @downloadURL  https://raw.githubusercontent.com/Sezekai/vesper/main/extensions/serializd-export/serializd-export.user.js
// @updateURL    https://raw.githubusercontent.com/Sezekai/vesper/main/extensions/serializd-export/serializd-export.user.js
// ==/UserScript==
// Built from export.js and panel.css by tools/build_userscript.py; edit those, not this.

GM_addStyle({json.dumps(css)});
"""
(root / 'serializd-export.user.js').write_text(header + js)
print('wrote', root / 'serializd-export.user.js')
