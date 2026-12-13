#!/usr/bin/env python3
"""Assistive items, from Foundry's equipment pack, into `pf2e_assistiveitems.yml`.

Assistive items are a category of their own (`assistive` to the vendor and to `gear/equip`): canes,
prostheses, wheelchairs and the like, and the companion chairs and guide harness an animal companion
wears. Each name in `NAMES` is read from the pack and written as a catalogue row in the shape the other
gear tables use:

    Cane:
      shortdesc: "..."     # the description as game markup, with Golarion words made Ea's
      bulk: 0.1            # 0.1 is light
      level: 0
      price: 50            # in copper
      traits: []
      rules: [...]         # Foundry's rule elements, where the item has any
      ridden: true         # a wheelchair: its own Bulk doesn't count while it's equipped (`Pf2egear::Bulk`)
      assistive_spend: true  # magical: given by staff after the Magical Assistive Items RPP spend
                             # (`Pf2e::AssistiveSpend`); the vendor neither sells nor buys it

The file is written whole, so a hand change to it is lost at the next import; `import_foundry.py --check`
says when one has been made. Chair Storage is an assistive item too, but Foundry keeps it as a container,
so it lives in `pf2e_bags.yml` by hand rather than here, and the Batsbreath Cane is a specific magic
weapon, so it lives in `pf2e_weapons.yml` by hand, marked `assistive_spend` there too.

Usage: scripts/import_foundry_assistive.py /path/to/foundryvtt-pf2e [--write]
"""

import argparse
import glob
import json
import os
import re
import sys

import yaml

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import foundry_source  # noqa: E402
import item_text  # noqa: E402
from import_foundry_rules import enrich  # noqa: E402
from import_foundry_spell_text import GLYPHS, resolve_uuid  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONFIG = os.path.join(ROOT, 'game', 'config')
OUT = os.path.join(CONFIG, 'pf2e_assistiveitems.yml')
SECTION = 'pf2e_assistiveitems'

# The items the game sells, by Foundry's name. Player Core's and Treasure Vault (Remastered)'s mundane ones.
NAMES = [
    'Basic Companion Chair',
    'Basic Face Mask',
    'Cane',
    'Corrective Lenses',
    'Crutch',
    'Guide Harness',
    'Hearing Aid',
    'Prosthesis',
    "Traveler's Chair",
    "Traveling Companion's Chair",
    'Wheelchair',
] + [
    # Treasure Vault (Remastered)'s magical ones, behind the RPP spend.
    'Aether Appendage',
    'Apparition Gloves',
    'Bloodhound Olfactory Stimulators',
    'Chair of Inventions',
    'Confabulator',
    'Empathy Charm',
    'Falconsight Eye',
    "Gossip's Eye",
    'Magical Hearing Aid',
    'Magical Prosthetic Eye',
    'Olfactory Stimulators',
    'Spyglass Eye',
    'Wand Cane',
]

# The magical ones, which come only from staff through the Magical Assistive Items RPP spend.
SPEND = NAMES[NAMES.index('Aether Appendage'):]

# The wheelchairs. Player Core: "The wheelchair's own Bulk doesn't count against your Bulk limit while riding
# in the wheelchair; it's listed in case you need to carry the wheelchair separately." Foundry has no field
# for it, so it's named here.
RIDDEN = ['Chair of Inventions', "Traveler's Chair", 'Wheelchair']

# Golarion words the setting terms don't swap, cut from the text: (item, Foundry's words, ours).
TEXT_FIXES = [
    ("Gossip's Eye", 'among Taldan high society', 'among high society'),
]

HEADER = """# Assistive items: what a character uses to see, hear, move, or breathe, and what their animal companion
# wears to move. Written whole by scripts/import_foundry_assistive.py from Foundry's equipment pack; add a
# name to its NAMES and import again rather than editing a row here. Prices are in copper. A row marked
# assistive_spend comes only from staff (item/give) through its RPP spend: the vendor neither sells nor buys it.
"""

COPPER = {'pp': 1000, 'gp': 100, 'sp': 10, 'cp': 1}


def pack(checkout):
    """Every equipment item by name."""
    out = {}

    for path in glob.glob(os.path.join(checkout, 'packs', 'pf2e', 'equipment', '**', '*.json'), recursive=True):
        doc = json.load(open(path, encoding='utf-8'))

        if isinstance(doc, dict) and doc.get('name'):
            out[doc['name']] = doc

    return out


def price(system):
    held = (system.get('price') or {}).get('value') or {}

    return sum(COPPER[coin] * int(count) for coin, count in held.items() if coin in COPPER)


def bulk(system):
    value = (system.get('bulk') or {}).get('value') or 0

    return 0.1 if value == 0.1 else value


def foundry_text(raw):
    """A description's HTML as game markup: its links as the words they show (an effect's link dropped, as
    the spell text drops it), its action glyphs as the `[1]` and `[f]` tokens the cards draw."""
    text = re.sub(r'@UUID\[([^\]]*)\](?:\{([^}]*)\})?', resolve_uuid, raw or '')
    text = enrich(text)
    text = re.sub(r'<span class="action-glyph">\s*([^<\s]+)\s*</span>',
                  lambda found: GLYPHS.get(found.group(1).lower(), found.group(1)), text)

    return re.sub(r'(%r)+\Z', '', item_text.to_markup(text))


def row(doc, terms):
    """The catalogue row for one item, and what the setting terms flagged in its text."""
    system = doc['system']
    text, _swapped, flagged = terms.apply(foundry_text((system.get('description') or {}).get('value')))
    for item, old, new in TEXT_FIXES:
        if doc['name'] == item:
            text = text.replace(old, new)

    out = {
        'shortdesc': text,
        'bulk': bulk(system),
        'level': (system.get('level') or {}).get('value') or 0,
        'price': price(system),
        'traits': list((system.get('traits') or {}).get('value') or []),
    }

    rarity = (system.get('traits') or {}).get('rarity')
    if rarity and rarity != 'common':
        out['rarity'] = rarity

    if system.get('rules'):
        out['rules'] = system['rules']

    if doc['name'] in RIDDEN:
        out['ridden'] = True

    if doc['name'] in SPEND:
        out['assistive_spend'] = True

    return out, flagged


def build(items, terms):
    """The catalogue, the names Foundry doesn't have, and what to look at in the text."""
    catalogue = {}
    missing = []
    flags = []

    for name in NAMES:
        doc = items.get(name)

        if not doc:
            missing.append(name)
            continue

        catalogue[name], flagged = row(doc, terms)
        flags.extend((name, found, why) for found, why in flagged)

    return catalogue, missing, flags


def rendered(catalogue):
    body = yaml.safe_dump({SECTION: catalogue}, sort_keys=False, default_flow_style=False, allow_unicode=True,
                          width=1000)

    return '---\n' + HEADER + body


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('checkout')
    parser.add_argument('--write', action='store_true')
    args = parser.parse_args()

    catalogue, missing, flags = build(pack(args.checkout), item_text.Terms.load())

    print(f'{len(catalogue):5d}  assistive items')
    for name in missing:
        print(f'  not in their pack: {name}')
    for name, found, why in flags:
        print(f'  look at {name}: "{found}" ({why})')

    if missing:
        print('not written: every name must be in the pack')
        return 1

    if not args.write:
        return 0

    with open(OUT, 'w', encoding='utf-8', newline='\n') as handle:
        handle.write(rendered(catalogue))

    foundry_source.record(args.checkout, __file__, [OUT])

    return 0


if __name__ == '__main__':
    sys.exit(main())
