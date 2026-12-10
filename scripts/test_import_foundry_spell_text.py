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


class MarkupTest(unittest.TestCase):
    def test_an_item_wrapped_in_a_paragraph_stays_on_its_line(self):
        self.assertEqual(spell_text.to_markup('<p>You gain:</p><ul><li><p>AC = 18.</p></li><li><p>10 HP.</p></li></ul>'),
                         'You gain:%r%r%t- AC = 18.%r%t- 10 HP.')

    def test_a_nested_list_is_indented_under_its_item(self):
        self.assertEqual(spell_text.to_markup('<ul><li><p><strong>Ant</strong></p><ul><li>Speed 30 feet</li></ul></li></ul>'),
                         '%t- **Ant**%r%t%t- Speed 30 feet')

    def test_a_table_is_a_line_a_row(self):
        raw = ('<p>Roll on the table.</p><table><thead><tr><th>Result</th><th>Effect</th></tr></thead>'
               '<tbody><tr><td>1</td><td>Frightened 2</td></tr></tbody></table>')
        self.assertEqual(spell_text.to_markup(raw), 'Roll on the table.%r%r**Result** | **Effect**%r**1** | Frightened 2')

    def test_an_inline_roll_reads_as_its_formula_without_its_flavor(self):
        self.assertEqual(spell_text.to_markup('<p>Roll [[/r 1d4 #Creative Splash]] for the color.</p>'),
                         'Roll 1d4 for the color.')

    def test_damage_reads_as_its_formula_and_type(self):
        self.assertEqual(spell_text.to_markup('<p>It takes @Damage[2d6[fire]] damage.</p>'), 'It takes 2d6 fire damage.')
    def test_an_action_glyph_is_the_token_the_cards_draw(self):
        self.assertEqual(spell_text.to_markup('<p><strong>Melee</strong> <span class="action-glyph">1</span> jaws</p>'),
                         '**Melee** [1] jaws')
    def test_a_spell_link_is_its_name_in_lowercase_italics(self):
        self.assertEqual(spell_text.to_markup('<p>@UUID[Compendium.pf2e.spells-srd.Item.Illusory Disguise] hides you.</p>'),
                         '*illusory disguise* hides you.')
    def test_an_automation_link_goes_but_its_label_stays(self):
        raw = ('<p><strong>@UUID[Compendium.pf2e.spell-effects.Item.Spell Effect: Animal Form (Ape)]{Ape}</strong> climbs. '
               'It ends. @UUID[Compendium.pf2e.feat-effects.Item.Effect: Something]</p>')
        self.assertEqual(spell_text.to_markup(raw), '**Ape** climbs. It ends.')


class AtRankTest(unittest.TestCase):
    def test_a_dice_count_is_worked_out_at_the_listed_rank(self):
        self.assertEqual(spell_text.at_rank('dealing (1+(ceil((@item.level - 4) / 2)))d6 piercing damage', 5),
                         'dealing 2d6 piercing damage')

    def test_a_bonus_of_nothing_is_left_off(self):
        self.assertEqual(spell_text.at_rank('takes (1d6+max(0, floor(@item.rank/2) -3)) electricity damage', 6),
                         'takes 1d6 electricity damage')
        self.assertEqual(spell_text.at_rank('takes (1d6+max(0, floor(@item.rank/2) -3)) electricity damage', 8),
                         'takes 1d6+1 electricity damage')

    def test_plain_parentheses_are_left_alone(self):
        self.assertEqual(spell_text.at_rank('a burst (10 feet) of fire', 3), 'a burst (10 feet) of fire')


if __name__ == '__main__':
    unittest.main()
