#!/usr/bin/env python3
"""Item text from the wiki's hand-built item cards, for the Pathfinder Compendium.

The wiki's item pages draw each item with `[[include include:itemstatblock ... |item-desc=<html>]]`. Most of
the game's weapons, armor, gear, and consumables have no text in `game/config`, and those cards do. This reads
them and adds each one's description to its item as a `shortdesc:`, under the game's name for it, in copies of
the item tables. Nothing in `game/config` is written: staff review the copies and the review list, then copy
the rows they want, as with the importers.

  fetch  Read each page's source from a running portal into a folder: the portal's config once (for the API
         address and key, which are kept in memory only), then two read-only requests per page, about one a
         second.
  build  Read that folder, match each card to a game item, convert its text (`item_text.to_markup`), apply
         the setting terms, and write the table copies and `review.md` to the output folder.

Usage:
  scripts/harvest_wiki_item_text.py fetch --portal https://test.example.net --out DIR mechanics:weapons ...
  scripts/harvest_wiki_item_text.py build --sources DIR --out DIR [--terms FILE] [--config DIR]
"""

import argparse
import json
import os
import re
import sys
import time
import urllib.request

import yaml

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import item_text  # noqa: E402

USER_AGENT = 'rules-lookup-script/1.0'

# The wiki's names that differ from the game's in a way the general rules below don't cover.
TYPOS = {'Alacritous Horsehoes': 'Alacritous Horseshoes'}

# One wiki card for every variant: "Dragonplate" is each "Dragonplate (<dragon>)".
FAMILIES = ['Dragonplate', "Dragonslayer's Shield"]

# A card that repeats an earlier card's name on the same page by mistake, and the item it is really for.
REPEATS = {('Living Mantle', 2): 'Living Mantle (Greater)'}

# Staff's decisions on wording the setting terms can't settle, made before the terms are applied: a
# Golarion god made generic, and a language that is Kamin here rather than a rarity.
EDITS = {
    "Martyr's Shield": [('speech (Common and Empyrean)', 'speech (Kamin and Empyrean)'),
                        ('a righteous deity, like Iomedae or Vildeis, who', 'a righteous deity, who')],
}


def edit(name, text):
    """`text` with staff's edits for this item made, and the edits that found nothing to change."""
    missed = []
    for old, new in EDITS.get(name, []):
        if old in text:
            text = text.replace(old, new)
        else:
            missed.append(old)
    return text, missed


def candidates(name):
    """The game names a wiki card's name could be, most likely first."""
    name = name.strip()
    for fancy, plain in item_text.PLAIN.items():
        name = name.replace(fancy, plain)
    for typo, fixed in TYPOS.items():
        name = name.replace(typo, fixed)

    tried = []
    for base in (name, name.replace('-', ' ')):
        tried.append(base)
        # "Flaming (Greater)" is "Greater Flaming"; "Armor Potency (+1)" is "+1 Armor Potency";
        # "Reinforcing Rune (Minor)" is "Minor Reinforcing".
        graded = re.match(r'^(.+?)(?: Rune)? \(([^()]+)\)$', base)
        if graded:
            tried.append(f'{graded.group(2)} {graded.group(1)}')
        # "Leather Armor" before the armor rename lands.
        if base.endswith(' Armor'):
            tried.append(base[:-len(' Armor')])

    seen = []
    for one in tried:
        if one not in seen:
            seen.append(one)
    return seen


def match(name, items):
    """The game items a card is for: [] when none, several for a family."""
    if name in FAMILIES:
        return sorted(one for one in items if one.startswith(name + ' (') and one.endswith(')'))
    for one in candidates(name):
        if one in items:
            return [one]
    # "Helm Of Zeal" is "Helm of Zeal".
    folded = {one.lower(): one for one in items}
    for one in candidates(name):
        if one.lower() in folded:
            return [folded[one.lower()]]
    return []


def cards(source):
    """Each `itemstatblock` include on a page as {'name', 'desc'}, in page order."""
    found = []
    for block in re.findall(r'\[\[include include:itemstatblock(.*?)\n\]\]', source, re.S):
        fields = {}
        for part in re.split(r'\n\|', block)[1:]:
            key, _, value = part.partition('=')
            fields[key.strip()] = value.strip()
        found.append({'name': fields.get('item-name', ''), 'desc': fields.get('item-desc', '')})
    return found


def fetch(portal, pages, out):
    """Each page's current source, saved as `<page>.txt` with `:` written as `__`."""
    def get(url, body=None):
        data = json.dumps(body).encode() if body is not None else None
        request = urllib.request.Request(url, data=data, headers={'User-Agent': USER_AGENT,
                                                                  'Content-Type': 'application/json'})
        return urllib.request.urlopen(request, timeout=60).read().decode('utf-8')

    config = json.loads(get(portal.rstrip('/') + '/game/scripts/aresconfig.js').split('=', 1)[1].strip().rstrip(';'))
    scheme = 'https' if config.get('use_https') else 'http'
    api = f"{scheme}://{config['host']}/api/request" if config.get('use_api_proxy') \
        else f"{scheme}://{config['host']}:{config['api_port']}/request"

    def call(cmd, args):
        time.sleep(1)
        return json.loads(get(api, {'cmd': cmd, 'api_key': config['api_key'], 'args': args, 'auth': None}))

    os.makedirs(out, exist_ok=True)
    for page in pages:
        found = call('wikiPage', {'id': page})
        if 'error' in found:
            print(f'{page}: {found["error"]}')
            continue
        source = call('wikiPageSource', {'page_id': page, 'version_id': found['current_version_id']})
        if 'error' in source:
            print(f'{page}: {source["error"]}')
            continue
        open(os.path.join(out, page.replace(':', '__') + '.txt'), 'w', encoding='utf-8').write(source['text'])
        print(f'{page}: {len(source["text"])} characters')


def harvest(sources, items, terms, deities):
    """What to write and what to tell staff: ({table: {name: text}}, report)."""
    wanted = {}
    report = {'unmatched': [], 'kept': [], 'empty': [], 'unique': [], 'repeated': [], 'families': {},
              'swaps': [], 'flags': [], 'written': 0, 'cards': 0}
    given = {}

    for page, source in sources:
        seen = {}
        for card in cards(source):
            report['cards'] += 1
            name = card['name']
            seen[name] = seen.get(name, 0) + 1
            name = REPEATS.get((name, seen[name]), name)

            targets = match(name, items)
            if not targets:
                report['unmatched'].append((page, card['name']))
                continue
            if len(targets) > 1:
                report['families'][name] = targets

            text = item_text.to_markup(card['desc'])
            if not text:
                report['empty'].append((page, name))
                continue

            text, missed = edit(targets[0], text)
            text, swapped, flagged = terms.apply(text)
            flagged += [(old, "staff's edit found nothing to change; the wiki text has changed") for old in missed]
            flagged += favored_weapons(text, targets[0], deities)

            used = False
            for target in targets:
                entry = items[target]
                if item_text.unique(entry):
                    report['unique'].append((page, target))
                    continue
                if entry['shortdesc']:
                    report['kept'].append((page, target))
                    continue
                if target in given:
                    if given[target][1] != text:
                        report['repeated'].append((page, target, given[target][0]))
                    continue
                given[target] = (page, text)
                wanted.setdefault(entry['table'], {})[target] = text
                report['written'] += 1
                used = True

            # What a card said only matters where its text is used.
            if not used:
                continue
            label = name if len(targets) > 1 else targets[0]
            report['swaps'] += [(label, found, to) for found, to in swapped]
            report['flags'] += [(label, found, why) for found, why in flagged]

    return wanted, report



def favored_weapons(text, item, deities):
    """A god named beside "favored weapon": an Ea god whose weapon isn't this item, or the Ea gods whose
    weapon it is, for a Golarion god."""
    if 'favored weapon' not in text.lower():
        return []
    item = item.lower()
    notes = []
    for god, row in deities.items():
        weapon = str((row or {}).get('fav_weapon') or '').lower()
        if god in text and weapon and weapon not in item:
            notes.append((god, f"is named with a favored weapon, but {god}'s is the {weapon}"))
    owners = [god for god, row in deities.items() if str((row or {}).get('fav_weapon') or '').lower() in item]
    if owners and not any(god in text for god in owners):
        notes.append(('favored weapon', 'the Ea god with this weapon is ' + ', '.join(sorted(owners))))
    return notes


def review(report):
    lines = ['# Wiki item text: review list', '',
             f"{report['cards']} cards read; {report['written']} descriptions added.", '']

    def section(title, rows, show):
        lines.append(f'## {title} ({len(rows)})')
        lines.append('')
        lines.extend(f'- {show(row)}' for row in rows)
        lines.append('')

    section('Cards that match no game item', report['unmatched'], lambda r: f'{r[1]} ({r[0]})')
    section('Families: one card, every variant', sorted(report['families'].items()),
            lambda r: f'{r[0]}: {len(r[1])} items')
    section('Items that already have text (left alone)', report['kept'], lambda r: f'{r[1]} ({r[0]})')
    section('Cards with no description', report['empty'], lambda r: f'{r[1]} ({r[0]})')
    section('Unique items (skipped)', report['unique'], lambda r: f'{r[1]} ({r[0]})')
    section('A second card with different text (first kept)', report['repeated'],
            lambda r: f'{r[1]}: {r[2]} kept, {r[0]} not used')
    section('Setting terms swapped', report['swaps'], lambda r: f'{r[0]}: "{r[1]}" to "{r[2]}"')
    section('For a person to check', report['flags'], lambda r: f'{r[0]}: "{r[1]}", {r[2]}')
    return '\n'.join(lines)


def build(sources_dir, out, terms_path, config):
    sources = []
    for name in sorted(os.listdir(sources_dir)):
        if name.endswith('.txt'):
            sources.append((name[:-4].replace('__', ':'), open(os.path.join(sources_dir, name), encoding='utf-8').read()))

    items = item_text.game_items(config)
    terms = item_text.Terms.load(terms_path)
    deities = (yaml.safe_load(open(os.path.join(config, 'pf2e_deities.yml'), encoding='utf-8')) or {}).get('pf2e_deities') or {}

    wanted, report = harvest(sources, items, terms, deities)

    os.makedirs(out, exist_ok=True)
    for table, rows in sorted(wanted.items()):
        text = open(os.path.join(config, table + '.yml'), encoding='utf-8', newline='').read()
        written, added = item_text.insert_shortdesc(text, rows)
        missed = sorted(set(rows) - set(added))
        if missed:
            report['flags'] += [(name, 'shortdesc', 'its entry could not be found line by line') for name in missed]
        open(os.path.join(out, table + '.yml'), 'w', encoding='utf-8', newline='').write(written)
        print(f'{table}.yml: {len(added)} added')

    open(os.path.join(out, 'review.md'), 'w', encoding='utf-8').write(review(report))
    json.dump({table: rows for table, rows in wanted.items()}, open(os.path.join(out, 'harvest.json'), 'w', encoding='utf-8'),
              ensure_ascii=False, indent=1)
    print(f"{report['cards']} cards, {report['written']} descriptions, {len(report['unmatched'])} unmatched, "
          f"{len(report['flags'])} to check")


def main():
    parser = argparse.ArgumentParser()
    commands = parser.add_subparsers(dest='command', required=True)

    one = commands.add_parser('fetch')
    one.add_argument('--portal', required=True)
    one.add_argument('--out', required=True)
    one.add_argument('pages', nargs='+')

    two = commands.add_parser('build')
    two.add_argument('--sources', required=True)
    two.add_argument('--out', required=True)
    two.add_argument('--terms', default=item_text.TERMS)
    two.add_argument('--config', default=item_text.CONFIG)

    args = parser.parse_args()
    if args.command == 'fetch':
        fetch(args.portal, args.pages, args.out)
    else:
        build(args.sources, args.out, args.terms, args.config)


if __name__ == '__main__':
    main()
