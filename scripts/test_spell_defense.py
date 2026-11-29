"""python -m unittest scripts/test_spell_defense.py"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import spell_defense as defense  # noqa: E402


class DecideTest(unittest.TestCase):
    def test_staff_choices(self):
        cases = [
            ('basic Reflex', 'basic Reflex', 'basic Reflex'),                  # they agree
            ('Will', 'basic Will', 'basic Will'),                               # AoN drops "basic": Foundry's
            ('Fortitude (see text)', 'Fortitude', 'Fortitude (see text)'),      # AoN's note kept
            ('', 'basic Fortitude', ''),                                        # AoN shows none: none
            ('Will', '', 'Will'),                                               # only AoN has one
            ('', '', ''),
        ]
        for aon, foundry, chosen in cases:
            self.assertEqual(defense.decide(aon, foundry), chosen, (aon, foundry))


class FoundryTest(unittest.TestCase):
    def test_as_aon_would_write_it(self):
        self.assertEqual(defense.foundry_defense({'save': 'reflex', 'basic': True}), 'basic Reflex')
        self.assertEqual(defense.foundry_defense({'save': 'will', 'basic': False}), 'Will')
        self.assertEqual(defense.foundry_defense({'attack': True}), 'AC')
        self.assertEqual(defense.foundry_defense({'attack': True, 'save': 'fortitude', 'basic': True}), 'AC and basic Fortitude')
        self.assertEqual(defense.foundry_defense(None), '')


class AonTest(unittest.TestCase):
    def test_current_entries_only_and_plain_apostrophes(self):
        rows = [{'name': 'Fireball', 'saving_throw': 'basic Reflex', 'remaster_id': ['spell-1530']},
                {'name': 'Fireball', 'saving_throw': 'basic Reflex '},
                {'name': 'Nature’s Enmity', 'saving_throw': None}]
        self.assertEqual(defense.aon_defenses(rows), {'fireball': 'basic Reflex', "nature's enmity": ''})


if __name__ == '__main__':
    unittest.main()
