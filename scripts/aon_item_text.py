#!/usr/bin/env python3
"""Item text from Archives of Nethys, for the items that have none in `game/config` or on the wiki.

AoN's search service returns each item's whole page in its own markup. An item's text is the page's
description, after its stat header and before its first grade, with the grade's own line added for a graded
item, since the card's stats already show price and level. It goes through the same setting terms as the wiki
harvest and is written as a `shortdesc:` into table copies, never into `game/config`.

  fetch  One request for every page `ALIASES` and the item names lead to, saved as JSON. Run it after the
         wiki harvest, with the same `--out`, so the items that harvest filled are not asked for.
  build  Read that JSON and write the table copies and `aon_review.md` into `--out`, on top of the copies
         already there.

Usage:
  scripts/aon_item_text.py fetch --out DIR [--config DIR]
  scripts/aon_item_text.py build --out DIR [--terms FILE] [--config DIR]
"""

import argparse
import json
import os
import re
import sys
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import item_text  # noqa: E402

SEARCH = 'https://elasticsearch.aonprd.com/aon/_search'
USER_AGENT = 'rules-lookup-script/1.0'
SAVED = 'aon_items.json'

# Items the wiki lists with no description, which stay stats only.
STATS_ONLY = {'Chalk', 'Clothing (Cold-Weather)', 'Cookware', 'Hammer', 'Hourglass', 'Ladder (10-foot)',
              'Light Barding (Large)', 'Light Barding (Small or Medium)', "Merchant's Scale", 'Mirror', 'Mug',
              'Rations', 'Tent (Four-Person)', 'Tent (Pup)', 'Tent (Pavilion)', 'Heavy Barding (Small or Medium)',
              'Heavy Barding (Large)'}


def alias(name):
    """Where AoN keeps an item's text: (page, grade or None, section or None)."""
    found = re.match(r'^Sildanyari Chain \((.+)\)$', name)
    if found:
        return 'Elven Chain', f'Elven Chain ({found.group(1)})', None
    found = re.match(r'^Potion of \w+ Resistance \((.+)\)$', name)
    if found:
        return 'Potion of Resistance', f'Potion of Resistance ({found.group(1)})', None
    # Precious-material ammunition takes its material's description.
    found = re.match(r'^(Cold Iron|Silver) Ammunition \(.+\)$', name)
    if found:
        return found.group(1), None, None
    # An alchemist's vials are a section of the Alchemy class feature.
    if re.match(r'^Versatile Vial \(.+\)$', name):
        return 'Alchemy', None, 'Versatile Vials'
    found = re.match(r'^(.+?) \(.+\)$', name)
    return (found.group(1) if found else name), name, None


# Staff's decisions on wording, made before the setting terms are applied.
EDITS = {
    'Singing Sword': [('speech (Common and four', 'speech (Kamin and four')],
    'Sildanyari Chain': [('Elven chain', 'Sildanyari chain'), ('elven chain', 'sildanyari chain'),
                         ('elven artisans', 'sildanyari artisans')],
    'Versatile Vial': [(' See the sidebar for statistics on using a versatile vial as a bomb.', ''),
                       (' (see below)', '')],
}


def edit(name, text):
    missed = []
    for old, new in EDITS.get(re.sub(r' \(.+\)$', '', name), []):
        if old in text:
            text = text.replace(old, new)
        else:
            missed.append(old)
    return text, missed


ACTIONS = {'single action': '[1]', 'one action': '[1]', 'two actions': '[2]', 'three actions': '[3]',
           'reaction': '[r]', 'free action': '[f]'}


def _actions(match):
    words = match.group(1)
    parts = re.split(r'\s+(to|or)\s+', words.lower())
    return ''.join(ACTIONS.get(part, f' {part} ') for part in parts).strip()


def to_markup(markdown):
    """AoN's page markup, a description's worth of it, as the game's markup."""
    text = markdown
    text = re.sub(r'<actions string="([^"]*)"\s*/>', _actions, text)
    text = re.sub(r'<traits>.*?</traits>', '', text, flags=re.S)
    text = re.sub(r'</?(column|row)[^>]*>', ' ', text)
    text = re.sub(r'<document[^>]*/>', '', text)
    text = re.sub(r'<br\s*/?>', '\n\n', text)
    text = re.sub(r'\[([^\]]*)\]\([^)]*\)', r'\1', text)
    # A page's own tables and headings ("## Cold Iron Items") are not part of an item's description.
    text = re.split(r'\n#+ |<table', text)[0]
    text = re.sub(r'^\s*---\s*$', '\n', text, flags=re.M)
    # AoN sometimes closes italics against the next word: "_+1 resilient breastplate_is".
    text = re.sub(r'(?<![\w*])_([^_\n]+?)_(?=\w)', r'_\1_ ', text)
    text = re.sub(r'(?<![\w*])_(.+?)_(?![\w*])', r'*\1*', text)
    text = re.sub(r' +;', ';', text)
    for fancy, plain in item_text.PLAIN.items():
        text = text.replace(fancy, plain)

    paragraphs = []
    for block in re.split(r'\n\s*\n', text):
        lines = [re.sub(r'\s+', ' ', one).strip() for one in block.split('\n')]
        lines = [one for one in lines if one]
        if not lines:
            continue
        joined = []
        for one in lines:
            if re.match(r'^[-*] ', one) and not one.startswith('**'):
                joined.append('%t- ' + one[2:])
            elif joined and not joined[-1].startswith('%t- '):
                joined[-1] += ' ' + one
            else:
                joined.append(one)
        paragraphs.append('%r'.join(joined))
    return '%r%r'.join(paragraphs)


def _blocks(markdown):
    """A page as its title blocks: [(level, title, header, body)], the body being what follows `---`."""
    found = []
    pieces = re.split(r'(<title\s[^>]*level="(\d)"[^>]*>(.*?)</title>)', markdown, flags=re.S)
    for i in range(1, len(pieces), 4):
        level, title, rest = int(pieces[i + 1]), pieces[i + 2], pieces[i + 3]
        title = re.sub(r'\[([^\]]*)\]\([^)]*\)', r'\1', title).strip()
        header, _, body = rest.partition('\n---\n') if '\n---\n' in rest else (rest, '', '')
        found.append((level, title, header, body))
    return found


def page_text(page, grade=None, section=None):
    """An item's description from its AoN page, or None when the grade or section isn't there."""
    markdown = page['markdown']
    if section:
        found = re.search(r'<title level="3"[^>]*>\s*' + re.escape(section) + r'\s*</title>(.*?)(?=<title|\Z)', markdown, re.S)
        return to_markup(found.group(1)) if found else None

    blocks = _blocks(markdown)
    if not blocks:
        return None
    _, _, header, body = blocks[0]
    parts = []
    activate = re.search(r'\*\*Activate\*\*.*?(?=\n\s*\n|\Z)', header, re.S)
    if activate:
        parts.append(to_markup(activate.group(0)))
    parts.append(to_markup(body))

    if grade and grade.lower() != blocks[0][1].lower():
        own = [one for one in blocks[1:] if one[0] == 2 and one[1].lower() == grade.lower()]
        if not own:
            return None
        if own[0][3].strip():
            parts.append(to_markup(own[0][3]))
    return '%r%r'.join(one for one in parts if one)


def unique(page):
    return bool(re.search(r'<trait label="(Unique|Artifact)"', page['markdown']))


def wanted_items(config, overlay):
    items = item_text.game_items(config, overlay)
    return {name: entry for name, entry in items.items() if not entry['shortdesc'] and name not in STATS_ONLY}


def fetch(out, config):
    names = wanted_items(config, out)
    pages = sorted({alias(name)[0] for name in names} | {name for name in names})
    query = {'size': 500, '_source': ['name', 'category', 'remaster_id', 'url', 'markdown'],
             'query': {'bool': {'filter': [{'terms': {'name.keyword': pages}},
                                           {'terms': {'category': ['equipment', 'class-feature', 'armor', 'weapon', 'shield']}}],
                                'must_not': [{'exists': {'field': 'remaster_id'}}]}}}
    request = urllib.request.Request(SEARCH, data=json.dumps(query).encode(),
                                     headers={'Content-Type': 'application/json', 'User-Agent': USER_AGENT})
    rows = [hit['_source'] for hit in json.load(urllib.request.urlopen(request, timeout=60))['hits']['hits']]
    os.makedirs(out, exist_ok=True)
    json.dump(rows, open(os.path.join(out, SAVED), 'w', encoding='utf-8'), ensure_ascii=False)
    print(f'{len(names)} items, {len(pages)} names asked for, {len(rows)} entries')


def pages_by_name(rows):
    """One page per name: the item's own page over a bonus listing of it, which has the same URL."""
    found = {}
    for row in rows:
        if row.get('remaster_id'):
            continue
        held = found.get(row['name'])
        if held is None or (held.get('category') not in ('equipment', 'class-feature') and row.get('category') in ('equipment', 'class-feature')):
            found[row['name']] = row
    return found


def build_texts(names, pages, terms):
    wanted = {}
    report = {'missing': [], 'unique': [], 'swaps': [], 'flags': [], 'edits': []}
    for name, entry in sorted(names.items()):
        page_name, grade, section = alias(name)
        page = pages.get(page_name) or pages.get(name)
        if page and page is pages.get(name) and page_name != name:
            grade = None
        if not page:
            report['missing'].append((name, page_name))
            continue
        if unique(page):
            report['unique'].append(name)
            continue
        text = page_text(page, grade, section)
        if not text:
            report['missing'].append((name, f'{page_name}, {grade or section}'))
            continue
        text, missed = edit(name, text)
        if EDITS.get(re.sub(r' \(.+\)$', '', name)):
            report['edits'].append(name)
        text, swapped, flagged = terms.apply(text)
        flagged += [(old, "staff's edit found nothing to change; AoN's text has changed") for old in missed]
        report['swaps'] += [(name, found, to) for found, to in swapped]
        report['flags'] += [(name, found, why) for found, why in flagged]
        wanted.setdefault(entry['table'], {})[name] = text
    return wanted, report


def review(wanted, report):
    written = sum(len(rows) for rows in wanted.values())
    lines = ['# Archives of Nethys item text: review list', '', f'{written} descriptions added.', '']

    def section(title, rows, show):
        lines.extend([f'## {title} ({len(rows)})', ''] + [f'- {show(row)}' for row in rows] + [''])

    section('Not found on AoN', report['missing'], lambda r: f'{r[0]} (looked for {r[1]})')
    section('Unique items (skipped)', report['unique'], lambda r: r)
    section("Staff's edits made", report['edits'], lambda r: r)
    section('Setting terms swapped', report['swaps'], lambda r: f'{r[0]}: "{r[1]}" to "{r[2]}"')
    section('For a person to check', report['flags'], lambda r: f'{r[0]}: "{r[1]}", {r[2]}')
    section('Text added', [(name, text) for rows in wanted.values() for name, text in sorted(rows.items())],
            lambda r: f'**{r[0]}**: {r[1]}')
    return '\n'.join(lines)


def build(out, terms_path, config):
    names = wanted_items(config, out)
    pages = pages_by_name(json.load(open(os.path.join(out, SAVED), encoding='utf-8')))
    wanted, report = build_texts(names, pages, item_text.Terms.load(terms_path))

    for table, rows in sorted(wanted.items()):
        path = item_text.table_path(table, config, out)
        written, added = item_text.insert_shortdesc(open(path, encoding='utf-8', newline='').read(), rows)
        report['flags'] += [(name, 'shortdesc', 'its entry could not be found line by line') for name in sorted(set(rows) - set(added))]
        open(os.path.join(out, table + '.yml'), 'w', encoding='utf-8', newline='').write(written)
        print(f'{table}.yml: {len(added)} added')

    open(os.path.join(out, 'aon_review.md'), 'w', encoding='utf-8').write(review(wanted, report))
    print(f"{sum(len(rows) for rows in wanted.values())} descriptions, {len(report['missing'])} not found, "
          f"{len(report['flags'])} to check")


def main():
    parser = argparse.ArgumentParser()
    commands = parser.add_subparsers(dest='command', required=True)
    one = commands.add_parser('fetch')
    one.add_argument('--out', required=True)
    one.add_argument('--config', default=item_text.CONFIG)
    two = commands.add_parser('build')
    two.add_argument('--out', required=True)
    two.add_argument('--terms', default=item_text.TERMS)
    two.add_argument('--config', default=item_text.CONFIG)
    args = parser.parse_args()
    if args.command == 'fetch':
        fetch(args.out, args.config)
    else:
        build(args.out, args.terms, args.config)


if __name__ == '__main__':
    main()
