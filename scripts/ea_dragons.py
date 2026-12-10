#!/usr/bin/env python3
"""Ea's dragons, applied to what the Foundry importers write.

`game/config/pf2e_dragons.yml` says which of Pathfinder's dragons Ea keeps and what each becomes. Dragon Form's
and Dragon Instinct's choices and the bestiary's names are generated files, so the importers call this on what
they write, and running this script applies it to the files as they stand. It also copies each kept dragon's
tradition, breath damage type, save and breath shape from Dragon Form back into `pf2e_dragons.yml`, where the
Pathfinder Compendium reads them. Running it twice changes nothing.

Usage: scripts/ea_dragons.py [--write]
"""

import argparse
import glob
import json
import os
import re

import yaml

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONFIG = os.path.join(ROOT, 'game', 'config')
BESTIARY = os.path.join(ROOT, 'game', 'bestiary')
HOUSE = 'house.yml'

PHYSICAL = {'bludgeoning', 'piercing', 'slashing'}


def table():
    held = yaml.safe_load(open(os.path.join(CONFIG, 'pf2e_dragons.yml'), encoding='utf-8'))

    return held['pf2e_dragons']['replaces']


def row_for(name):
    """The table's row for a dragon by its Pathfinder name, or by its Ea one where it has already been renamed."""
    rows = table()

    return rows.get(name) or next((row for row in rows.values() if row['name'] == name), None)


def renamed(choice, suffix):
    row = row_for(choice['label'].replace(' Dragon', ''))

    if not row:
        return None

    return {'label': f"{row['name']}{suffix}", 'value': dict(choice['value'], dragonType=row['name'].lower())}


def choices(line, suffix):
    indent, _, held = line.partition('choices: ')
    kept = [one for one in (renamed(choice, suffix) for choice in json.loads(held)) if one]

    return f"{indent}choices: {json.dumps(sorted(kept, key=lambda one: one['label']), ensure_ascii=False)}"


def breath_traits(line, text):
    """A dragon whose damage is physical adds no trait to its breath, which is who this predicate leaves out."""
    indent, _, held = line.partition('predicate: ')
    damage = {}
    forms = json.loads(text.split('"Spell Effect: Dragon Form":', 1)[1].split('choices: ', 1)[1].split('\n', 1)[0])

    for form in forms:
        row = row_for(form['label'].replace(' Dragon', ''))

        if row:
            damage[row['name'].lower()] = row.get('damage') or form['value']['damageType']

    left = sorted(f'dragon-form:{name}' for name, kind in damage.items() if kind in PHYSICAL)

    return f"{indent}predicate: {json.dumps([{'nor': left}], ensure_ascii=False)}"


def in_entry(text, header, change):
    """Each line of one entry of a catalogue, as `change` leaves it."""
    lines = text.split('\n')
    at = lines.index(next(line for line in lines if line.rstrip('\r') == header))

    for index in range(at + 1, len(lines)):
        line = lines[index]

        if re.match(r'  \S', line):
            break

        end = '\r' if line.endswith('\r') else ''
        lines[index] = change(line.rstrip('\r')) + end

    return '\n'.join(lines)


def dragon_form(text):
    def change(line):
        if line.lstrip().startswith('choices: ') and '"dragonType"' in line:
            return choices(line, ' Dragon')
        if '"nor"' in line and 'dragon-form:' in line:
            return breath_traits(line, text)

        return line

    return in_entry(text, '  "Spell Effect: Dragon Form":', change)


def dragon_instinct(text):
    """Labelled as a barbarian's pick is recorded: `Terra`."""
    def change(line):
        return choices(line, '') if line.lstrip().startswith('choices: ') and '"dragonType"' in line else line

    return in_entry(text, '  "Dragon Instinct":', change)


# The facts about a dragon a rules card shows, in the order the table writes them: "Avarice: occult, poison, Fortitude,
# cone". Copied from Dragon Form's choices, so the dragons have one home that the Pathfinder Compendium reads.
BREATH_KEYS = ('tradition', 'damage', 'save', 'breath')


def breath_table(effects_text):
    """Each Ea dragon's tradition, breath damage type, save and breath shape, by its Ea name, from Dragon Form's choices
    as this script leaves them."""
    entry = effects_text.split('"Spell Effect: Dragon Form":', 1)[1]
    forms = json.loads(entry.split('choices: ', 1)[1].split('\n', 1)[0])

    out = {}

    for form in forms:
        value = form['value']
        name = form['label'].replace(' Dragon', '')
        out[name] = {'tradition': value['tradition'], 'damage': value['damageType'],
                     'save': value['saveType'].capitalize(), 'breath': value['breathShape']}

    return out


def flow(mapping):
    """A row as the table writes it: `{ name: Avarice, tradition: occult, ... }`, its name first and the breath next."""
    order = ['name', *BREATH_KEYS]
    keys = order + [key for key in mapping if key not in order]

    return '{ ' + ', '.join(f'{key}: {mapping[key]}' for key in keys if key in mapping) + ' }'


def dragon_rows(text, breath):
    """`pf2e_dragons.yml` with each kept dragon's row carrying its breath. A row's own `damage` stays: it is what the
    game uses for that dragon."""
    def change(found):
        indent, golarion, held = found.group(1), found.group(2), yaml.safe_load(found.group(3))
        facts = breath.get(held.get('name'), {})
        merged = {**held, **{key: value for key, value in facts.items() if key not in held}}

        return f'{indent}{golarion}: {flow(merged)}'

    return re.sub(r'^( {4})(\w[\w ]*): (\{[^}\n]*\})', change, text, flags=re.M)


SPELL_TABLE_HEAD = '**Dragon** | **Tradition** | **Speeds** | **Dragon Breath** | **Saving Throw**'


def dragon_form_text(text):
    """Dragon Form's table of dragons, in a spell's text as `import_foundry_spell_text.py` writes it, with only Ea's
    dragons, by their Ea names, in alphabetical order. A dragon's tradition, breath and save are its row's in
    `pf2e_dragons.yml`, which are what the game uses; its speeds stay as the spell lists them. Text without the table
    comes back as it was."""
    if SPELL_TABLE_HEAD not in text:
        return text

    head_at = text.index(SPELL_TABLE_HEAD)
    rest = text[head_at + len(SPELL_TABLE_HEAD):]
    rows = re.match(r'((?:%r\*\*[^*]+\*\* \|[^%]*)*)', rest).group(1)
    rows_out = []

    for line in rows.split('%r')[1:]:
        golarion = re.match(r'\*\*([^*]+)\*\*', line).group(1)
        row = table().get(golarion)
        if not row:
            continue
        speeds = line.split(' | ')[2]
        rows_out.append((row['name'], f"**{row['name']}** | {row['tradition'].capitalize()} | {speeds} | "
                                      f"{row['breath'].capitalize()} of {row['damage']} | {row['save']}"))

    body = ''.join('%r' + line for _, line in sorted(rows_out))
    return text[:head_at] + SPELL_TABLE_HEAD + body + rest[len(rows):]


def creature_name(name):
    """What a creature in the bestiary is called in Ea."""
    found = re.match(r'(\w+) (Dragon|Archdragon)\b(.*)', name, re.S)
    row = table().get(found.group(1)) if found else None

    return f'{row["name"]} {found.group(2)}{found.group(3)}' if row else name


def bestiary_names(text):
    return re.sub(r'^"([^"]+)":', lambda line: f'{json.dumps(creature_name(line.group(1)), ensure_ascii=False)}:', text,
                  flags=re.M)


def rewrite(path, change, write):
    before = open(path, encoding='utf-8', newline='').read()
    after = change(before)

    if write and after != before:
        open(path, 'w', encoding='utf-8', newline='').write(after)

    return after != before


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--write', action='store_true')
    args = parser.parse_args()

    changed = [rewrite(os.path.join(CONFIG, 'pf2e_effects.yml'), dragon_form, args.write) and 'pf2e_effects.yml',
               rewrite(os.path.join(CONFIG, 'pf2e_class_features.yml'), dragon_instinct, args.write) and 'pf2e_class_features.yml']

    effects = open(os.path.join(CONFIG, 'pf2e_effects.yml'), encoding='utf-8', newline='').read()
    breath = breath_table(dragon_form(effects))
    changed.append(rewrite(os.path.join(CONFIG, 'pf2e_dragons.yml'), lambda text: dragon_rows(text, breath), args.write)
                   and 'pf2e_dragons.yml')

    for path in sorted(glob.glob(os.path.join(BESTIARY, '*.yml'))):
        if os.path.basename(path) != HOUSE:
            changed.append(rewrite(path, bestiary_names, args.write) and os.path.basename(path))

    print('written' if args.write else 'dry run')
    print('\n'.join(f'  {name}' for name in changed if name) or '  nothing to change')


if __name__ == '__main__':
    main()
