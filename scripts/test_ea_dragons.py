"""python -m unittest scripts/test_ea_dragons.py"""
import json
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import ea_dragons as dragons  # noqa: E402

FORMS = [
    {'label': 'Avarice Dragon', 'value': {'breathShape': 'cone', 'damageType': 'poison', 'dragonType': 'avarice',
                                          'saveType': 'fortitude', 'tradition': 'occult'}},
    {'label': 'Brine Dragon', 'value': {'breathShape': 'line', 'damageType': 'bludgeoning', 'dragonType': 'brine',
                                        'saveType': 'reflex', 'tradition': 'primal'}},
]

EFFECTS = '\n'.join([
    'pf2e_effects:',
    '  "Spell Effect: Dragon Form":',
    '    rules:',
    f'      - choices: {json.dumps(FORMS)}',
])

TABLE = '\n'.join([
    'pf2e_dragons:',
    '  replaces:',
    '    Conspirator: { name: Avarice }',
    '    Brine: { name: Brine, damage: acid }',
    '  left_out:',
    '    - Mirage',
    '',
])


class CopyingTheBreath(unittest.TestCase):

    def test_each_dragon_takes_its_breath_from_dragon_form(self):
        self.assertEqual(dragons.breath_table(EFFECTS)['Avarice'],
                         {'tradition': 'occult', 'damage': 'poison', 'save': 'Fortitude', 'breath': 'cone'})

    def test_a_row_gains_its_breath_after_its_name(self):
        out = dragons.dragon_rows(TABLE, dragons.breath_table(EFFECTS))

        self.assertIn('    Conspirator: { name: Avarice, tradition: occult, damage: poison, save: Fortitude, breath: cone }',
                      out)

    def test_a_row_keeps_its_own_damage(self):
        out = dragons.dragon_rows(TABLE, dragons.breath_table(EFFECTS))

        self.assertIn('    Brine: { name: Brine, tradition: primal, damage: acid, save: Reflex, breath: line }', out)

    def test_the_rest_of_the_file_is_left_alone(self):
        out = dragons.dragon_rows(TABLE, dragons.breath_table(EFFECTS))

        self.assertTrue(out.startswith('pf2e_dragons:\n  replaces:\n'))
        self.assertTrue(out.endswith('  left_out:\n    - Mirage\n'))

    def test_running_it_twice_changes_nothing(self):
        breath = dragons.breath_table(EFFECTS)
        once = dragons.dragon_rows(TABLE, breath)

        self.assertEqual(dragons.dragon_rows(once, breath), once)


class DragonFormTextTest(unittest.TestCase):
    def test_the_table_keeps_eas_dragons_by_their_ea_names(self):
        text = ('You choose a dragon.%r%r' + dragons.SPELL_TABLE_HEAD +
                '%r**Adamantine** | Primal | Burrow | Cone of bludgeoning | Reflex'
                '%r**Barrage** | Arcane | - | Cone of force | Reflex'
                '%r**Conspirator** | Occult | Climb | Cone of poison | Fortitude')
        out = dragons.dragon_form_text(text)
        self.assertIn('%r**Avarice** | Occult | Climb | Cone of poison | Fortitude%r**Terra** |', out)
        self.assertNotIn('Barrage', out)
        self.assertTrue(out.startswith('You choose a dragon.%r%r'))

    def test_text_without_the_table_is_left_alone(self):
        self.assertEqual(dragons.dragon_form_text('Fire.'), 'Fire.')


if __name__ == '__main__':
    unittest.main()
