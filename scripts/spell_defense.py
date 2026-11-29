#!/usr/bin/env python3
"""Each spell's Defense line for the Pathfinder Compendium's cards, as a `defense:` field in `pf2e_spells_*.yml`.

Archives of Nethys gives a spell's defense as a line of its own ("basic Reflex", "AC"); Foundry gives a save, a
`basic` flag, and an `attack` flag (`pf2e_spell_mechanics.yml`). Where they differ, staff chose:

- AoN's value, which also means no Defense line where AoN shows none (Heal, Grease, Web) and AoN's
  "(see text)" notes;
- except where AoN's value is Foundry's without "basic", where Foundry's is kept ("basic Will" for Daze).

The field goes in the spell tables, which the spell text importer edits line by line, not in
`pf2e_spell_mechanics.yml`, which `import_foundry_spells.py` rewrites whole.

  fetch  One request to AoN for every spell's defense, saved as JSON.
  build  Report what each spell's field would be; `--write` adds the fields to `game/config`.

Usage:
  scripts/spell_defense.py fetch --out FILE
  scripts/spell_defense.py build --aon FILE [--write] [--config DIR]
"""

import argparse
import glob
import json
import os
import sys
import urllib.request

import yaml

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import item_text  # noqa: E402

SEARCH = 'https://elasticsearch.aonprd.com/aon/_search'
USER_AGENT = 'rules-lookup-script/1.0'


def fetch(out):
    query = {'size': 10000, '_source': ['name', 'saving_throw', 'remaster_id'],
             'query': {'bool': {'filter': [{'term': {'category': 'spell'}}]}}}
    request = urllib.request.Request(SEARCH, data=json.dumps(query).encode(),
                                     headers={'Content-Type': 'application/json', 'User-Agent': USER_AGENT})
    rows = [hit['_source'] for hit in json.load(urllib.request.urlopen(request, timeout=60))['hits']['hits']]
    json.dump(rows, open(out, 'w', encoding='utf-8'), ensure_ascii=False)
    print(f'{len(rows)} spells')


def plain(name):
    return name.replace('’', "'").lower()


def aon_defenses(rows):
    """{lower-case name: defense}, from the current entries only: one with a `remaster_id` is legacy."""
    found = {}
    for row in rows:
        if not row.get('remaster_id'):
            found.setdefault(plain(row['name']), (row.get('saving_throw') or '').strip())
    return found


def foundry_defense(mechanics):
    """Foundry's fields as AoN would write them: "basic Reflex", "AC", "AC and basic Fortitude"."""
    if not mechanics:
        return ''
    save = mechanics.get('save')
    save = (('basic ' if mechanics.get('basic') else '') + save.capitalize()) if save else ''
    if mechanics.get('attack'):
        return 'AC and ' + save if save else 'AC'
    return save


def decide(aon, foundry):
    """The field's value, or '' for none."""
    if aon.lower() == foundry.lower():
        return aon
    if foundry.lower() == 'basic ' + aon.lower():
        return foundry
    return aon


def build(aon_path, config, write):
    aon = aon_defenses(json.load(open(aon_path, encoding='utf-8')))
    mechanics = (yaml.safe_load(open(os.path.join(config, 'pf2e_spell_mechanics.yml'), encoding='utf-8')) or {}).get('pf2e_spell_mechanics') or {}

    unmatched, kept_foundry, counts = [], [], {'set': 0, 'none': 0}
    for path in sorted(glob.glob(os.path.join(config, 'pf2e_spells_*.yml'))):
        spells = (yaml.safe_load(open(path, encoding='utf-8')) or {}).get('pf2e_spells') or {}
        wanted = {}
        for name in spells:
            if plain(name) not in aon:
                unmatched.append(name)
                continue
            theirs = foundry_defense(mechanics.get(name))
            value = decide(aon[plain(name)], theirs)
            if value and value != aon[plain(name)]:
                kept_foundry.append((name, value))
            if value:
                wanted[name] = value
                counts['set'] += 1
            else:
                counts['none'] += 1
        text = open(path, encoding='utf-8', newline='').read()
        written, added = item_text.insert_shortdesc(text, wanted, key='defense')
        if write and written != text:
            open(path, 'w', encoding='utf-8', newline='').write(written)
        print(f'{os.path.basename(path)}: {len(added)} {"added" if write else "to add"}')

    print(f"{counts['set']} with a defense, {counts['none']} without; Foundry's kept for {len(kept_foundry)}: "
          + ', '.join(name for name, _ in kept_foundry))
    if unmatched:
        print('not on AoN: ' + ', '.join(unmatched))


def main():
    parser = argparse.ArgumentParser()
    commands = parser.add_subparsers(dest='command', required=True)
    one = commands.add_parser('fetch')
    one.add_argument('--out', required=True)
    two = commands.add_parser('build')
    two.add_argument('--aon', required=True)
    two.add_argument('--write', action='store_true')
    two.add_argument('--config', default=item_text.CONFIG)
    args = parser.parse_args()
    if args.command == 'fetch':
        fetch(args.out)
    else:
        build(args.aon, args.config, args.write)


if __name__ == '__main__':
    main()
