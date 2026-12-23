require "plugin_test_loader"
require_relative "support/advance_chosen_drafts"

module AresMUSH
  module Pf2e

    # What a level-up has settled so far, as one tree that `advance/review` draws as "Options So Far" and the
    # portal's Level Advancement tab sends as plain text.
    describe "AdvanceChosen" do
      CHOSEN_DRAFTS = AdvanceChosenDrafts::DRAFTS

      # "Options So Far" for each draft, as the review drew it before the tree existed.
      CHOSEN_REVIEW_LINES = {
        'feat_choice' => [ "<C>Feats:%xn %r%b%b<C>Class:%xn Barbarian Dedication%r%b%b<C>Skill:%xn Assurance (Athletics)",
                           "<C>Hit Points:%xn 10", "<C>Class Features:%xn Bravery, Shield Block" ],
        'open_slots' => [ "<C>Raise Skill:%xn Athletics", "<C>Repertoire:%xn %r%b%b<C>1st-rank:%xn Fear" ],
        'retrains' => [ "<C>Retrains:%xn Animal Accomplice (with Pet) to Reach Spell" ],
        'class_options' => [ "<C>Class Feature Option:%xn %r%b%b<C>Fighter Weapon Mastery:%xn Axe", "<C>Archetype:%xn Barbarian",
                             "<C>Archetype Specialty Choice:%xn %r%b%b<C>Barbarian:%xn %r%b%b%b%b%xhChoice:%xn Fury Instinct" ],
        'nested' => [ "<C>Combat Stats:%xn %r%b%b<C>Proficiencies:%xn %r%b%b%b%b%xhWeapon Proficiencies:%xn%r%b%b%b%b%b%b%xhMartial:%xn" \
                      "%r%b%b%b%b%b%b%b%b%xhRank:%xn Expert%r%b%b%b%b%b%b%b%b%xhNote:%xn #{{ 'a' => 'b' }}%r%b%b%b%b%b%b%xhSimple:%xn Expert" \
                      "%r%b%b<C>Perception:%xn Expert%r%b%b<C>Saves:%xn fortitude, reflex",
                      "<C>Key Attribute:%xn Strength" ],
        'innate' => [ "<C>Magic Stats:%xn %r%b%b<C>Gnome Obsession:%xn %r%b%b%b%b%xhInnate Spell:%xn%r%b%b%b%b%b%b%xhName:%xn Daze" \
                      "%r%b%b%b%b%b%b%xhSpell Rank:%xn Cantrip%r%b%b%b%b%b%b%xhTradition:%xn Occult" \
                      "%r%b%b%b%b%b%b%xhSpellcasting Attribute Modifier:%xn Charisma" \
                      "%r%b%b<C>Spell Feat:%xn %r%b%b%b%b%xhSpellcasting Attribute Modifier:%xn Charisma",
                      "<C>Innate Top:%xn %r%b%b<C>Innate Spell:%xn%r%b%b%b%b%xhName:%xn Light%r%b%b%b%b%xhSpell Rank:%xn Cantrip" \
                      "%r%b%b%b%b%xhTradition:%xn Arcane, Divine" ]
      }.freeze

      def review_of(draft)
        template = PF2AdvanceReviewTemplate.allocate
        allow(template).to receive(:item_color).and_return('<C>')
        char = double('char', :pf2_advancement => draft['advancement'], :pf2_to_assign => draft['to_assign'])
        template.instance_variable_set(:@char, char)
        template.instance_variable_set(:@to_assign, draft['to_assign'])
        template.build_advancement
      end

      def tree_of(name)
        AdvanceChosen.tree(CHOSEN_DRAFTS[name]['advancement'], CHOSEN_DRAFTS[name]['to_assign'])
      end

      def texts(nodes)
        nodes.flat_map { |node| [ node['heading'], node['text'] ].compact + texts(node['rows'] || []) }
      end

      describe "the review screen" do
        CHOSEN_DRAFTS.each_key do |name|
          it "should draw the #{name} draft as it always has" do
            expect(review_of(CHOSEN_DRAFTS[name])).to eq CHOSEN_REVIEW_LINES[name]
          end
        end
      end

      describe :tree do
        it "should show a feat with the choice made for it, and what the level gives outright" do
          expect(tree_of('feat_choice')).to eq [
            { 'heading' => 'Feats', 'rows' => [ { 'heading' => 'Class', 'text' => 'Barbarian Dedication' },
                                                { 'heading' => 'Skill', 'text' => 'Assurance (Athletics)' } ] },
            { 'heading' => 'Hit Points', 'text' => '10' },
            { 'heading' => 'Class Features', 'text' => 'Bravery, Shield Block' }
          ]
        end

        it "should leave out every slot still open" do
          expect(tree_of('open_slots')).to eq [
            { 'heading' => 'Raise Skill', 'text' => 'Athletics' },
            { 'heading' => 'Repertoire', 'rows' => [ { 'heading' => '1st-rank', 'text' => 'Fear' } ] }
          ]
        end

        it "should show a retrain made and leave out one still owed" do
          expect(tree_of('retrains')).to eq [ { 'heading' => 'Retrains', 'text' => 'Animal Accomplice (with Pet) to Reach Spell' } ]
        end

        it "should show a class option chosen and the archetype picks made" do
          expect(tree_of('class_options')).to eq [
            { 'heading' => 'Class Feature Option', 'rows' => [ { 'heading' => 'Fighter Weapon Mastery', 'text' => 'Axe' } ] },
            { 'heading' => 'Archetype', 'text' => 'Barbarian' },
            { 'heading' => 'Archetype Specialty Choice',
              'rows' => [ { 'heading' => 'Barbarian', 'rows' => [ { 'heading' => 'Choice', 'text' => 'Fury Instinct' } ] } ] }
          ]
        end

        it "should nest a hash four levels deep, and leave out an empty list" do
          expect(tree_of('nested')).to eq [
            { 'heading' => 'Combat Stats', 'rows' => [
              { 'heading' => 'Proficiencies', 'rows' => [
                { 'heading' => 'Weapon Proficiencies', 'rows' => [
                  { 'heading' => 'Martial', 'rows' => [ { 'heading' => 'Rank', 'text' => 'Expert' },
                                                        { 'heading' => 'Note', 'text' => { 'a' => 'b' }.to_s } ] },
                  { 'heading' => 'Simple', 'text' => 'Expert' }
                ] }
              ] },
              { 'heading' => 'Perception', 'text' => 'Expert' },
              { 'heading' => 'Saves', 'text' => 'fortitude, reflex' }
            ] },
            { 'heading' => 'Key Attribute', 'text' => 'Strength' }
          ]
        end

        it "should show a chosen innate spell's details, and leave out one still open" do
          gnome = tree_of('innate').first['rows'].first

          expect(gnome).to eq('heading' => 'Gnome Obsession', 'rows' => [
            { 'heading' => 'Innate Spell', 'spell' => true, 'rows' => [
              { 'heading' => 'Name', 'text' => 'Daze' }, { 'heading' => 'Spell Rank', 'text' => 'Cantrip' },
              { 'heading' => 'Tradition', 'text' => 'Occult' }, { 'heading' => 'Spellcasting Attribute Modifier', 'text' => 'Charisma' }
            ] }
          ])
          expect(texts(tree_of('innate'))).not_to include 'Open Feat'
        end

        it "should capitalize a name in parentheses, as a feat's choice is" do
          expect(AdvanceChosen.format_stat_heading('Bone Magic (Primal)')).to eq 'Bone Magic (Primal)'
        end

        it "should say in sentences what the level's feats give" do
          draft = { 'advancement' => { 'hit points' => 10, 'grants' => { 'Eyes of Night' => { 'special' => [ 'Darkvision' ] } } }, 'to_assign' => {} }

          expect(AdvanceChosen.tree(draft['advancement'], {}).last)
            .to eq('heading' => 'From Your Feats', 'rows' => [ { 'heading' => 'Eyes of Night', 'text' => 'You gain darkvision.' } ])
          expect(review_of(draft).last).to eq "<C>From Your Feats:%xn %r%b%b<C>Eyes of Night:%xn You gain darkvision."
        end

        it "should carry no colour codes" do
          CHOSEN_DRAFTS.each_key { |name| expect(texts(tree_of(name)).grep(/%/)).to eq [] }
        end

        it "should answer nothing for an empty draft" do
          expect(AdvanceChosen.tree(nil, nil)).to eq []
        end
      end
    end
  end
end
