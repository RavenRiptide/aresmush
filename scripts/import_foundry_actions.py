#!/usr/bin/env python3
"""Foundry's actions, as a catalogue of things a character can do.

Two kinds of thing are actions. Their `actions` pack holds the basic, skill and class actions - Take
Cover, Rage, Hunt Prey. And a great many feats are themselves actions - a stance, a reaction - which our
feat catalogue already holds, so only what makes them actions is added here: what they cost, and the
effect they put on the one who uses them.

That effect is Foundry's `selfEffect`: using Rage puts you under Effect: Rage. It names an effect in
`pf2e_effects.yml`, and using the action is what applies it.

An action that rolls a check against someone carries what Foundry's action macro
(`src/module/system/action-macros/`) says about that check: the statistic it rolls, the defence it is
against or the DC it sets, the options it declares (`action:trip`, `inflicts:prone`), the modifiers it
carries, and the note for each outcome. The macros are code, but every one hands the same object literal
to `SingleCheckAction`, so the literal is read as data.

What an outcome does to someone - Trip's success knocks the target prone - is in the note as words, and
the words are not regular enough to act on: Grapple's critical failure lets the target choose. So what
the engine applies lives in `game/config/pf2e_action_consequences.yml`, written from those notes, where a
GM can change it without running this.

A reaction that is a Strike - Reactive Strike's "Make a melee Strike against the triggering creature" -
says so under `strike`: `melee` where only a melee Strike will do, `any` otherwise. An action that is
several Strikes - Flurry of Blows' "Make two unarmed Strikes." - says how many under `strikes`, and
`attack` where they must be unarmed, melee or ranged; an action that is a Strike and something more -
Deadly Aim's "Make a ranged Strike" - is one. Using either rolls the Strikes.

The rules an action carries for as long as a character owns it are counted here and written by
`import_foundry_rules.py --only actions`, which runs after this.

Usage: scripts/import_foundry_actions.py /path/to/foundryvtt-pf2e [--write]
"""

import argparse
import collections
import glob
import json
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import foundry_source  # noqa: E402
import import_foundry_rules as rules  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONFIG = os.path.join(ROOT, 'game', 'config')
OUT = 'pf2e_actions.yml'

# A heading or a list item starts a line of its own, as a paragraph does: "Sample Balance Tasks", then
# a line for each proficiency rank.
LINE_ENDS = re.compile(r'</h[1-6]>|</li>', re.I)


def description(system):
    """An action's description in full, as our config writes it."""
    return rules.plain(LINE_ENDS.sub('</p>', (system.get('description') or {}).get('value') or ''))

# What an action costs, in Foundry's own words.
TYPES = {'action', 'reaction', 'free', 'passive'}


# Their actions pack is filed by whose an action is: these folders are everyone's, and any other - a
# class, an archetype, an ancestry, a heritage - belongs to whoever has the feat or feature of its name.
COMMON = {'basic', 'skill', 'exploration', 'downtime'}

# The books the game takes its actions from (`publication.title`). An action from any other is left out.
PUBLICATIONS = {'Pathfinder Player Core', 'Pathfinder Player Core 2', 'Pathfinder GM Core'}

# Actions Foundry files under an older book that a book the game uses reprints, by the book that does.
REPRINTED = {
    'Flurry of Blows': 'Pathfinder Player Core 2',
    'Rampaging Ferocity': 'Pathfinder Player Core',
    'Soaring Flight': 'Pathfinder Player Core 2',
    'The Bigger They Are': 'Pathfinder Player Core 2',
}

# Actions Emblem of Ea calls by a name of its own, as its arvek's Manabane heritage calls Elfbane's.
RENAMED = {'Resist Elf Magic': 'Resist Magic'}

# Downtime activities from those books the game does not run, and why: each is done outside a scene.
LEFT_OUT = {
    'Earn Income': 'not run in the game',
    'Long-Term Rest': "the GM's encounter/rest",
    'Retraining': 'done through requests, not in a scene',
}

# A reaction whose effect is a Strike at whoever triggered it, and whether it has to be a melee one.
STRIKES = re.compile(r'[Mm]ake an? (melee )?Strike against the triggering (?:creature|foe)')
SEVERAL = re.compile(r'[Mm]ake (two|three) (unarmed )?Strikes\.')
COUNTS = {'two': 2, 'three': 3}

# An action that is a Strike and something more - Combat Assessment, Deadly Aim, a finisher - is one
# Strike of the kind it names, made with the action's own rules on.
ONE = re.compile(r'\b(?:[Mm]ake|can make) an? ((?:(?!two\b|three\b|Strike\b)[\w-]+ ){0,4})Strike\b')
NOT_ONE = re.compile(r'\b(?:two|three) (?:\w+ )?Strikes\b|Strike twice')


MACROS = 'src/module/system/action-macros'

OUTCOMES = ['criticalSuccess', 'success', 'failure', 'criticalFailure']


def macro_sources(checkout):
    listed = subprocess.run(['git', '-C', checkout, 'ls-tree', '-r', '--name-only', 'HEAD', MACROS],
                            capture_output=True, text=True, encoding='utf-8').stdout.split()

    for path in listed:
        if path.endswith('.ts'):
            yield path, subprocess.run(['git', '-C', checkout, 'show', f'HEAD:{path}'],
                                       capture_output=True, text=True, encoding='utf-8').stdout


def literal(text, start):
    """The object literal opening at `start`, to its matching brace."""
    depth = 0

    for index in range(start, len(text)):
        if text[index] == '{':
            depth += 1
        elif text[index] == '}':
            depth -= 1
            if depth == 0:
                return text[start:index + 1]

    return None


def as_json(source, constants):
    """A TypeScript object literal as JSON: template strings filled from the file's constants, keys
    quoted, trailing commas dropped. Anything that is an expression rather than data comes back None."""
    source = re.sub(r'(?m)(?:^|\s)//[^\n]*', '', source)
    source = re.sub(r'`([^`]*)`', lambda found: json.dumps(
        re.sub(r'\$\{(\w+)\}', lambda one: constants.get(one.group(1), ''), found.group(1))), source)
    source = re.sub(r'([{,]\s*)([A-Za-z_]\w*)\s*:', r'\1"\2":', source)
    source = re.sub(r',(\s*[}\]])', r'\1', source)

    try:
        return json.loads(source)
    except json.JSONDecodeError:
        return None


def checks(checkout, found):
    """Every check action a macro declares, by its English name."""
    out = {}

    for path, text in macro_sources(checkout):
        # A `SimpleAction` - Stand, Drop Prone - rolls nothing; what it does is in
        # `pf2e_action_consequences.yml` under `always`.
        if 'SingleCheckAction' not in text and 'simpleRollActionCheck' not in text:
            continue

        constants = dict(re.findall(r'const (\w+) = "([^"]*)"', text))
        opened = re.search(r'(?:new SingleCheckAction\(|super\()\s*\{', text)
        data = as_json(literal(text, opened.end() - 1), constants) if opened else legacy(text, constants)

        if not data or 'name' not in data:
            continue

        weapons = re.search(r'getBestEquippedItemForAction\([^,]+,\s*(\[[^\]]*\])', text)
        name = rules.translated(data['name'], found)
        out[name] = check_of(data, found, json.loads(weapons.group(1)) if weapons else [])

    return out


def listed(found):
    """A list literal as a list, or nothing where it holds an expression rather than words."""
    if not found:
        return []

    try:
        return json.loads(re.sub(r',(\s*\])', r'\1', found.group(1)))
    except json.JSONDecodeError:
        return []


def legacy(text, constants):
    """A macro older than `SingleCheckAction` hands the same facts to `simpleRollActionCheck` as
    separate expressions: the skill and the DC as defaults, the options as a constant, a note per
    outcome by its key."""
    if 'simpleRollActionCheck' not in text:
        return None

    title = re.search(r'title:\s*"([^"]+)"', text)
    skill = re.search(r'options\?\.skill \?\? "([^"]+)"', text)
    dc = re.search(r'options\.difficultyClass \?\? "([^"]+)"', text)
    options = re.search(r'const rollOptions = (\[[^\]]*\])', text)
    traits = re.search(r'traits:\s*(\[[^\]]*\])', text)
    notes = re.findall(r'note\(selector,\s*"([^"]+)",\s*"(\w+)"\)', text)

    if not title:
        return None

    slug = re.search(r'"action:([\w-]+)"', options.group(1)) if options else None
    declared = listed(options)

    return {'name': title.group(1), 'slug': slug.group(1) if slug else None,
            'statistic': skill.group(1) if skill else None,
            'difficultyClass': dc.group(1) if dc else None,
            'traits': listed(traits),
            'rollOptions': [one for one in declared if not one.startswith('action:')],
            'notes': [{'outcome': [outcome], 'text': f'{prefix}.Notes.{outcome}'} for prefix, outcome in notes]}


def check_of(data, found, weapon_traits):
    statistic = data.get('statistic')
    dc = data.get('difficultyClass')
    check = {'slug': data.get('slug'),
             'statistic': statistic if isinstance(statistic, list) else (statistic or None),
             'options': [f"action:{data.get('slug')}"] + list(data.get('rollOptions') or [])}

    if isinstance(dc, dict):
        check['dc'] = dc.get('value')
    elif dc:
        check['against'] = dc
    if weapon_traits:
        check['weapon_traits'] = weapon_traits
    if data.get('modifiers'):
        check['modifiers'] = [{'label': rules.translated(one.get('label'), found), 'value': one.get('modifier'),
                               'type': one.get('type', 'untyped'), 'predicate': one.get('predicate')}
                              for one in data['modifiers']]

    notes = notes_of(data.get('notes'), found)
    if notes:
        check['notes'] = notes

    variants = {}
    for variant in data.get('variants') or []:
        own = {'name': rules.translated(variant.get('name'), found)}
        if variant.get('statistic'):
            own['statistic'] = variant['statistic']
        if notes_of(variant.get('notes'), found):
            own['notes'] = notes_of(variant.get('notes'), found)
        variants[variant.get('slug')] = own
    if variants:
        check['variants'] = variants

    return check


def notes_of(notes, found):
    out = {}

    for note in notes or []:
        text = rules.translated(note.get('text'), found)
        text = re.sub(r'\A(?:Critical Success|Critical Failure|Success|Failure)\s+', '', text or '')
        for outcome in note.get('outcome') or []:
            out[outcome] = text

    return {outcome: out[outcome] for outcome in OUTCOMES if outcome in out}


def documents(checkout, pack):
    base = os.path.join(checkout, 'packs', 'pf2e', pack)

    for path in sorted(glob.glob(os.path.join(base, '**', '*.json'), recursive=True)):
        try:
            doc = json.load(open(path, encoding='utf-8'))
        except Exception:
            continue

        if isinstance(doc, dict) and isinstance(doc.get('system'), dict) and doc.get('name'):
            doc['_folders'] = os.path.relpath(os.path.dirname(path), base).split(os.sep)
            yield doc


def effect_names():
    import yaml

    return set((yaml.safe_load(open(os.path.join(CONFIG, 'pf2e_effects.yml'), encoding='utf-8')) or {}).get('pf2e_effects', {}))


def stocked_feats():
    import yaml

    names = set()

    for path in glob.glob(os.path.join(CONFIG, 'pf2e_feat_*.yml')):
        for block in (yaml.safe_load(open(path, encoding='utf-8')) or {}).values():
            if isinstance(block, dict):
                names |= set(block)

    return names


def attack_kind(words):
    """The kind of attack "Make a ranged weapon Strike" asks for: unarmed, ranged or melee, or any for
    "a weapon or unarmed Strike" and a Strike named for its attack - "a tiger claw Strike"."""
    said = words.lower().split()
    if 'or' in said:
        return None
    if 'unarmed' in said:
        return 'unarmed'
    if {'ranged', 'thrown', 'firearm'} & set(said):
        return 'ranged'
    return 'melee' if 'melee' in said else None


def entry_of(doc, source, effects, counted):
    system = doc['system']
    kind = (system.get('actionType') or {}).get('value') or 'passive'
    cost = (system.get('actions') or {}).get('value')
    effect = (system.get('selfEffect') or {}).get('name')

    for rule in system.get('rules') or []:
        if isinstance(rule, dict):
            counted[rule.get('key')] += 1

    entry = {'from': source, 'type': kind if kind in TYPES else 'passive',
             'traits': (system.get('traits') or {}).get('value') or []}

    # Whose it is: everyone's, or what kind of thing grants it - a class, an archetype, a heritage.
    if source == 'action':
        folders = doc.get('_folders') or ['']
        entry['for'] = 'everyone' if folders[0] in COMMON else folders[0]

    if cost:
        entry['cost'] = cost
    if system.get('category'):
        entry['category'] = system['category']
    if system.get('frequency'):
        entry['frequency'] = {'max': system['frequency'].get('max', 1), 'per': system['frequency'].get('per')}
    if effect:
        entry['self_effect'] = effect if effect in effects else None
        if effect not in effects:
            counted[f'a self-effect our catalogue lacks: {effect}'] += 1
    text = description(system)
    entry['_text'] = text
    struck = STRIKES.search(text) if kind == 'reaction' else None
    if struck:
        entry['strike'] = 'melee' if struck.group(1) else 'any'
    several = SEVERAL.search(text) if kind == 'action' else None
    if several:
        entry['strikes'] = {'count': COUNTS[several.group(1)], **({'attack': 'unarmed'} if several.group(2) else {})}
    if source == 'action':
        entry['description'] = text

    return entry


def value(held):
    if isinstance(held, bool):
        return 'true' if held else 'false'
    if held is None:
        return 'null'
    if isinstance(held, (int, float)):
        return str(held)

    return json.dumps(held, ensure_ascii=False)


# Actions Ea house-rules, written over what the import gives: a field's new value, and for a check, the
# outcome notes that change. Craft is narrative or commissioned (staff give the item); there are no
# days of progress.
HOUSE_RULED = {
    'Craft': {
        'description': (
            "You can make an item from raw materials. You need the Alchemical Crafting skill feat to create "
            "alchemical items and the Magical Crafting skill feat to create magic items.%r"
            "To Craft an item, you must meet the following requirements:%r"
            "%t- The item is your level or lower. An item that doesn't list a level is level 0. If the item is 9th "
            "level or higher, you must be a master in Crafting, and if it's 17th or higher, you must be legendary.%r"
            "%t- The item must be common, or you must otherwise have access to it.%r"
            "%t- You have an appropriate set of tools and, in many cases, a workshop. For example, you need access "
            "to a smithy to forge a metal shield, or an alchemist's lab to produce alchemical items.%r"
            "%t- You must supply raw materials worth at least half the item's Price. You always expend at least "
            "that amount of raw materials when you Craft successfully. If you're in a settlement, you can usually "
            "spend currency to get the amount of raw materials you need, except in the case of rarer precious "
            "materials.%r"
            "**Narrative crafting** You must spend a GM-determined amount of time at work, and at the end of that "
            "time, you attempt a Crafting check. The GM determines the DC to Craft the item based on its level, "
            "rarity, and other circumstances.%r"
            "If your attempt to create the item is successful, you expend the raw materials you supplied. You then "
            "pay the remaining portion of the item's Price in materials to complete the item immediately.%r"
            "Success Your attempt is successful.%r"
            "Critical Failure You fail to complete the item. You ruin 10% of the raw materials you supplied, but "
            "you can salvage the rest. If you want to try again, you must start over.%r"
            "**Commission crafting** See the Crafting page on the wiki."),
        'notes': {'criticalSuccess': 'Your attempt is successful.', 'success': 'Your attempt is successful.'},
    },
}


# Foundry's damage formulas that come out in words beside the book's own sentence about how the damage
# grows, so the words say it twice ("(1d4 per 2 levels, rounded up) ... At 3rd level and every 2 levels
# thereafter, the damage increases by 1d4"). Each becomes the damage at the lowest level, as the book has it.
REWORDED = {
    'Toxic Skin': [('(1d4 per 2 levels, rounded up)', '1d4')],
    'Primal Howl': [('(1d6 per 2 levels)', '1d6')],
    'Shed Spirit': [('(6d6, and 2d6 more every 2 levels from 9th level)', '6d6')],
    'Stitching Strike': [('(6d6, and 2d6 more every 2 levels from 9th level)', '6d6')],
}


# Checks Foundry's action macros leave out or leave without a DC: Battle Medicine has no macro, and
# Treat Wounds' macro asks for the DC when it's rolled. Both roll Medicine against the trained DC, 15.
# A check here takes the place of the macro's, or fills in the fields it lacks.
CHECKS = {
    'Battle Medicine': {'slug': 'battle-medicine', 'statistic': 'medicine', 'options': ['action:battle-medicine'],
                        'dc': 15},
    'Treat Wounds': {'dc': 15},
}


def checked(entries):
    """Apply `CHECKS`."""
    for name, check in CHECKS.items():
        entries[name]['check'] = {**(entries[name].get('check') or {}), **check}


# Roll notes that Foundry's action macro writes as formulas ("10+(5*@actor.abilities.str.mod) feet"),
# in the feat's own words instead. Each note shows on its own when the action is rolled, so none says
# "as critical success".
THROWN = ("You throw the creature any distance up to 10 feet, plus 5 feet \u00d7 your Strength modifier. It "
          "takes bludgeoning damage equal to your Strength modifier plus 1d6 per 10 feet you threw it. If you "
          "threw the target at least 10 feet and into a solid obstacle, use the maximum distance you could have "
          "thrown it to calculate the damage.")
REWORDED_NOTES = {
    'Whirling Throw': {'criticalSuccess': THROWN + ' The creature falls Prone.', 'success': THROWN},
}


def reworded(entries):
    """Apply `REWORDED` and `REWORDED_NOTES`, and say so when a phrase is no longer there to replace."""
    for name, notes in REWORDED_NOTES.items():
        entries[name]['check']['notes'].update(notes)
    for name, swaps in REWORDED.items():
        text = (entries.get(name) or {}).get('description', '')
        for old, new in swaps:
            if old not in text:
                print(f'REWORDED: "{old}" is no longer in {name}')
            text = text.replace(old, new)
        if name in entries:
            entries[name]['description'] = text


def house_ruled(entries):
    """Write `HOUSE_RULED` over the imported entries."""
    for name, changes in HOUSE_RULED.items():
        entry = entries[name]
        for field, held in changes.items():
            if field == 'notes':
                entry['check']['notes'].update(held)
            else:
                entry[field] = held


# What the rules give everyone to do that their packs hold no item for. Retching is in the words of the
# sickened condition: a Fortitude save against the DC of what sickened you (`dc_from`). An assisted
# recovery is in those of persistent damage.
OWN = {
    'Assisted Recovery': {
        'from': 'action', 'for': 'everyone', 'type': 'action', 'cost': 2, 'category': 'basic', 'traits': [],
        'description': 'You take steps to help yourself or an ally recover from persistent damage - dousing a flame, '
                       'washing off acid - which allows an additional flat check at once. The GM may lower the DC to 10 '
                       'for help that is particularly appropriate.'},
    'Retch': {
        'from': 'action', 'for': 'everyone', 'type': 'action', 'cost': 1, 'category': 'basic', 'traits': [],
        'check': {'slug': 'retch', 'statistic': ['fortitude'], 'options': ['action:retch'], 'dc_from': 'Sickened',
                  'notes': {'criticalSuccess': 'You reduce your sickened value by 2.',
                            'success': 'You reduce your sickened value by 1.'}},
        'description': 'You spend an action retching in an attempt to recover from being Sickened: a Fortitude save '
                       'against the DC of the effect that made you sickened.%rCritical Success You reduce your '
                       'sickened value by 2.%rSuccess You reduce your sickened value by 1.'},
}

# The activations of property runes (GM Core), which Foundry keeps on the runes rather than as actions.
# `Pf2e::RuneActions` says which rune gives each and runs what it does.
RUNE = {'from': 'action', 'source': 'Pathfinder GM Core', 'for': 'equipment'}
OWN.update({
    'Antimagic Armor': dict(RUNE, **{
        'type': 'reaction', 'category': 'defensive', 'traits': ['concentrate'],
        'frequency': {'max': 1, 'per': 'day'},
        'description': 'Trigger A spell targets you or includes you in its area, while you wear armor etched with an '
                       'antimagic rune.%rThe armor attempts to counteract the triggering spell with the effect of a '
                       '7th-rank dispel magic spell and a counteract modifier of +26.'}),
    'Channeled Release': dict(RUNE, **{
        'type': 'action', 'cost': 2, 'category': 'offensive', 'traits': ['concentrate'],
        'description': 'Requirements A spell is stored in the spell reservoir weapon you wield.%rMake a Strike with the '
                       'weapon. You expend the stored spell as part of this Strike; this empties the spell from the '
                       'weapon and allows a spell to be cast into it again. If the Strike hits, the spell targets the '
                       'target of the attack. If the spell requires a spell attack roll, the result of your attack roll '
                       'with the weapon determines the degree of success of the spell, and if the spell requires a '
                       'saving throw, the DC is 30.'}),
    'Safe Release': dict(RUNE, **{
        'type': 'action', 'cost': 1, 'category': 'interaction', 'traits': ['concentrate'],
        'description': 'Requirements A spell is stored in the spell reservoir weapon you wield.%rHarmlessly expend the '
                       'stored spell. This frees the weapon to have a new spell cast into it.'}),
    'Set Free': dict(RUNE, **{
        'type': 'action', 'cost': 2, 'category': 'offensive', 'traits': ['concentrate', 'manipulate'],
        'description': 'Requirements You are wielding a melee weapon etched with an animated rune.%rYou Release the '
                       'weapon and it flutters through the air, fighting on its own against the last enemy you '
                       'attacked, or the nearest enemy to it if your target has been defeated. At the end of your turn '
                       'each round, the weapon can Fly up to its fly Speed of 40 feet, and then can either Fly again or '
                       'Strike one creature within its reach. It makes Strikes with an attack modifier of +24 plus its '
                       "item bonus to attack rolls, using the weapon's normal damage but a +0 Strength modifier. Each "
                       'round, when the weapon finishes using its actions, attempt a DC 6 flat check. On a failure, the '
                       "activation ends. The weapon falls to the ground and can't be Set Free again for 10 minutes."}),
    'Shift Weapon': dict(RUNE, **{
        'type': 'action', 'cost': 1, 'category': 'interaction', 'traits': ['manipulate'],
        'description': 'Requirements You are wielding a melee weapon etched with a shifting rune.%rThe weapon takes the '
                       'shape of another melee weapon that requires the same number of hands to wield. The weapon\'s '
                       'runes and any precious material it\'s made of apply to the weapon\'s new shape. Any property '
                       "runes that can't apply to the new form are suppressed until the item takes a shape to which "
                       'they can apply.'}),
    'Change Size': dict(RUNE, **{
        'type': 'action', 'cost': 1, 'category': 'interaction', 'traits': ['concentrate'],
        'frequency': {'max': 1, 'per': 'day'},
        'description': 'Requirements You are wearing armor etched with a size-changing rune.%rThe armor casts your '
                       'choice of enlarge or shrink on you.'}),
    'Costume Change': dict(RUNE, **{
        'type': 'action', 'cost': 1, 'category': 'interaction', 'traits': ['concentrate'],
        'description': 'Requirements You are wearing armor etched with a raiment rune.%rYou change the shape and '
                       "appearance of this armor to appear as ordinary or fine clothes of your imagining. The armor's "
                       "statistics don't change. Only a creature that's benefiting from truesight or a similar effect "
                       'can attempt to disbelieve this illusion, with a DC of 25.'}),
    'Extend': dict(RUNE, **{
        'type': 'action', 'cost': 2, 'category': 'offensive', 'traits': ['manipulate'],
        'strikes': {'count': 1, 'attack': 'melee'},
        'description': 'Requirements You are wielding a melee weapon etched with an extending rune.%rYou extend your '
                       'weapon, giving you an impossible reach. You Strike with the weapon, and you have reach 60 feet '
                       'for the Strike, or 120 feet with a greater extending rune.'}),
    'Go Invisible': dict(RUNE, **{
        'type': 'action', 'cost': 1, 'category': 'defensive', 'traits': ['concentrate'],
        'frequency': {'max': 1, 'per': 'day'},
        'description': 'Requirements You are wearing light armor etched with an invisibility rune.%rWith a thought, you '
                       'become invisible for 1 minute, gaining the effects of a 2nd-rank invisibility spell. A greater '
                       'invisibility rune can be activated up to three times per day.'}),
    'Holy Healing': dict(RUNE, **{
        'type': 'reaction', 'category': 'defensive', 'traits': ['concentrate', 'healing', 'vitality'],
        'frequency': {'max': 1, 'per': 'day'},
        'description': 'Trigger You critically succeed at a Strike against an unholy creature with a weapon etched with '
                       "a holy rune.%rYou regain HP equal to double the unholy creature's level."}),
    'Shine Bright': dict(RUNE, **{
        'type': 'action', 'cost': 1, 'category': 'interaction', 'traits': ['concentrate', 'light'],
        'description': 'Requirements You are wielding a weapon etched with a brilliant rune.%rYou plunge your weapon into '
                       'darkness to return the light. Attempt a counteract check with a counteract rank of 5 and a +19 '
                       'counteract modifier to end a magical darkness effect whose area is within reach of the weapon. '
                       'A greater brilliant rune has a counteract rank of 9 and a +31 counteract modifier.'}),
    'Snicker-Snack': dict(RUNE, **{
        'type': 'reaction', 'category': 'offensive', 'traits': ['concentrate', 'death', 'incapacitation'],
        'description': 'Trigger You roll a natural 20 on a Strike with a weapon etched with a vorpal rune against a '
                       'creature that has a head, critically succeed, and deal slashing damage.%rThe target must succeed '
                       'at a DC 37 Fortitude save or be decapitated. This kills any creature except ones that '
                       "don't require a head to live."}),
    'Take to the Skies': dict(RUNE, **{
        'type': 'action', 'cost': 2, 'category': 'interaction', 'traits': ['concentrate', 'manipulate'],
        'frequency': {'max': 1, 'per': 'PT1H'},
        'description': 'Requirements You are wearing armor etched with a winged rune.%rYou trace the rune on the front of '
                       "the breastplate, and the armor's ephemeral wings grow tangible, granting you a fly Speed of 25 "
                       'feet or your land Speed, whichever is slower. This effect lasts for 5 minutes or until you '
                       'Dismiss it. With a greater winged rune, the wings remain tangible until you Dismiss them, and '
                       "you don't have to wait an hour to activate the rune again."}),
    'Unholy Bloodshed': dict(RUNE, **{
        'type': 'reaction', 'category': 'offensive', 'traits': ['concentrate'],
        'frequency': {'max': 1, 'per': 'day'},
        'description': 'Trigger You critically succeed at an attack roll against a holy creature with a weapon etched '
                       'with an unholy rune.%rThe target takes persistent bleed damage equal to 1d8 per weapon damage '
                       'die of the etched weapon.'}),
})


def rendered(entries):
    lines = ['---', 'pf2e_actions:']

    for name, entry in sorted(entries.items()):
        lines.append(f'  {json.dumps(name, ensure_ascii=False)}:')

        for field in ('from', 'source', 'for', 'type', 'cost', 'category', 'traits', 'frequency', 'self_effect',
                      'strike', 'strikes', 'check', 'description'):
            if field in entry and entry[field] is not None:
                lines.append(f'    {field}: {value(entry[field])}')

    return '\n'.join(lines) + '\n'


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('checkout')
    parser.add_argument('--write', action='store_true')
    args = parser.parse_args()

    effects = effect_names()
    feats = stocked_feats()
    counted = collections.Counter()
    entries = {}
    found = rules.strings(args.checkout)

    other_books = collections.Counter()
    for doc in documents(args.checkout, 'actions'):
        book = REPRINTED.get(doc['name']) or (doc['system'].get('publication') or {}).get('title')
        if book not in PUBLICATIONS:
            other_books[book or '(no book named)'] += 1
            continue
        if doc['name'] in LEFT_OUT:
            continue
        name = RENAMED.get(doc['name'], doc['name'])
        entries[name] = entry_of(doc, 'action', effects, counted)
        entries[name]['source'] = book

    # A feat that is an action - a stance, a reaction - is one because of what it costs; the feat itself
    # stays where it is. An ancestry feat the setting renames is filed under our name.
    feat_actions = 0
    for doc in documents(args.checkout, 'feats'):
        kind = ((doc['system'].get('actionType') or {}).get('value'))
        name = rules.FEATS_RENAMED.get(doc['name'], doc['name'])
        if name in feats and kind in ('action', 'reaction', 'free') and name not in entries:
            entries[name] = entry_of(doc, 'feat', effects, collections.Counter())
            feat_actions += 1

    # A check belongs to the action of its name, wherever the action came from.
    declared = checks(args.checkout, found)
    by_lower = {name.lower(): name for name in entries}
    unmatched = sorted(name for name in declared if name.lower() not in by_lower)
    for name, check in declared.items():
        if name.lower() in by_lower:
            entries[by_lower[name.lower()]]['check'] = check
    checked(entries)

    for entry in entries.values():
        text = entry.pop('_text', '')
        if entry['type'] != 'action' or any(entry.get(field) for field in ('check', 'self_effect', 'strike', 'strikes')):
            continue
        one = ONE.search(text)
        if one and not NOT_ONE.search(text):
            kind = attack_kind(one.group(1))
            entry['strikes'] = {'count': 1, **({'attack': kind} if kind else {})}

    for name, entry in OWN.items():
        entries.setdefault(name, entry)

    reworded(entries)
    house_ruled(entries)

    if args.write:
        open(os.path.join(CONFIG, OUT), 'w', encoding='utf-8', newline='\n').write(rendered(entries))
        foundry_source.record(args.checkout, __file__, [os.path.join(CONFIG, OUT)])

    selves = sum(1 for entry in entries.values() if entry.get('self_effect'))

    print('written' if args.write else 'dry run')
    print(f'  {len(entries)} actions: {len(entries) - feat_actions} from their actions, {feat_actions} feats')
    print(f'  {sum(other_books.values())} from books the game does not use left out: '
          f'{", ".join(f"{book} {count}" for book, count in other_books.most_common())}')
    print(f'  {selves} put an effect on whoever uses them')
    print(f'  {len(declared) - len(unmatched)} roll a check; macros naming no action we hold: {unmatched}')
    print('\nwhat their actions carry that is not read yet:')
    for why, count in counted.most_common(20):
        print(f'  {count:5d}  {why}')


if __name__ == '__main__':
    main()
