#!/usr/bin/env python3
"""Frequency, Trigger, and Requirements for the feat cards, from Foundry where the game's text lacks them.

A feat card shows these as stat lines. It lifts them from the head of the feat's `shortdesc` when it opens
with `**Trigger** ...`, and otherwise reads `frequency:`, `trigger:`, and `requirements:` fields. Many feats
have neither: Battle Medicine's healer's toolkit is in Foundry's text but not the game's. This reads each
feat's Foundry description (and its structured frequency), and where Foundry has a line the game can't show,
adds it as a field, in copies of the feat tables. Nothing in `game/config` is written.

It also lists the feats whose own text mentions a trigger, requirement, or frequency somewhere the card
can't lift it from, for a person to look at.

Usage: scripts/feat_stat_lines.py --foundry CHECKOUT --out DIR [--config DIR]
"""

import argparse
import glob
import json
import os
import re
import sys

import yaml

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import import_foundry_spell_text as foundry_text  # noqa: E402
import item_text  # noqa: E402

TABLES = ['pf2e_feat_general', 'pf2e_feat_skill', 'pf2e_feat_ancestry', 'pf2e_feat_class', 'pf2e_feat_dedication']

# The lines the card shows, in the order it shows them, and the field each is stored in.
LABELS = ['Frequency', 'Trigger', 'Requirements']

# What the card lifts (`Pf2e::Lookup::FeatCard::LIFTED`), Cost among them.
LIFTED = LABELS + ['Cost']

TIMES = {1: 'once', 2: 'twice'}
PERIODS = {'turn': 'turn', 'round': 'round', 'PT1M': 'minute', 'PT10M': '10 minutes', 'PT1H': 'hour',
           'PT24H': 'day', 'day': 'day', 'PT1W': 'week', 'week': 'week', 'month': 'month', 'year': 'year'}


def lift_bold(text):
    """The labels opening `text` in bold, as the card lifts them (`Pf2e::Lookup::Text.lift_bold`)."""
    lifted = {}
    rest = str(text or '')
    pattern = re.compile(r'\A\s*\*\*(' + '|'.join(map(re.escape, LIFTED)) + r')\*\*:?\s*')
    while True:
        found = pattern.match(rest)
        if not found:
            break
        rest = rest[found.end():]
        stop = re.search(r'%r|;\s*\*\*', rest, re.I)
        stop = stop.start() if stop else len(rest)
        lifted[found.group(1)] = rest[:stop].strip().rstrip(';')
        rest = re.sub(r'\A(%r)+', '', re.sub(r'\A;\s*', '', rest[stop:]), flags=re.I)
    return lifted, rest


def frequency(structured):
    """Foundry's `{max: 1, per: 'day'}` as "once per day"."""
    if not isinstance(structured, dict) or not structured.get('per'):
        return None
    count = structured.get('max') or 1
    times = TIMES.get(count, f'{count} times')
    period = PERIODS.get(structured['per'], structured['per'])
    return f'{times} per {period}'


# Ea's names in a feat's name, and the Pathfinder names Foundry files it under, longest first.
EA_NAMES = [('Ashen One', 'Duskwalker'), ('Sildanyari', 'Elven'), ('Sildanyar', 'Elf'), ('Sil', 'Elf'),
            ('Khazadi', 'Dwarven'), ('Khazad', 'Dwarf'), ('Arvek', 'Hobgoblin'), ('Bassin', 'Halfling'),
            ('Ciith', 'Iruxi'), ('Egalrin', 'Tengu'), ('Kailli', 'Ratfolk'), ('Oruch', 'Orc'),
            ('Quelynos', 'First World'), ('Aesa', 'Nephilim')]


# Game feats Foundry files under a name the rules above can't reach.
FOUNDRY_NAMES = {
    'Counterspell': 'Counterspell (Prepared)',     # the witch and wizard feat
    'Eternal Wings': 'Eternal Wings (Nephilim)',   # Foundry also has a sylph one
    "Harbinger's Claw": "Harbinger's Caw",         # the tengu feat; Player Core 2 prints "Claw"
    "Gray Halls's Call": "Boneyard's Call",        # the Boneyard is the Gray Halls in Ea
}


def foundry_names(name):
    """The names Foundry could file a game feat under, most likely first."""
    tried = [name] + ([FOUNDRY_NAMES[name]] if name in FOUNDRY_NAMES else [])
    for ea, golarion in EA_NAMES:
        swapped = re.sub(r'\b' + re.escape(ea) + r'\b', golarion, tried[-1])
        if swapped != tried[-1]:
            tried.append(swapped)
    # "Evasiveness (Rogue)" is one of Foundry's several "Evasiveness" feats.
    tried += [re.sub(r' \([^()]+\)$', '', one) for one in list(tried)]
    for ea, golarion in [('Ciith', 'Lizardfolk'), ('Kailli', 'Ysoki')]:
        tried.append(re.sub(r'\b' + ea + r'\b', golarion, name))
    return list(dict.fromkeys(tried))


def foundry_markup(raw):
    text = re.sub(r'\[\[/act ([\w-]+)[^\]]*\]\](?:\{([^}]*)\})?',
                  lambda found: found.group(2) or found.group(1).replace('-', ' ').title(), raw or '')
    text = re.sub(r'\[\[/r [^\]]*\]\](?:\{([^}]*)\})?', lambda found: found.group(1) or '', text)
    text = re.sub(r'@Damage\[([^\]\[]*(?:\[[^\]]*\])?[^\]]*)\](?:\{([^}]*)\})?',
                  lambda found: found.group(2) or re.sub(r'\[[^\]]*\]', '', found.group(1)), text)
    text = re.sub(r'@Template\[[^\]]*\](?:\{([^}]*)\})?', lambda found: found.group(1) or '', text)
    return foundry_text.to_markup(text)


def foundry_lines(system):
    """The stat lines a Foundry feat carries: {label: markup}."""
    found = {}
    description = (system.get('description') or {}).get('value') or ''
    head = re.split(r'<hr\s*/?>', description, maxsplit=1)[0] if re.search(r'<hr\s*/?>', description) else description
    for label, body in re.findall(r'<p>\s*<strong>\s*(Frequency|Trigger|Requirements?)\s*</strong>(.*?)</p>', head, re.S):
        label = 'Requirements' if label.startswith('Requirement') else label
        text = foundry_markup(body).strip().rstrip(';').strip()
        if text:
            found.setdefault(label, text)
    structured = frequency(system.get('frequency'))
    if structured and 'Frequency' not in found:
        found['Frequency'] = structured
    return found


def load_foundry(checkout):
    feats = {}
    for path in glob.glob(os.path.join(checkout, 'packs', 'pf2e', 'feats', '**', '*.json'), recursive=True):
        held = json.load(open(path, encoding='utf-8'))
        if isinstance(held, dict) and held.get('type') == 'feat' and held.get('name'):
            feats[held['name'].replace('’', "'")] = held.get('system') or {}
    return feats


def load_game(config):
    feats = {}
    for table in TABLES:
        path = os.path.join(config, table + '.yml')
        held = yaml.safe_load(open(path, encoding='utf-8')) or {}
        for name, row in (held.get('pf2e_feats') or {}).items():
            if isinstance(row, dict):
                feats[str(name)] = (table, row)
    return feats


# Words in a feat's text that suggest a stat line the card hasn't got.
MENTIONS = re.compile(r'\*\*(Frequency|Trigger|Requirements?)\*\*|^(Frequency|Trigger|Requirements?) ', re.M)


def plan(game, foundry):
    """({table: {field: {name: text}}}, report)."""
    wanted = {}
    report = {'added': [], 'unmatched': [], 'unplaced': [], 'differs': []}
    for name, (table, row) in sorted(game.items()):
        lifted, rest = lift_bold(row.get('shortdesc'))
        system = next((foundry[one] for one in foundry_names(name) if one in foundry), None)
        if system is None:
            report['unmatched'].append(name)
            continue
        theirs = foundry_lines(system)
        for label in LABELS:
            ours = lifted.get(label) or row.get(label.lower())
            if ours:
                if label in theirs and re.sub(r'\W', '', str(ours).lower()) != re.sub(r'\W', '', theirs[label].lower()):
                    report['differs'].append((name, label, str(ours), theirs[label]))
                continue
            if label in theirs:
                wanted.setdefault(table, {}).setdefault(label.lower(), {})[name] = theirs[label]
                report['added'].append((name, label, theirs[label]))
        for found in MENTIONS.finditer(str(rest).replace('%r', '\n')):
            word = found.group(1) or found.group(2)
            label = 'Requirements' if word.startswith('Requirement') else word
            if not (lifted.get(label) or row.get(label.lower()) or label in theirs):
                report['unplaced'].append((name, label))
    return wanted, report


def review(report):
    lines = ['# Feat stat lines: review list', '']

    def section(title, rows, show):
        lines.extend([f'## {title} ({len(rows)})', ''] + [f'- {show(row)}' for row in rows] + [''])

    section('Lines added from Foundry', report['added'], lambda r: f'{r[0]}, {r[1]}: {r[2]}')
    section('Mentioned in the text but not placed', report['unplaced'], lambda r: f'{r[0]}: {r[1]}')
    section("The game's line and Foundry's differ (the game's kept)", report['differs'],
            lambda r: f'{r[0]}, {r[1]}: game "{r[2]}", Foundry "{r[3]}"')
    section('Feats Foundry has no entry for', report['unmatched'], lambda r: r)
    return '\n'.join(lines)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--foundry', required=True)
    parser.add_argument('--out', required=True)
    parser.add_argument('--config', default=item_text.CONFIG)
    args = parser.parse_args()

    wanted, report = plan(load_game(args.config), load_foundry(args.foundry))

    os.makedirs(args.out, exist_ok=True)
    for table, fields in sorted(wanted.items()):
        text = open(os.path.join(args.config, table + '.yml'), encoding='utf-8', newline='').read()
        # Inserted in reverse, each right after the key, so they read in the card's order.
        for label in reversed(LABELS):
            text, _ = item_text.insert_shortdesc(text, fields.get(label.lower(), {}), key=label.lower())
        open(os.path.join(args.out, table + '.yml'), 'w', encoding='utf-8', newline='').write(text)
    open(os.path.join(args.out, 'feat_review.md'), 'w', encoding='utf-8').write(review(report))
    print(f"{len(report['added'])} lines added, {len(report['unplaced'])} not placed, "
          f"{len(report['differs'])} differ, {len(report['unmatched'])} feats not in Foundry")


if __name__ == '__main__':
    main()
