"""python -m unittest scripts/test_feat_stat_lines.py"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import feat_stat_lines as feats  # noqa: E402

BATTLE_MEDICINE = {
    'description': {'value': "<p><strong>Requirements</strong> You're holding a @UUID[Compendium.pf2e.equipment-srd.Item.Healer's Toolkit]{healer's toolkit}.</p>"
                             '<hr /><p>Attempt a check as for [[/act treat-wounds]].</p>'},
    'frequency': None,
}


class LiftTest(unittest.TestCase):
    def test_what_the_card_lifts(self):
        lifted, rest = feats.lift_bold('**Frequency** once per hour; **Trigger** An ally falls.%rYou help.')
        self.assertEqual(lifted, {'Frequency': 'once per hour', 'Trigger': 'An ally falls.'})
        self.assertEqual(rest, 'You help.')

    def test_nothing_to_lift(self):
        self.assertEqual(feats.lift_bold('You help.'), ({}, 'You help.'))


class FoundryTest(unittest.TestCase):
    def test_lines_from_the_head_of_the_description(self):
        self.assertEqual(feats.foundry_lines(BATTLE_MEDICINE), {'Requirements': "You're holding a healer's toolkit."})

    def test_nothing_after_the_rule(self):
        system = {'description': {'value': '<p>Intro.</p><hr /><p><strong>Trigger</strong> Later.</p>'}}
        self.assertEqual(feats.foundry_lines(system), {})

    def test_a_structured_frequency(self):
        for given, said in [({'max': 1, 'per': 'day'}, 'once per day'), ({'max': 2, 'per': 'PT1H'}, 'twice per hour'),
                            ({'max': 3, 'per': 'PT10M'}, '3 times per 10 minutes'), (None, None)]:
            self.assertEqual(feats.frequency(given), said)

    def test_the_last_letter_is_kept(self):
        system = {'description': {'value': '<p><strong>Frequency</strong> once per hour</p><hr /><p>x</p>'}}
        self.assertEqual(feats.foundry_lines(system), {'Frequency': 'once per hour'})

    def test_ea_names_lead_to_foundry_names(self):
        self.assertIn('Hobgoblin Lore', feats.foundry_names('Arvek Lore'))
        self.assertIn('Dwarven Weapon Familiarity', feats.foundry_names('Khazadi Weapon Familiarity'))
        self.assertIn('Evasiveness', feats.foundry_names('Evasiveness (Rogue)'))
        self.assertIn('Tree Climber (Elf)', feats.foundry_names('Tree Climber (Sildanyar)'))
        self.assertEqual(feats.foundry_names("Gray Halls's Call")[1], "Boneyard's Call")


class PlanTest(unittest.TestCase):
    def test_adds_only_what_the_card_cannot_show(self):
        game = {'Battle Medicine': ('pf2e_feat_skill', {'shortdesc': 'You patch wounds.'}),
                'Shield Block': ('pf2e_feat_general', {'shortdesc': '**Trigger** You take damage.%rYou block.'}),
                'Fielded': ('pf2e_feat_general', {'shortdesc': 'x', 'requirements': 'A shield.'})}
        foundry = {'Battle Medicine': BATTLE_MEDICINE,
                   'Shield Block': {'description': {'value': '<p><strong>Trigger</strong> You take damage.</p><hr />'}},
                   'Fielded': {'description': {'value': '<p><strong>Requirements</strong> A shield.</p><hr />'}}}
        wanted, report = feats.plan(game, foundry)
        self.assertEqual(wanted, {'pf2e_feat_skill': {'requirements': {'Battle Medicine': "You're holding a healer's toolkit."}}})
        self.assertEqual(report['differs'], [])

    def test_a_mention_the_card_cannot_place(self):
        game = {'Odd': ('pf2e_feat_general', {'shortdesc': 'You act.%r**Frequency** once per day'})}
        _, report = feats.plan(game, {'Odd': {'description': {'value': '<p>You act.</p>'}}})
        self.assertEqual(report['unplaced'], [('Odd', 'Frequency')])


if __name__ == '__main__':
    unittest.main()
