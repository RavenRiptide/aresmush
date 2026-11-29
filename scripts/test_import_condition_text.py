"""python -m unittest scripts/test_import_condition_text.py"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import import_condition_text as conditions  # noqa: E402
import item_text  # noqa: E402

STRINGS = {'PF2E': {'condition': {'sickened': {'rules': '<p>You feel ill.</p>'}}}}

TERMS = item_text.Terms({'swaps': {'Golarion': 'Ea'}})

TABLE = ('pf2e_conditions:\r\n'
         '  Dying:\r\n'
         '    short_descr: You are bleeding out.\r\n'
         '    value: true\r\n'
         '  Prone:\r\n'
         '    short_descr: You are on the ground.\r\n')


class MarkupTest(unittest.TestCase):
    def test_text_from_the_language_file(self):
        self.assertEqual(conditions.markup('<p>@Localize[PF2E.condition.sickened.rules]</p>', STRINGS), 'You feel ill.')

    def test_an_unknown_localize_is_left_for_the_review(self):
        self.assertIn('@Localize', conditions.localized('@Localize[PF2E.nothing]', STRINGS))

    def test_a_condition_link_reads_as_prose(self):
        raw = '<p>You gain the @UUID[Compendium.pf2e.conditionitems.Item.Wounded]{Wounded 1} condition.</p>'
        self.assertEqual(conditions.markup(raw, {}), 'You gain the wounded 1 condition.')

    def test_a_hyphenated_condition_is_all_lower_case(self):
        raw = '<p>You are @UUID[Compendium.pf2e.conditionitems.Item.Off-Guard].</p>'
        self.assertEqual(conditions.markup(raw, {}), 'You are off-guard.')

    def test_a_computed_dc_is_left_to_the_sentence(self):
        raw = '<p>Succeed at a @Check[flat|showDC:all|dc:resolve(5+@item.badge.value)] with a DC equal to 5.</p>'
        self.assertEqual(conditions.markup(raw, {}), 'Succeed at a flat check with a DC equal to 5.')

    def test_a_fixed_dc_is_kept(self):
        self.assertEqual(conditions.markup('<p>Roll a @Check[flat|showDC:all|dc:15].</p>', {}), 'Roll a flat check (DC 15).')

    def test_a_list_is_one_item_to_a_line(self):
        raw = '<p>You wake up.</p><ul><li>You take damage.</li><li>You are healed.</li></ul>'
        self.assertEqual(conditions.markup(raw, {}), 'You wake up.%r%r%t- You take damage.%r%t- You are healed.')


class PlanTest(unittest.TestCase):
    def test_persistent_is_foundrys_persistent_damage(self):
        game = {'Persistent': {'short_descr': 'x'}, 'Missing': {'short_descr': 'y'}}
        foundry = {'Persistent Damage': '<p>You burn on Golarion.</p>', 'Broken': '<p>Broken.</p>'}
        wanted, report = conditions.plan(game, foundry, {}, TERMS)
        self.assertEqual(wanted, {'Persistent': 'You burn on Ea.'})
        self.assertEqual(report['swapped'], [('Persistent', 'Golarion', 'Ea')])
        self.assertEqual(report['unmatched'], ['Missing'])
        self.assertEqual(report['not_stocked'], ['Broken'])

    def test_a_description_already_there_is_kept(self):
        wanted, report = conditions.plan({'Prone': {'description': 'Mine.'}}, {'Prone': '<p>Theirs.</p>'}, {}, TERMS)
        self.assertEqual(wanted, {})
        self.assertEqual(report['kept'], ['Prone'])

    def test_leftover_markup_is_listed(self):
        _, report = conditions.plan({'Odd': {}}, {'Odd': '<p>See @Embed[x].</p>'}, {}, TERMS)
        self.assertEqual(report['leftover'], [('Odd', '@Embed')])


class WriteTest(unittest.TestCase):
    def test_adds_a_description_and_keeps_the_line_endings(self):
        written = conditions.write_table(TABLE, {'Dying': 'You are dying.'})
        self.assertEqual(written, TABLE.replace('  Dying:\r\n', '  Dying:\r\n    description: "You are dying."\r\n'))
        self.assertNotIn('\n', written.replace('\r\n', ''))

    def test_short_descr_is_untouched(self):
        written = conditions.write_table(TABLE, {'Dying': 'You are dying.', 'Prone': 'Down.'})
        self.assertEqual(written.count('short_descr'), 2)
        self.assertIn('    short_descr: You are on the ground.\r\n', written)


if __name__ == '__main__':
    unittest.main()
