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
