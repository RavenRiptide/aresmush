#!/usr/bin/env python3
"""Replace a spell's effect and heighten text in game/config/pf2e_spells_*.yml with the text the
Foundry VTT pf2e system carries for it.

    python3 scripts/import_foundry_spell_text.py --foundry <dir holding packs/spells> "Adapt Self" ...
    python3 scripts/import_foundry_spell_text.py --foundry <dir> --all-in <commit>

Only effect and heighten are touched; rank, traits, actions, range, target, duration and area are
left as they are. Without --apply it prints the conversion and changes nothing.

The text gets the setting's words from pf2e_setting_terms.yml; a word the table flags rather than
swaps is printed as LOOK, for a person to settle before applying. A table becomes one line a row,
which is all the cards and the client can show.
"""
import argparse, glob, html, json, math, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONFIG = os.path.join(ROOT, 'game', 'config')

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import ea_dragons  # noqa: E402
from import_foundry_rules import enrich  # noqa: E402
import item_text  # noqa: E402

# Foundry links the automation it ships for a spell from the middle of the prose. Those entries are
# machinery, not text, and the catalogue has never carried them.
AUTOMATION_PACKS = ('spell-effects', 'feat-effects', 'equipment-effects', 'other-effects')


def resolve_uuid(match):
    body, label = match.group(1), match.group(2)

    # A labelled one is still prose: Animal Form names each form ("Ape") by linking its effect.
    if any(pack in body for pack in AUTOMATION_PACKS):
        return label or ''

    name = label or body.rsplit('.', 1)[-1]

    # Foundry capitalises a condition because it is a link label; Paizo's prose does not, and
    # neither does this catalogue. A sentence that opens on one is put back below.
    if 'conditionitems' in body and name:
        return name[0].lower() + name[1:]

    # A spell's name is set in lowercase italics, as Paizo's prose and this catalogue write it; the
    # cards link an italic spell name to its card.
    if 'spells-srd' in body and name and not label:
        return f'*{name.lower()}*'

    return name


def resolve_check(match):
    parts = match.group(1).split('|')
    kind = parts[0]
    fields = dict(p.split(':', 1) for p in parts[1:] if ':' in p)
    dc = fields.get('dc')

    return f"{kind} check (DC {dc})" if dc else f"{kind} check"


def trim(text):
    """`text` without the line breaks and spaces around it. Only whole `%r` tokens go: `str.strip('%r ')`
    would strip the letter r too, taking the last letter off "once per hour"."""
    return re.sub(r'\A(?:%r|\s)+|(?:%r|\s)+\Z', '', text)

GLYPHS = {'1': '[1]', '2': '[2]', '3': '[3]', 'a': '[1]', 'd': '[2]', 't': '[3]', 'r': '[r]', 'f': '[f]'}


def table_rows(match):
    """A table as one line a row, its cells parted by ` | ` and its header cells and each row's first
    cell in bold. Neither the cards nor the client draw a table, so this is what both show; the rows
    are regular enough for a later renderer to turn back into one."""
    lines = []

    for row in re.findall(r'<tr[^>]*>(.*?)</tr>', match.group(0), flags=re.S):
        cells = re.findall(r'<(th|td)[^>]*>(.*?)</\1>', row, flags=re.S)
        words = []
        for index, (tag, cell) in enumerate(cells):
            cell = re.sub(r'</?(?:strong|b|p)>', '', cell).strip()
            words.append(f'<strong>{cell}</strong>' if tag == 'th' or index == 0 else cell)
        lines.append(' | '.join(words))

    return '<p>' + '<br>'.join(lines) + '</p>'


def lists(text):
    """Each list item on a line of its own under the paragraph introducing it, `%t- ` for an item and
    one more `%t` for each list it sits inside. Foundry often wraps an item's words in a paragraph;
    inside an item those paragraphs only part sentences."""
    out = []
    depth = 0
    position = 0

    for found in re.finditer(r'<(/?)(ul|ol|li|p)\b[^>]*>', text):
        out.append(text[position:found.start()])
        position = found.end()
        closing, tag = found.group(1), found.group(2)

        if tag in ('ul', 'ol'):
            depth += -1 if closing else 1
            if depth == 0:
                out.append('%r%r')
        elif tag == 'li':
            if not closing:
                out.append('%r' + '%t' * depth + '- ')
        elif depth:
            out.append(' ' if closing else '')
        else:
            out.append(found.group(0))

    out.append(text[position:])
    return ''.join(out)


def to_markup(raw):
    """Foundry's description HTML in the markup the game's templates speak."""
    text = raw or ''

    text = re.sub(r'@UUID\[([^\]]*)\](?:\{([^}]*)\})?', resolve_uuid, text)
    text = re.sub(r'@Check\[([^\]]*)\](?:\{[^}]*\})?', resolve_check, text)
    # An inline roll's flavor - [[/r 1d4 #Creative Splash]] - labels the roll in Foundry's chat only.
    text = re.sub(r'(\[\[/\w+ [^\]#]*?)\s*#[^\]]*(\]\])', r'\1\2', text)
    # What is left - @Damage, @Template, an inline roll [[/r 1d4]] - as the words it shows.
    text = enrich(text)
    # An action glyph as the token the cards draw as its icon, as the item text writes it.
    text = re.sub(r'<span class="action-glyph">\s*([^<\s]+)\s*</span>',
                  lambda found: GLYPHS.get(found.group(1).lower(), found.group(1)), text)

    text = re.sub(r'<table[^>]*>.*?</table>', table_rows, text, flags=re.S)
    text = re.sub(r'<br\s*/?>', '%r', text)

    text = re.sub(r'<strong>\s*(.*?)\s*</strong>', r'**\1**', text, flags=re.S)
    text = re.sub(r'<em>\s*(.*?)\s*</em>', r'*\1*', text, flags=re.S)

    text = lists(text)

    text = re.sub(r'<hr\s*/?>', '%r%r', text)
    text = re.sub(r'</p>\s*<p>', '%r%r', text)
    text = re.sub(r'</?p>', '%r%r', text)
    text = re.sub(r'<[^>]+>', '', text)

    text = html.unescape(text)
    text = re.sub(r'[ \t\n\r]+', ' ', text)
    text = re.sub(r'\s*%r\s*', '%r', text)
    text = re.sub(r'(%r){3,}', '%r%r', text)
    text = tighten_degrees(text)
    text = open_sentences(text)

    return trim(text)


DEGREES = r'\*\*(?:Critical Success|Success|Failure|Critical Failure)\*\*'


def tighten_degrees(text):
    """Foundry gives each degree of success its own paragraph; the catalogue runs them together
    under one break."""
    return re.sub(rf'({DEGREES}[^%]*(?:%r(?!%r))?[^%]*)%r%r(?={DEGREES})', r'\1%r', text)


def open_sentences(text):
    return re.sub(r'(\A|(?<=\. )|(?<=%r)|(?<=%t- ))([a-z])', lambda m: m.group(1) + m.group(2).upper(), text)


TRIGGER = re.compile(r'\A\*\*Trigger\*\*\s*(.*?)(?:%r)+', re.S)


def split_trigger(effect):
    """A reaction's trigger opens Foundry's description and is the catalogue's own field."""
    match = TRIGGER.match(effect)

    if not match:
        return None, effect

    return match.group(1).strip(), trim(effect[match.end():])


HEIGHTENED = re.compile(r'(%r)*\s*(\*\*Heightened.*)$', re.S)


def split_heighten(effect):
    """The trailing Heightened paragraphs become the catalogue's own field."""
    match = HEIGHTENED.search(effect)

    if not match:
        return effect, None

    # "**Heightened (+1)** text" in Foundry, "**+1:** text" in this catalogue.
    tail = re.sub(r'\*\*Heightened \(([^)]*)\)\*\*\s*', r'**\1:** ', match.group(2))

    # One rank to a line, the way the catalogue's existing heighten fields read.
    tail = re.sub(r'%r%r(?=\*\*[^*]+:\*\*)', '%r', tail)

    return trim(effect[:match.start()]), trim(tail)


FORMULA_FUNCTIONS = {'ceil': math.ceil, 'floor': math.floor, 'max': max, 'min': min, 'abs': abs}


def at_rank(text, rank):
    """Each formula Foundry rolls from the spell's rank - "(1+(ceil((@item.level - 4) / 2)))d6" - worked
    out at the rank the spell is listed at ("2d6"). The book gives the damage at that rank and leaves
    the rest to the Heightened entries, which this catalogue keeps in their own field. A spell's
    @item.level is its rank."""
    def group_at(start):
        depth = 0
        for index in range(start, len(text)):
            depth += {'(': 1, ')': -1}.get(text[index], 0)
            if depth == 0:
                return index
        return -1

    out, index = [], 0
    while index < len(text):
        if text[index] == '(':
            end = group_at(index)
            inner = text[index + 1:end] if end > 0 else ''
            if '@item.' in inner:
                expression = re.sub(r'@item\.(?:level|rank)', str(rank), inner)
                dice = re.findall(r'\d+d\d+', expression)
                rest = re.sub(r'\d+d\d+', '0', expression)
                if re.fullmatch(r'[\d\s+\-*/().,a-z]*', rest):
                    value = eval(rest, {'__builtins__': {}}, FORMULA_FUNCTIONS)  # noqa: S307 - digits, operators and FORMULA_FUNCTIONS only
                    value = int(value) if float(value).is_integer() else value
                    if dice:
                        out.append(dice[0] + (f'+{value}' if value > 0 else f'{value}' if value < 0 else ''))
                    else:
                        out.append(str(value))
                    index = end + 1
                    continue
        out.append(text[index])
        index += 1

    return ''.join(out)


def base_rank(path, name):
    """The rank the catalogue lists a spell at."""
    lines = open(path, encoding='utf-8').read().split('\n')
    start = lines.index(f'  {name}:')
    for line in lines[start + 1:]:
        if re.match(r'^  \S', line):
            break
        found = re.match(r'^    base_level:\s*(\d+)', line)
        if found:
            return int(found.group(1))
    return None


def load_foundry(path):
    found = {}

    for file in glob.glob(os.path.join(path, '**', '*.json'), recursive=True):
        if os.path.basename(file).startswith('_'):
            continue
        doc = json.load(open(file, encoding='utf-8'))
        if doc.get('type') == 'spell':
            found[doc['name']] = doc

    return found


def quote(value):
    return '"' + value.replace('\\', '\\\\').replace('"', '\\"') + '"'


def rewrite(path, name, trigger, effect, heighten):
    """Replace the text fields of the entry, leaving its mechanical ones alone."""
    lines = open(path, encoding='utf-8').read().split('\n')
    start = next(i for i, line in enumerate(lines) if line == f'  {name}:')
    end = next((i for i in range(start + 1, len(lines)) if re.match(r'^  \S', lines[i])), len(lines))

    fields = { 'effect': effect, 'heighten': heighten }

    if trigger:
        fields['trigger'] = trigger

    body = []

    # Each field keeps the position it already had; one the entry did not carry goes on the end.
    for line in lines[start + 1:end]:
        field = re.match(r'^    (\w+):', line)
        name = field and field.group(1)

        if name not in fields:
            body.append(line)
        elif fields[name]:
            body.append(f'    {name}: {quote(fields.pop(name))}')
        else:
            fields.pop(name)

    body += [f'    {name}: {quote(value)}' for name, value in fields.items() if value]

    lines[start + 1:end] = body
    open(path, 'w', encoding='utf-8').write('\n'.join(lines))


def file_holding(name):
    for path in sorted(glob.glob(os.path.join(CONFIG, '*spell*.yml'))):
        if any(line.rstrip() == f'  {name}:' for line in open(path, encoding='utf-8')):
            return path

    return None


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--foundry', required=True, help='a checkout holding packs/spells')
    parser.add_argument('--apply', action='store_true', help='write, rather than only report')
    parser.add_argument('names', nargs='+')
    args = parser.parse_args()

    foundry = load_foundry(args.foundry)
    missing = [name for name in args.names if name not in foundry]

    if missing:
        sys.exit(f'not in Foundry: {", ".join(missing)}')

    terms = item_text.Terms.load()

    for name in args.names:
        path = file_holding(name)

        if not path:
            sys.exit(f'not in the catalogue: {name}')

        text, swapped, flagged = terms.apply(to_markup(foundry[name]['system']['description']['value']))
        # Dragon Form's table lists Ea's dragons, not Pathfinder's.
        text = ea_dragons.dragon_form_text(text)
        rank = base_rank(path, name)
        if rank:
            text = at_rank(text, rank)
        if '@item.' in text or '@actor.' in text:
            print(f'   LOOK: a formula is left in the text')
        effect, heighten = split_heighten(text)
        trigger, effect = split_trigger(effect)

        print(f'== {name}  ({os.path.basename(path)})')
        for found, to in swapped:
            print(f'   swapped: {found} -> {to}')
        for found, why in flagged:
            print(f'   LOOK: {found} ({why})')
        if trigger:
            print(f'   trigger: {trigger}')
        print(f'   effect: {effect}')
        if heighten:
            print(f'   heighten: {heighten}')

        if args.apply:
            rewrite(path, name, trigger, effect, heighten)


if __name__ == '__main__':
    main()
