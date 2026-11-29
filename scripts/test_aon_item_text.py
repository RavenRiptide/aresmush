"""python -m unittest scripts/test_aon_item_text.py"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import aon_item_text as aon  # noqa: E402

PAGE = '''<title
    level="1"
    right="Item 7+"
>
[Retrieval Belt](/Equipment.aspx?ID=3102)
</title>

<traits>
<trait label="Uncommon" url="/Traits.aspx?ID=721" />
</traits>

<column gap="tiny">
**Usage** worn belt
<row gap="tiny"><row>**Activate**</row><actions string="Single Action" /><row>([manipulate](/Traits.aspx?ID=104))</row></row>
</column>

---

This belt is tied to an extradimensional space.<br />Many are found with an item inside.

**Activate—Retrieve Item** <actions string="Free Action" /> ;   **Effect** The _item_ appears.

<title
level="2"
right="Item 7"
>
Retrieval Belt
</title>

<column gap="tiny">
**Price** 340 gp
</column>

<title
level="2"
right="Item 13"
>
Retrieval Belt (Major)
</title>

<column gap="tiny">
**Price** 2,500 gp
</column>

---

The belt can store up to 10 items at a time.
'''


class ToMarkupTest(unittest.TestCase):
    def test_links_actions_and_italics(self):
        text = '**Activate** <actions string="Two Actions" /> ([manipulate](/Traits.aspx?ID=104)); a _+1 [striking](/x) sword_ hums.'
        self.assertEqual(aon.to_markup(text), '**Activate** [2] (manipulate); a *+1 striking sword* hums.')

    def test_an_action_range(self):
        self.assertEqual(aon.to_markup('<actions string="Single Action to Three Actions" />'), '[1] to [3]')

    def test_italics_closed_against_the_next_word(self):
        self.assertEqual(aon.to_markup('This _+1 resilient breastplate_is bronze.'), 'This *+1 resilient breastplate* is bronze.')

    def test_breaks_rules_and_paragraphs(self):
        self.assertEqual(aon.to_markup('One.<br />Two.\n\n---\n\nThree\ncontinued.'), 'One.%r%rTwo.%r%rThree continued.')

    def test_a_heading_or_table_ends_the_description(self):
        self.assertEqual(aon.to_markup('Cold iron hurts fey.\n\n## Cold Iron Items\n\n<table><tr><td>5</td></tr></table>'),
                         'Cold iron hurts fey.')
        self.assertEqual(aon.to_markup('Silver hurts devils.\n\n<table><tr><td>3</td></tr></table>'), 'Silver hurts devils.')


class PageTextTest(unittest.TestCase):
    page = {'markdown': PAGE}

    def test_the_description_with_its_header_activation(self):
        self.assertEqual(aon.page_text(self.page, 'Retrieval Belt'),
                         '**Activate** [1] (manipulate)%r%rThis belt is tied to an extradimensional space.%r%r'
                         'Many are found with an item inside.%r%r**Activate--Retrieve Item** [f]; **Effect** The *item* appears.')

    def test_a_grade_adds_its_own_line(self):
        self.assertTrue(aon.page_text(self.page, 'Retrieval Belt (major)').endswith(
            'appears.%r%rThe belt can store up to 10 items at a time.'))

    def test_a_grade_the_page_lacks(self):
        self.assertIsNone(aon.page_text(self.page, 'Retrieval Belt (Greater)'))

    def test_a_section(self):
        page = {'markdown': '<title level="3" right="">Versatile Vials</title> You make vials.\n\n<title level="3" right="">Quick Alchemy</title> No.'}
        self.assertEqual(aon.page_text(page, section='Versatile Vials'), 'You make vials.')

    def test_unique(self):
        self.assertTrue(aon.unique({'markdown': '<trait label="Unique" url="/x" />'}))
        self.assertFalse(aon.unique(self.page))


class AliasTest(unittest.TestCase):
    def test_where_aon_keeps_it(self):
        self.assertEqual(aon.alias('Sildanyari Chain (High-Grade)'), ('Elven Chain', 'Elven Chain (High-Grade)', None))
        self.assertEqual(aon.alias('Potion of Fire Resistance (Lesser)'), ('Potion of Resistance', 'Potion of Resistance (Lesser)', None))
        self.assertEqual(aon.alias('Cold Iron Ammunition (Low-Grade)'), ('Cold Iron', None, None))
        self.assertEqual(aon.alias('Versatile Vial (Major)'), ('Alchemy', None, 'Versatile Vials'))
        self.assertEqual(aon.alias("Medusa's Scream (Greater)"), ("Medusa's Scream", "Medusa's Scream (Greater)", None))
        self.assertEqual(aon.alias('Tiger Fork'), ('Tiger Fork', 'Tiger Fork', None))

    def test_staff_edits(self):
        text, missed = aon.edit('Sildanyari Chain (Standard-Grade)', 'Elven chain, by elven artisans; elven chain is quiet.')
        self.assertEqual((text, missed), ('Sildanyari chain, by sildanyari artisans; sildanyari chain is quiet.', []))


if __name__ == '__main__':
    unittest.main()
