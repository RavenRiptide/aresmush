"""python -m unittest scripts/test_item_text.py"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import harvest_wiki_item_text as harvest  # noqa: E402
import item_text  # noqa: E402

ICON = '/game/uploads/theme_images/{}-w.webp'


class ToMarkupTest(unittest.TestCase):
    def test_paragraphs_and_breaks(self):
        self.assertEqual(item_text.to_markup('<p>One.</p><p>Two<br />three.</p>'), 'One.%r%rTwo%rthree.')

    def test_a_rule_is_a_paragraph_break(self):
        html = f'<p><strong>Activate</strong> <img src="{ICON.format("1action")}" alt="One Action" /> Strike</p><hr><p>Acid.</p>'
        self.assertEqual(item_text.to_markup(html), '**Activate** [1] Strike%r%rAcid.')

    def test_every_action_image(self):
        icons = ''.join(f'<img src="{ICON.format(one)}" />' for one in
                        ('1action', '2action', '3action', 'react', 'freeact', 'freeaction'))
        self.assertEqual(item_text.to_markup(f'<p>{icons}</p>'), '[1][2][3][r][f][f]')

    def test_nested_italics_are_flattened(self):
        html = '<p>A <em>+2 greater striking <em>flaming</em> longsword</em> glows.</p>'
        self.assertEqual(item_text.to_markup(html), 'A *+2 greater striking flaming longsword* glows.')

    def test_spaces_stay_outside_the_marks(self):
        self.assertEqual(item_text.to_markup('<p>plate or <em>half plate</em> armor</p>'), 'plate or *half plate* armor')
        self.assertEqual(item_text.to_markup('<p>a<em> slow </em>spell</p>'), 'a *slow* spell')

    def test_lists_and_tables(self):
        self.assertEqual(item_text.to_markup('<p>Pick:</p><ul><li>one</li><li>two</li></ul>'), 'Pick:%r%r%t- one%r%t- two')
        table = '<table><tr><th>d20</th><th>Effect</th></tr><tr><td>1</td><td>You spin.</td></tr></table>'
        self.assertEqual(item_text.to_markup(table), '**d20** **Effect**%r**1** You spin.')

    def test_typography_is_plain(self):
        self.assertEqual(item_text.to_markup('<p>Activate—Spin the top’s side.</p>'), "Activate--Spin the top's side.")

    def test_entities(self):
        self.assertEqual(item_text.to_markup('<p>Salt &amp; iron&nbsp;filings</p>'), 'Salt & iron filings')


TERMS = item_text.Terms({
    'swaps': {'Hell': 'the Iron Hells', 'hobgoblin': 'arvek', 'elves': 'sildanyari', 'Plane of Fire': 'Pyria',
              'Fire': 'should never be used'},
    'flags': {'Common': 'Kamin when it names a language.'},
    'allowed': ['Astral Plane', 'Ethereal Plane'],
    'no_corollary': ['Positive Energy Plane'],
    'golarion_gods': ['Iomedae'],
})


class TermsTest(unittest.TestCase):
    def test_plain_swaps_are_made_and_listed(self):
        text, swapped, flagged = TERMS.apply('Brimstone from Hell, carried by hobgoblin infantry.')
        self.assertEqual(text, 'Brimstone from the Iron Hells, carried by arvek infantry.')
        self.assertEqual(swapped, [('Hell', 'the Iron Hells'), ('hobgoblin', 'arvek')])
        self.assertEqual(flagged, [])

    def test_a_lower_case_term_keeps_its_capital(self):
        self.assertEqual(TERMS.apply('Elves made it.')[0], 'Sildanyari made it.')

    def test_a_proper_noun_matches_only_as_written(self):
        self.assertEqual(TERMS.apply('hell of a day')[0], 'hell of a day')

    def test_whole_words_and_the_longest_phrase(self):
        self.assertEqual(TERMS.apply('Hellfire from the Plane of Fire')[0], 'Hellfire from the Pyria')

    def test_ambiguous_words_are_only_flagged(self):
        text, swapped, flagged = TERMS.apply('It speaks Common and knows Iomedae.')
        self.assertEqual(text, 'It speaks Common and knows Iomedae.')
        self.assertEqual(swapped, [])
        self.assertEqual(flagged, [('Common', 'Kamin when it names a language.'), ('Iomedae', 'a Golarion god')])

    def test_no_corollary_is_flagged(self):
        self.assertEqual(TERMS.apply('the Positive Energy Plane')[2], [('Positive Energy Plane', 'no corollary in Ea')])

    def test_allowed_terms_pass_untouched(self):
        text, swapped, flagged = TERMS.apply('It sees into the Ethereal Plane and the Astral Plane.')
        self.assertEqual(text, 'It sees into the Ethereal Plane and the Astral Plane.')
        self.assertEqual((swapped, flagged), ([], []))


TABLE = '\n'.join([
    '---',
    'pf2e_weapons:',
    '  Adze:',
    '    traits:',
    '      - forceful',
    '    price: 100',
    '  "Arbalest":',
    '    price: 800',
    '    shortdesc: "Already here."',
    '  Club:',
    '    price: 0',
    '',
])

RUNES = '\n'.join([
    'pf2e_fundamental_runes:',
    '  weapon:',
    '    striking:',
    '      1:',
    '        name: "Striking"',
    '        level: 4',
    '      2:',
    '        name: "Greater Striking"',
    '        level: 12',
    '',
])


class InsertTest(unittest.TestCase):
    def test_adds_a_line_and_touches_nothing_else(self):
        written, added = item_text.insert_shortdesc(TABLE, {'Adze': 'An "adze".%r%rCuts.', 'Club': 'Wood.'})
        self.assertEqual(added, ['Adze', 'Club'])
        lines = written.split('\n')
        self.assertEqual(lines[3], '    shortdesc: "An \\"adze\\".%r%rCuts."')
        self.assertEqual([one for one in lines if 'shortdesc' not in one or 'Already' in one], TABLE.split('\n'))

    def test_leaves_existing_text_alone(self):
        written, added = item_text.insert_shortdesc(TABLE, {'Arbalest': 'New.'})
        self.assertEqual((written, added), (TABLE, []))

    def test_a_nested_grade_gets_it_at_its_own_indent(self):
        written, added = item_text.insert_shortdesc(RUNES, {'Greater Striking': 'Hits harder.'})
        self.assertEqual(added, ['Greater Striking'])
        self.assertIn('        name: "Greater Striking"\n        shortdesc: "Hits harder."\n        level: 12', written)


class NamingTest(unittest.TestCase):
    ITEMS = {name: {} for name in ['Greater Flaming', '+1 Armor Potency', 'Minor Reinforcing', 'Energy Resistant',
                                   "Mage's Hat", 'Alacritous Horseshoes (Greater)', 'Leather', 'Helm of Zeal',
                                   'Dragonplate (Avarice)', 'Dragonplate (Bestial)', 'Acid Flask (Lesser)']}

    def test_the_naming_rules(self):
        for wiki, game in [('Flaming (Greater)', 'Greater Flaming'), ('Armor Potency (+1)', '+1 Armor Potency'),
                           ('Reinforcing Rune (Minor)', 'Minor Reinforcing'), ('Energy-Resistant', 'Energy Resistant'),
                           ('Mage’s Hat', "Mage's Hat"), ('Alacritous Horsehoes (Greater)', 'Alacritous Horseshoes (Greater)'),
                           ('Leather Armor', 'Leather'), ('Helm Of Zeal', 'Helm of Zeal'),
                           ('Acid Flask (Lesser)', 'Acid Flask (Lesser)')]:
            self.assertEqual(harvest.match(wiki, self.ITEMS), [game], wiki)

    def test_a_family_is_every_variant(self):
        self.assertEqual(harvest.match('Dragonplate', self.ITEMS), ['Dragonplate (Avarice)', 'Dragonplate (Bestial)'])

    def test_no_match(self):
        self.assertEqual(harvest.match('Luck Blade', self.ITEMS), [])


class HarvestTest(unittest.TestCase):
    def page(self, *cards):
        return ''.join(f'[[include include:itemstatblock\n|item-name={name}\n|item-level=0\n|item-desc={desc}\n]]\n\n'
                       for name, desc in cards)

    def test_a_repeated_card_goes_to_the_greater_item(self):
        items = {'Living Mantle': {'table': 'pf2e_magicitem', 'shortdesc': False, 'traits': [], 'rarity': ''},
                 'Living Mantle (Greater)': {'table': 'pf2e_magicitem', 'shortdesc': False, 'traits': [], 'rarity': ''}}
        source = self.page(('Living Mantle', '<p>Lesser.</p>'), ('Living Mantle', '<p>Greater.</p>'))
        wanted, report = harvest.harvest([('mechanics:worn-items', source)], items, TERMS, {})
        self.assertEqual(wanted, {'pf2e_magicitem': {'Living Mantle': 'Lesser.', 'Living Mantle (Greater)': 'Greater.'}})

    def test_kept_unique_and_empty_cards(self):
        items = {'Old': {'table': 'pf2e_gear', 'shortdesc': True, 'traits': [], 'rarity': ''},
                 'Seal': {'table': 'pf2e_runes', 'shortdesc': False, 'traits': ['unique'], 'rarity': 'unique'},
                 'Chalk': {'table': 'pf2e_gear', 'shortdesc': False, 'traits': [], 'rarity': ''}}
        source = self.page(('Old', '<p>Hell.</p>'), ('Seal', '<p>Seal.</p>'), ('Chalk', ''))
        wanted, report = harvest.harvest([('p', source)], items, TERMS, {})
        self.assertEqual(wanted, {})
        self.assertEqual((report['kept'], report['unique'], report['empty']), ([('p', 'Old')], [('p', 'Seal')], [('p', 'Chalk')]))
        self.assertEqual(report['swaps'], [])

    def test_staff_edits_come_before_the_terms(self):
        items = {"Martyr's Shield": {'table': 'pf2e_shields', 'shortdesc': False, 'traits': [], 'rarity': ''}}
        desc = '<p>speech (Common and Empyrean). A champion of a righteous deity, like Iomedae or Vildeis, who fell.</p>'
        terms = item_text.Terms({'swaps': {'Empyrean': 'Aesyian'}, 'flags': {'Common': 'x'}, 'golarion_gods': ['Iomedae']})
        wanted, report = harvest.harvest([('p', self.page(("Martyr's Shield", desc)))], items, terms, {})
        self.assertEqual(wanted['pf2e_shields']["Martyr's Shield"],
                         'speech (Kamin and Aesyian). A champion of a righteous deity, who fell.')
        self.assertEqual(report['flags'], [])

    def test_a_favored_weapon_names_the_ea_god(self):
        deities = {'Gilead': {'fav_weapon': 'longbow'}, 'Kor': {'fav_weapon': 'warhammer'}}
        self.assertEqual(harvest.favored_weapons("such as Gilead's favored weapon", 'Composite Longbow', deities), [])
        self.assertEqual(harvest.favored_weapons("such as Erastil's favored weapon", 'Composite Longbow', deities),
                         [('favored weapon', 'the Ea god with this weapon is Gilead')])
        self.assertEqual(harvest.favored_weapons("Kor's favored weapon", 'Composite Longbow', deities),
                         [('Kor', "is named with a favored weapon, but Kor's is the warhammer"),
                          ('favored weapon', 'the Ea god with this weapon is Gilead')])


if __name__ == '__main__':
    unittest.main()
