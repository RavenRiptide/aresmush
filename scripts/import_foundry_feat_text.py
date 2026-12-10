#!/usr/bin/env python3
"""Replace a feat's shortdesc in game/config/pf2e_feat_*.yml with the text the Foundry VTT pf2e
system carries for it.

    python3 scripts/import_foundry_feat_text.py --foundry <dir holding packs/pf2e/feats> "Tap into Blood" ...

Only shortdesc is touched; level, traits, prerequisites, grants and rules are left as they are.
Without --apply it prints the conversion and changes nothing.

The feat text the game first took kept a description's opening paragraph and dropped what followed
it, so a feat that offers a list of options (Methodical Debilitations, Witch's Armaments) promised
the list and stopped. The text is converted the way import_foundry_spell_text.py converts a spell's,
with the setting's words from pf2e_setting_terms.yml; a word the table flags rather than swaps is
printed as LOOK, for a person to settle before applying.
"""
import argparse
import glob
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import import_foundry_spell_text as foundry_text  # noqa: E402
import item_text  # noqa: E402
from import_foundry_rules import FEATS_RENAMED  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONFIG = os.path.join(ROOT, 'game', 'config')
TABLES = ['pf2e_feat_general', 'pf2e_feat_skill', 'pf2e_feat_ancestry', 'pf2e_feat_class', 'pf2e_feat_dedication']

# Ancestry feats the setting renames, as ours name them and as Foundry's pack does - the rules
# importer's list, and the ones whose text this importer has been asked for besides.
FOUNDRY_NAMES = {ours: theirs for theirs, ours in FEATS_RENAMED.items()}
FOUNDRY_NAMES.update({
    'Khazadi Weapon Familiarity': 'Dwarven Weapon Familiarity',
    'Sildanyari Weapon Familiarity': 'Elven Weapon Familiarity',
    'Oruch Weapon Familiarity': 'Orc Weapon Familiarity',
    'Bassin Weapon Familiarity': 'Halfling Weapon Familiarity',
    'Egalrin Weapon Familiarity': 'Tengu Weapon Familiarity',
    'Arvek Weapon Familiarity': 'Hobgoblin Weapon Familiarity',
    'Arvek Lore': 'Hobgoblin Lore',
})


def load_foundry(path):
    found = {}

    for file in glob.glob(os.path.join(path, '**', '*.json'), recursive=True):
        if os.path.basename(file).startswith('_'):
            continue
        doc = json.load(open(file, encoding='utf-8'))
        if isinstance(doc, dict) and doc.get('type') == 'feat':
            found.setdefault(doc['name'], doc)

    return found


def file_holding(name):
    for table in TABLES:
        path = os.path.join(CONFIG, table + '.yml')
        if any(line.rstrip() == f'  {name}:' for line in open(path, encoding='utf-8')):
            return path

    return None


def rewrite(path, name, shortdesc):
    """Replace the entry's shortdesc line, or add one at the end of the entry. Every other line,
    and the file's line endings, stay as they were."""
    raw = open(path, encoding='utf-8', newline='').read()
    newline = '\r\n' if '\r\n' in raw else '\n'
    lines = raw.split(newline)
    start = lines.index(f'  {name}:')
    end = next((i for i in range(start + 1, len(lines)) if re.match(r'^  \S', lines[i]) or not lines[i].strip()), len(lines))
    value = f'    shortdesc: {foundry_text.quote(shortdesc)}'

    held = [i for i in range(start + 1, end) if lines[i].startswith('    shortdesc:')]
    if held:
        lines[held[0]] = value
    else:
        lines.insert(end, value)

    open(path, 'w', encoding='utf-8', newline='').write(newline.join(lines))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--foundry', required=True, help='a checkout holding packs/pf2e/feats')
    parser.add_argument('--apply', action='store_true', help='write, rather than only report')
    parser.add_argument('names', nargs='+')
    args = parser.parse_args()

    foundry = load_foundry(args.foundry)
    missing = [name for name in args.names if FOUNDRY_NAMES.get(name, name) not in foundry]

    if missing:
        sys.exit(f'not in Foundry: {", ".join(missing)}')

    terms = item_text.Terms.load()

    for name in args.names:
        path = file_holding(name)

        if not path:
            sys.exit(f'not in the catalogue: {name}')

        doc = foundry[FOUNDRY_NAMES.get(name, name)]
        text, swapped, flagged = terms.apply(foundry_text.to_markup(doc['system']['description']['value']))

        print(f'== {name}  ({os.path.basename(path)})')
        for found, to in swapped:
            print(f'   swapped: {found} -> {to}')
        for found, why in flagged:
            print(f'   LOOK: {found} ({why})')
        print(f'   shortdesc: {text}')

        if args.apply:
            rewrite(path, name, text)


if __name__ == '__main__':
    main()
