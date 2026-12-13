"""python -m unittest scripts/test_import_foundry_assistive.py"""
import os
import sys
import unittest

import yaml

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import import_foundry_assistive as assistive  # noqa: E402
import item_text  # noqa: E402

TERMS = item_text.Terms({'swaps': {'Golarion': 'Ea'}})


def doc(name, **system):
    base = {'description': {'value': '<p>Made on Golarion.</p><p>Second.</p>'}, 'level': {'value': 0},
            'price': {'value': {'sp': 5}}, 'bulk': {'value': 0.1}, 'traits': {'rarity': 'common', 'value': []},
            'rules': []}
    base.update(system)
    return {'name': name, 'system': base}


class RowTest(unittest.TestCase):
    def test_price_is_in_copper(self):
        row, _ = assistive.row(doc('Cane', price={'value': {'gp': 1, 'sp': 5}}), TERMS)
        self.assertEqual(row['price'], 150)

    def test_text_is_markup_in_the_setting(self):
        row, _ = assistive.row(doc('Cane'), TERMS)
        self.assertEqual(row['shortdesc'], 'Made on Ea.%r%rSecond.')

    def test_golarion_words_the_terms_miss_are_cut(self):
        text = {'value': '<p>Rumors among Taldan high society.</p>'}
        row, _ = assistive.row(doc("Gossip's Eye", description=text), TERMS)
        self.assertEqual(row['shortdesc'], 'Rumors among high society.')

    def test_light_bulk_and_the_rest_of_the_shape(self):
        row, _ = assistive.row(doc('Cane'), TERMS)
        self.assertEqual(list(row), ['shortdesc', 'bulk', 'level', 'price', 'traits'])
        self.assertEqual(row['bulk'], 0.1)

    def test_rules_and_rarity_only_where_the_item_has_them(self):
        rule = {'key': 'FlatModifier', 'selector': ['fortitude'], 'value': 1}
        row, _ = assistive.row(doc('Mask', rules=[rule], traits={'rarity': 'uncommon', 'value': ['mechanical']}), TERMS)
        self.assertEqual(row['rules'], [rule])
        self.assertEqual(row['rarity'], 'uncommon')
        self.assertEqual(row['traits'], ['mechanical'])

    def test_a_wheelchair_is_ridden(self):
        row, _ = assistive.row(doc('Wheelchair'), TERMS)
        self.assertTrue(row['ridden'])
        self.assertNotIn('ridden', assistive.row(doc('Cane'), TERMS)[0])

    def test_every_ridden_name_is_imported(self):
        self.assertEqual([name for name in assistive.RIDDEN if name not in assistive.NAMES], [])

    def test_a_magical_item_is_marked_for_the_rpp_spend(self):
        self.assertTrue(assistive.row(doc('Spyglass Eye'), TERMS)[0]['assistive_spend'])
        self.assertNotIn('assistive_spend', assistive.row(doc('Cane'), TERMS)[0])

    def test_the_chair_of_inventions_is_ridden(self):
        self.assertTrue(assistive.row(doc('Chair of Inventions'), TERMS)[0]['ridden'])


class FoundryTextTest(unittest.TestCase):
    def test_a_link_reads_as_its_label_or_its_name(self):
        raw = '<p>Like a @UUID[Compendium.pf2e.equipment-srd.Item.Magical Prosthetic Eye] or a ' \
              '@UUID[Compendium.pf2e.equipment-srd.Item.Spyglass (Fine)]{Fine Spyglass}.</p>'
        self.assertEqual(assistive.foundry_text(raw), 'Like a Magical Prosthetic Eye or a Fine Spyglass.')

    def test_an_effect_link_is_dropped(self):
        raw = '<p>Scent.</p><p>@UUID[Compendium.pf2e.equipment-effects.Item.Effect: Bloodhound Olfactory Stimulators]</p>'
        self.assertEqual(assistive.foundry_text(raw), 'Scent.')

    def test_an_action_glyph_is_a_token(self):
        raw = '<p><strong>Activate</strong> <span class="action-glyph">F</span> (concentrate)</p>'
        self.assertEqual(assistive.foundry_text(raw), '**Activate** [f] (concentrate)')


class BuildTest(unittest.TestCase):
    def test_a_name_missing_from_the_pack_is_reported(self):
        items = {name: doc(name) for name in assistive.NAMES[1:]}
        catalogue, missing, _ = assistive.build(items, TERMS)
        self.assertEqual(missing, [assistive.NAMES[0]])
        self.assertEqual(len(catalogue), len(assistive.NAMES) - 1)

    def test_the_file_parses_under_its_section(self):
        catalogue, _, _ = assistive.build({name: doc(name) for name in assistive.NAMES}, TERMS)
        parsed = yaml.safe_load(assistive.rendered(catalogue))
        self.assertEqual(list(parsed), [assistive.SECTION])
        self.assertEqual(list(parsed[assistive.SECTION]), assistive.NAMES)


if __name__ == '__main__':
    unittest.main()
