"""Item text for the Pathfinder Compendium's cards, shared by the wiki harvest and the Archives of Nethys pass.

- `to_markup` turns a description's HTML into the game's markup: `%r` line breaks (two make a paragraph),
  `%t`, `**bold**`, `*italic*`, and the action tokens `[1]` `[2]` `[3]` `[r]` `[f]` the cards draw as icons.
- `Terms` applies `pf2e_setting_terms.yml`, Golarion words to Ea's, and says what it changed and what a person
  should look at.
- `game_items` lists every item the cards know, by the name the game uses, and where each one lives.
- `insert_shortdesc` adds a `shortdesc:` line to chosen entries of one table, walking it line by line the way
  the importers do, so every other line stays exactly as it was.
"""

import json
import os
import re
from html.parser import HTMLParser

import yaml

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONFIG = os.path.join(ROOT, 'game', 'config')
TERMS = os.path.join(CONFIG, 'pf2e_setting_terms.yml')

# The tables the item cards read, in the order the cards read them (`Pf2e::Lookup::ItemCard::TABLES`).
ITEM_TABLES = ['pf2e_weapons', 'pf2e_armor', 'pf2e_shields', 'pf2e_runes', 'pf2e_consumables', 'pf2e_gear',
               'pf2e_bags', 'pf2e_magicitem', 'pf2e_assistiveitems']
FUNDAMENTAL = 'pf2e_fundamental_runes'

# An item in both tables is one card, with its text from the magic items (`ItemCard` merges the rows).
TEXT_HOME = {'pf2e_consumables': 'pf2e_magicitem'}

ICONS = {'1action': '[1]', '2action': '[2]', '3action': '[3]', 'react': '[r]', 'freeact': '[f]',
         'freeaction': '[f]'}

# Typography the game's tables write plainly, as the existing item text does.
PLAIN = {'—': '--', '–': '-', '‘': "'", '’': "'", '“': '"', '”': '"',
         ' ': ' ', '…': '...'}


class _Markup(HTMLParser):
    BLOCKS = ('p', 'hr', 'ul', 'ol', 'table', 'div', 'h1', 'h2', 'h3', 'h4')

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.out = []
        self.depth = {'**': 0, '*': 0}
        self.cells = []
        # Where the last opening mark ends in `out`, so a space just inside it can be moved before it.
        self.opened = None

    def _open(self, mark):
        self.depth[mark] += 1
        if self.depth[mark] == 1:
            self.out.append(mark)
            self.opened = len(self.out)

    def _close(self, mark):
        if self.depth[mark] == 0:
            return
        self.depth[mark] -= 1
        if self.depth[mark]:
            return
        # A space just inside the closing mark goes outside it, or the mark would not read as one.
        trailing = ''
        while self.out and self.out[-1].endswith(' ') and self.out[-1] not in ('**', '*'):
            trailing = ' '
            self.out[-1] = self.out[-1].rstrip(' ')
        self.out.append(mark + trailing)

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag in self.BLOCKS:
            self.out.append('\n\n')
        elif tag == 'br':
            self.out.append('\n')
        elif tag == 'li':
            self.out.append('\n\t- ')
        elif tag == 'tr':
            self.out.append('\n')
            self.cells = []
        elif tag in ('td', 'th'):
            if self.cells:
                self.out.append(' ')
            bold = tag == 'th' or not self.cells
            self.cells.append(bold)
            if bold:
                self._open('**')
        elif tag in ('strong', 'b'):
            self._open('**')
        elif tag in ('em', 'i'):
            self._open('*')
        elif tag == 'img':
            found = re.search(r'/(\w+)-w\.\w+$', attrs.get('src') or '')
            if found and found.group(1) in ICONS:
                self.out.append(ICONS[found.group(1)])

    def handle_endtag(self, tag):
        if tag in self.BLOCKS:
            self.out.append('\n\n')
        elif tag in ('td', 'th'):
            if self.cells and self.cells[-1]:
                self._close('**')
        elif tag in ('strong', 'b'):
            self._close('**')
        elif tag in ('em', 'i'):
            self._close('*')

    def handle_data(self, data):
        data = re.sub(r'\s+', ' ', data)
        # A space just inside an opening mark goes before it.
        if data.startswith(' ') and self.opened == len(self.out):
            self.out.insert(len(self.out) - 1, ' ')
            data = data[1:]
        self.out.append(data)


def to_markup(fragment):
    """A description's HTML as the game's markup."""
    parser = _Markup()
    parser.feed(fragment or '')
    parser.close()

    text = ''.join(parser.out)
    for fancy, plain in PLAIN.items():
        text = text.replace(fancy, plain)

    text = text.replace('****', '')
    text = re.sub(r' {2,}', ' ', text)
    text = re.sub(r' *\n *', '\n', text)
    text = re.sub(r'\n{3,}', '\n\n', text).strip()

    return text.replace('\n', '%r').replace('\t', '%t')


def _pattern(term):
    """A whole-word pattern: a capitalized term matches as written, a lower-case one in either case."""
    body = re.escape(term)
    if not term[:1].isupper():
        body = f'(?i:{body})'
    return body


def _alternation(terms):
    ordered = sorted(terms, key=len, reverse=True)
    return re.compile(r"(?<![\w-])(" + '|'.join(_pattern(one) for one in ordered) + r")(?![\w-])") if ordered else None


class Terms:
    """`pf2e_setting_terms.yml`: what to swap, what to flag, and what to leave alone."""

    def __init__(self, table):
        self.swaps = dict(table.get('swaps') or {})
        self.flags = dict(table.get('flags') or {})
        self.allowed = list(table.get('allowed') or [])
        self.no_corollary = list(table.get('no_corollary') or [])
        self.gods = list(table.get('golarion_gods') or [])

        self._by_lower = {key.lower(): key for key in self.swaps}
        self._swap = _alternation(self.swaps)
        self._allowed = _alternation(self.allowed)
        self._flag = _alternation(list(self.flags) + self.no_corollary + self.gods)

    @classmethod
    def load(cls, path=TERMS):
        held = yaml.safe_load(open(path, encoding='utf-8'))
        return cls(held.get('pf2e_setting_terms') or {})

    def _replacement(self, matched):
        key = matched if matched in self.swaps else self._by_lower[matched.lower()]
        to = self.swaps[key]
        if not key[:1].isupper() and matched[:1].isupper():
            to = to[:1].upper() + to[1:]
        return to

    def apply(self, text):
        """The text with its swaps made, what was swapped as [(found, to)], and what to look at as
        [(found, why)]."""
        kept = []

        def keep(match):
            kept.append(match.group(0))
            return f'\x00{len(kept) - 1}\x00'

        masked = self._allowed.sub(keep, text) if self._allowed else text
        swapped = []

        def swap(match):
            to = self._replacement(match.group(1))
            swapped.append((match.group(1), to))
            return to

        if self._swap:
            masked = self._swap.sub(swap, masked)

        flagged = []
        if self._flag:
            for match in self._flag.finditer(masked):
                found = match.group(1)
                flagged.append((found, self.why(found)))

        restored = re.sub('\x00(\\d+)\x00', lambda match: kept[int(match.group(1))], masked)
        return restored, swapped, flagged

    def why(self, found):
        if found in self.flags:
            return self.flags[found]
        if found in self.no_corollary:
            return 'no corollary in Ea'
        return 'a Golarion god'


def _load(path):
    held = yaml.safe_load(open(path, encoding='utf-8')) or {}
    return next(iter(held.values())) if len(held) == 1 else held


def table_path(table, config=CONFIG, overlay=None):
    """A table as an earlier step left it in `overlay`, or as `config` has it."""
    if overlay and os.path.exists(os.path.join(overlay, table + '.yml')):
        return os.path.join(overlay, table + '.yml')
    return os.path.join(config, table + '.yml')


def game_items(config=CONFIG, overlay=None):
    """Every item a card can show, by its game name: {name: {'table', 'shortdesc', 'traits', 'rarity'}}.
    An item in two tables is listed under the one its text belongs in. `overlay` is a folder of table copies
    an earlier step wrote, read in place of `config`'s."""
    found = {}
    for table in ITEM_TABLES:
        path = table_path(table, config, overlay)
        if not os.path.exists(path):
            continue
        for name, row in (_load(path) or {}).items():
            if not isinstance(row, dict):
                continue
            entry = {'table': table, 'shortdesc': bool(str(row.get('shortdesc') or '').strip()),
                     'traits': [str(one).lower() for one in row.get('traits') or []],
                     'rarity': str(row.get('rarity') or '').lower()}
            held = found.get(str(name))
            if held is None or TEXT_HOME.get(held['table']) == table:
                if held:
                    entry['shortdesc'] = entry['shortdesc'] or held['shortdesc']
                found[str(name)] = entry
            elif TEXT_HOME.get(table) == held['table']:
                held['shortdesc'] = held['shortdesc'] or entry['shortdesc']

    path = table_path(FUNDAMENTAL, config, overlay)
    if os.path.exists(path):
        for kinds in (_load(path) or {}).values():
            for grades in (kinds or {}).values() if isinstance(kinds, dict) else []:
                for grade in (grades or {}).values() if isinstance(grades, dict) else []:
                    if isinstance(grade, dict) and grade.get('name'):
                        found[str(grade['name'])] = {'table': FUNDAMENTAL,
                                                     'shortdesc': bool(str(grade.get('shortdesc') or '').strip()),
                                                     'traits': [], 'rarity': str(grade.get('rarity') or '')}
    return found


def unique(entry):
    return entry['rarity'] == 'unique' or 'unique' in entry['traits'] or 'artifact' in entry['traits']


def _key(line):
    """The key a `key:` line opens, or None."""
    try:
        held = yaml.safe_load(line.strip() + ' 0')
    except yaml.YAMLError:
        return None
    return str(next(iter(held))) if isinstance(held, dict) and len(held) == 1 else None


def _indent(line):
    return len(line) - len(line.lstrip(' '))


def insert_shortdesc(text, wanted, key='shortdesc'):
    """`text` (one table, as read) with a `shortdesc:` (or another `key`) added to each entry named in
    `wanted` ({name: markup}) that has none, and the names it added one to. Top-level entries get it on the line after their key;
    a fundamental rune's grade, named by a `name:` line, on the line after that."""
    lines = text.split('\n')
    out = []
    added = []
    i = 0

    while i < len(lines):
        line = lines[i]
        out.append(line)
        indent = _indent(line)
        stripped = line.strip()

        name = None
        if indent == 2 and stripped.endswith(':') and not stripped.startswith('#'):
            name = _key(stripped)
            child = 4
        elif indent > 2 and stripped.startswith('name:'):
            value = yaml.safe_load(stripped).get('name')
            name = str(value) if value is not None else None
            child = indent

        if name in wanted and name not in added:
            # Its own lines: deeper than the key, or siblings of a `name:` line.
            j = i + 1
            has = False
            while j < len(lines) and (not lines[j].strip() or _indent(lines[j]) >= child):
                if _indent(lines[j]) == child and lines[j].strip().startswith(key + ':'):
                    has = True
                j += 1
            if not has:
                out.append(' ' * child + key + ': ' + json.dumps(wanted[name], ensure_ascii=False))
                added.append(name)
        i += 1

    return '\n'.join(out), added
