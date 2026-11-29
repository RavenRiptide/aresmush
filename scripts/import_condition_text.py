#!/usr/bin/env python3
"""Each condition's full rules text, from Foundry, for the Pathfinder Compendium's condition cards.

`pf2e_conditions.yml` gives each condition a one-line `short_descr` and the rules an encounter plays by. This
adds a `description:` line holding Player Core's text, read from Foundry's `packs/pf2e/conditions`, converted
to game markup, with the setting's names swapped in. It writes a copy of the table and a review list to an
output folder. Nothing in `game/config` is written, and `short_descr` is left as it is.

Foundry keeps some text in its language file (`static/lang/en.json`) and points at it with `@Localize[...]`,
so the checkout needs that folder as well as the conditions.

Usage: scripts/import_condition_text.py --foundry CHECKOUT --out DIR [--config DIR]
"""

import argparse
import glob
import json
import os
import re
import sys

import yaml

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import feat_stat_lines  # noqa: E402
import item_text  # noqa: E402

TABLE = 'pf2e_conditions'

# Game conditions Foundry files under another name.
FOUNDRY_NAMES = {'Persistent': 'Persistent Damage'}

# Foundry's own markup that should never reach the table.
LEFTOVER = re.compile(r'@\w+|\[\[|<[a-z/]')


def localized(text, strings):
    """`text` with each `@Localize[PF2E.a.b]` replaced by that entry of Foundry's language file."""
    def lookup(match):
        found = strings
        for part in match.group(1).split('.'):
            if not isinstance(found, dict) or part not in found:
                return match.group(0)
            found = found[part]
        return found if isinstance(found, str) else match.group(0)

    return re.sub(r'@Localize\[([^\]]+)\]', lookup, text or '')


def without_computed_dc(text):
    """A check whose DC Foundry works out from the condition's value ("dc:resolve(5+@item.badge.value)") as a
    plain check. The sentence around it says what the DC is."""
    return re.sub(r'\|dc:resolve\([^)]*\)', '', text)


def condition_links(text):
    """A link to another condition as the prose writes it, all lower case: "off-guard", "wounded 1". The shared
    converter lowers only the first letter, which leaves "off-Guard"."""
    def lower(match):
        return (match.group(2) or match.group(1).rsplit('.', 1)[-1]).lower()

    return re.sub(r'@UUID\[([^\]]*conditionitems[^\]]*)\](?:\{([^}]*)\})?', lower, text)


def markup(raw, strings):
    return feat_stat_lines.foundry_markup(condition_links(without_computed_dc(localized(raw, strings))))


def load_foundry(checkout):
    """{name: description HTML}, and the language file's strings."""
    found = {}
    for path in glob.glob(os.path.join(checkout, 'packs', 'pf2e', 'conditions', '*.json')):
        held = json.load(open(path, encoding='utf-8'))
        if isinstance(held, dict) and held.get('name'):
            found[held['name']] = ((held.get('system') or {}).get('description') or {}).get('value') or ''

    lang = os.path.join(checkout, 'static', 'lang', 'en.json')
    strings = json.load(open(lang, encoding='utf-8')) if os.path.exists(lang) else {}
    return found, strings


def load_game(config):
    held = yaml.safe_load(open(os.path.join(config, TABLE + '.yml'), encoding='utf-8')) or {}
    return {str(name): row for name, row in (held.get(TABLE) or {}).items() if isinstance(row, dict)}


def plan(game, foundry, strings, terms):
    """({name: markup}, report)."""
    wanted = {}
    report = {'added': [], 'kept': [], 'swapped': [], 'flagged': [], 'leftover': [], 'unmatched': [],
              'not_stocked': []}
    used = set()

    for name in sorted(game):
        row = game[name]
        source = FOUNDRY_NAMES.get(name, name)
        if source not in foundry:
            report['unmatched'].append(name)
            continue
        used.add(source)
        if str(row.get('description') or '').strip():
            report['kept'].append(name)
            continue

        text, swapped, flagged = terms.apply(markup(foundry[source], strings))
        wanted[name] = text
        report['added'].append(name)
        report['swapped'] += [(name, found, to) for found, to in swapped]
        report['flagged'] += [(name, found, why) for found, why in flagged]
        report['leftover'] += [(name, found) for found in sorted(set(LEFTOVER.findall(text)))]

    report['not_stocked'] = sorted(set(foundry) - used)
    return wanted, report


def write_table(text, wanted):
    """The table's text with the descriptions added, in its own line endings."""
    crlf = '\r\n' in text
    lf, _ = item_text.insert_shortdesc(text.replace('\r\n', '\n'), wanted, key='description')
    return lf.replace('\n', '\r\n') if crlf else lf


def review(report, wanted):
    lines = ['# Condition text: review list', '']

    def section(title, rows, show):
        lines.extend([f'## {title} ({len(rows)})', ''] + [f'- {show(row)}' for row in rows] + [''])

    section('Setting terms swapped', report['swapped'], lambda r: f'{r[0]}: "{r[1]}" to "{r[2]}"')
    section('Setting terms to look at', report['flagged'], lambda r: f'{r[0]}: "{r[1]}" ({r[2]})')
    section("Foundry markup left in the text", report['leftover'], lambda r: f'{r[0]}: {r[1]}')
    section('Game conditions Foundry has no entry for', report['unmatched'], lambda r: r)
    section('Already had a description (left as it is)', report['kept'], lambda r: r)
    section("Foundry conditions the game doesn't stock (not added)", report['not_stocked'], lambda r: r)

    lines.extend([f'## Text added ({len(wanted)})', ''])
    for name in sorted(wanted):
        lines.extend([f'### {name}', '', wanted[name].replace('%r', '\n').replace('%t', '    '), ''])
    return '\n'.join(lines)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--foundry', required=True)
    parser.add_argument('--out', required=True)
    parser.add_argument('--config', default=item_text.CONFIG)
    args = parser.parse_args()

    foundry, strings = load_foundry(args.foundry)
    terms = item_text.Terms.load(os.path.join(args.config, 'pf2e_setting_terms.yml'))
    wanted, report = plan(load_game(args.config), foundry, strings, terms)

    os.makedirs(args.out, exist_ok=True)
    text = open(os.path.join(args.config, TABLE + '.yml'), encoding='utf-8', newline='').read()
    open(os.path.join(args.out, TABLE + '.yml'), 'w', encoding='utf-8', newline='').write(write_table(text, wanted))
    open(os.path.join(args.out, 'condition_review.md'), 'w', encoding='utf-8').write(review(report, wanted))
    print(f"{len(report['added'])} descriptions added, {len(report['unmatched'])} conditions not in Foundry, "
          f"{len(report['flagged'])} terms to look at, {len(report['leftover'])} markup left over")


if __name__ == '__main__':
    main()
