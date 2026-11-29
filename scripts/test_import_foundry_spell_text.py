"""python -m unittest scripts/test_import_foundry_spell_text.py"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import import_foundry_spell_text as spell_text  # noqa: E402


class TrimTest(unittest.TestCase):
    def test_only_whole_breaks_and_spaces_go(self):
        self.assertEqual(spell_text.trim('%r%r rest for an hour %r'), 'rest for an hour')
        self.assertEqual(spell_text.trim('rr'), 'rr')

    def test_a_last_letter_r_is_kept(self):
        self.assertEqual(spell_text.to_markup('<p>The target is immune for 1 hour</p>'), 'The target is immune for 1 hour')

    def test_the_split_fields_keep_it_too(self):
        effect, heighten = spell_text.split_heighten('You hover%r%r**Heightened (+1)** Longer')
        self.assertEqual((effect, heighten), ('You hover', '**+1:** Longer'))
        trigger, effect = spell_text.split_trigger('**Trigger** You fall%r%rYou hover')
        self.assertEqual((trigger, effect), ('You fall', 'You hover'))


if __name__ == '__main__':
    unittest.main()
