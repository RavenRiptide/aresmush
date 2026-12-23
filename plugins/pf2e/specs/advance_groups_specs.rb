require "plugin_test_loader"
require_relative "support/advance_chosen_drafts"

module AresMUSH
  module Pf2e

    # What a level-up has settled so far, in the groups the portal's Level Advancement tab shows: one group for
    # each kind of pick, as chargen's tab shows them, and whatever else the level writes in plain rows.
    describe "AdvanceGroups" do
      GROUP_DRAFTS = AdvanceChosenDrafts::DRAFTS.merge(
        'everything_else' => {
          'advancement' => { 'raise ability' => %w(Strength Dexterity Constitution Intelligence), 'languages' => [ 'Silya', 'open' ],
                             'action' => [ 'Reactive Strike' ], 'reaction' => [ 'Shield Block' ],
                             'archetype_features' => [ 'Rage' ], 'archetype_deity' => 'Torag',
                             'archetype_edicts' => [ 'Defend your people', 'Keep your word' ], 'archetype_anathema' => [ 'Show mercy to enemies' ],
                             'archetype_sanctification' => 'holy', 'signature' => { '1' => [ 'Fear' ] },
                             'spellbook' => { 'Wizard' => { '2' => [ 'Blur', 'open' ] } },
                             'repertoire_swap' => { 'level' => 1, 'old' => 'Alarm', 'new' => 'Fear' } },
          'to_assign' => { 'archetype' => 'Champion', 'archetype key ability' => 'Strength' }
        }
      ).freeze

      def groups_of(name, rank_after: lambda { |_skill| 'expert' })
        AdvanceGroups.groups(GROUP_DRAFTS[name]['advancement'], GROUP_DRAFTS[name]['to_assign'], :rank_after => rank_after)
      end

      def tables(name)
        group(name, 'When You Finish This Level')[:tables]
      end

      def group(name, heading)
        groups_of(name).find { |found| found[:heading] == heading }
      end

      def headings(name)
        groups_of(name).map { |found| found[:heading] }
      end

      it "should list feats by type, labelled as chargen labels them, with the choice made for a feat" do
        expect(group('feat_choice', 'Feats')[:rows]).to eq [
          { label: 'Class', items: [ { name: 'Barbarian Dedication', kind: 'feat' } ] },
          { label: 'Skill', items: [ { name: 'Assurance', kind: 'feat', label: 'Assurance (Athletics)' } ] }
        ]
      end

      it "should list each feat's choice and each class feature option under Choices" do
        expect(group('feat_choice', 'Choices')[:rows]).to eq [ { label: 'Assurance', items: [ { name: 'Athletics', kind: 'choice' } ] } ]
        expect(group('class_options', 'Choices')[:rows]).to eq [ { label: 'Fighter Weapon Mastery', items: [ { name: 'Axe', kind: 'choice' } ] } ]
      end

      it "should list the class features the level gives, and its actions and reactions" do
        expect(group('feat_choice', 'Class Features')[:rows]).to eq [
          { label: 'Features', items: [ { name: 'Bravery', kind: 'charclass_features' }, { name: 'Shield Block', kind: 'charclass_features' } ] }
        ]
        expect(group('everything_else', 'Class Features')[:rows]).to eq [
          { label: 'Actions', items: [ { name: 'Reactive Strike', kind: 'action' } ] },
          { label: 'Reactions', items: [ { name: 'Shield Block', kind: 'action' } ] }
        ]
      end

      it "should give each skill increase the rank it reaches" do
        ranks = groups_of('open_slots', :rank_after => lambda { |skill| skill == 'Athletics' ? 'expert' : nil })

        expect(ranks.find { |found| found[:heading] == 'Skills' }[:rows]).to eq [ { label: 'Athletics', text: 'Expert' } ]
      end

      it "should leave out every pick still open" do
        expect(headings('open_slots')).to eq [ 'Skills', 'Spells' ]
      end

      it "should list attribute boosts and languages" do
        expect(group('everything_else', 'Attribute Boosts')[:rows]).to eq [
          { label: 'Boosts', items: %w(Strength Dexterity Constitution Intelligence).map { |name| { name: name, kind: 'attribute' } } }
        ]
        expect(group('everything_else', 'Languages')[:rows]).to eq [ { label: 'Languages', items: [ { name: 'Silya', kind: 'language' } ] } ]
      end

      it "should gather the archetype's picks in one group" do
        expect(group('class_options', 'Archetype')[:rows]).to eq [ { label: 'Archetype', text: 'Barbarian' }, { label: 'Specialty', text: 'Fury Instinct' } ]
        expect(group('everything_else', 'Archetype')[:rows]).to eq [
          { label: 'Archetype', text: 'Champion' },
          { label: 'Features', items: [ { name: 'Rage', kind: 'archetype_features' } ] },
          { label: 'Key Attribute', text: 'Strength' },
          { label: 'Deity', text: 'Torag' },
          { label: 'Edicts', text: 'Defend your people, Keep your word' },
          { label: 'Anathema', text: 'Show mercy to enemies' },
          { label: 'Sanctification', text: 'holy' }
        ]
      end

      it "should list spells by list and rank, as chargen does, and a spell swap in words" do
        expect(group('open_slots', 'Spells')[:rows]).to eq [
          { label: 'Repertoire', ranks: [ { rank: '1st Rank', spells: [ { name: 'Fear', kind: 'spell' } ] } ] }
        ]
        expect(group('innate', 'Spells')[:rows]).to eq [
          { label: 'Innate Spells', ranks: [ { rank: 'Cantrips', spells: [ { name: 'Daze', kind: 'spell' } ] } ] }
        ]
        expect(group('everything_else', 'Spells')[:rows]).to eq [
          { label: 'Spellbook', ranks: [ { rank: '2nd Rank', spells: [ { name: 'Blur', kind: 'spell' } ] } ] },
          { label: 'Signature Spells', ranks: [ { rank: '1st Rank', spells: [ { name: 'Fear', kind: 'spell' } ] } ] },
          { label: 'Spell Swap', text: 'Fear, replacing Alarm' }
        ]
      end

      # The tab sends the level's repertoire and spellbook as lists whose spells can be replaced, in place of their rows.
      describe "spell lists with Replace" do
        LISTS = [ { type: 'repertoire', class: 'Sorcerer', list: 'repertoire:Sorcerer', title: 'Your Repertoire',
                    spells: [ { name: 'Fear', element: 'spell:repertoire:Sorcerer:1' } ] } ].freeze

        def with_lists(name, lists)
          AdvanceGroups.groups(GROUP_DRAFTS[name]['advancement'], GROUP_DRAFTS[name]['to_assign'],
                               :rank_after => lambda { |_skill| 'expert' }, :spell_lists => lists)
        end

        it "should put the lists in the Spells group, and no repertoire or spellbook rows" do
          spells = with_lists('everything_else', LISTS).find { |one| one[:heading] == 'Spells' }

          expect(spells[:lists]).to eq LISTS
          expect(spells[:rows].map { |row| row[:label] }).to eq [ 'Signature Spells', 'Spell Swap' ]
        end

        it "should leave Spells out when it has no list and no row" do
          expect(with_lists('open_slots', []).map { |one| one[:heading] }).to eq [ 'Skills' ]
        end
      end

      it "should list each retrain made as the old feat and its replacement" do
        expect(group('retrains', 'Retrained Feats')[:rows]).to eq [
          { label: 'Animal Accomplice (with Pet)', items: [ { name: 'Reach Spell', kind: 'feat' } ] }
        ]
      end

      it "should put what else the level writes in tables, the values at the top first, then a table for each heading values sit under" do
        expect(tables('feat_choice')).to eq [ { caption: nil, rows: [ { label: 'Hit Points', text: '10' } ] } ]
        expect(tables('nested')).to eq [
          { caption: nil, rows: [ { label: 'Perception', text: 'Expert' }, { label: 'Saves', text: 'fortitude, reflex' },
                                  { label: 'Key Attribute', text: 'Strength' } ] },
          { caption: 'Proficiencies, Weapon Proficiencies, Martial',
            rows: [ { label: 'Rank', text: 'Expert' }, { label: 'Note', text: { 'a' => 'b' }.to_s } ] },
          { caption: 'Proficiencies, Weapon Proficiencies', rows: [ { label: 'Simple', text: 'Expert' } ] }
        ]
      end

      it "should end with a table of what the level's feats give" do
        draft = { 'hit points' => 10, 'grants' => { 'Eyes of Night' => { 'special' => [ 'Darkvision' ] } } }
        found = AdvanceGroups.groups(draft, {}, :rank_after => lambda { |_skill| nil })

        expect(found.first[:tables]).to eq [ { caption: nil, rows: [ { label: 'Hit Points', text: '10' } ] },
                                             { caption: 'From Your Feats', rows: [ { label: 'Eyes of Night', text: 'You gain darkvision.' } ] } ]
      end

      it "should caption an archetype's class DC with the archetype's name" do
        draft = { 'combat_stats' => { 'archetype_class_dcs' => { 'Barbarian Archetype' => { 'prof' => 'trained', 'key_abil' => 'Strength' } } } }
        found = AdvanceGroups.groups(draft, {}, :rank_after => lambda { |_skill| nil })

        expect(found).to eq [
          { heading: 'When You Finish This Level',
            tables: [ { caption: 'Barbarian Archetype Class DC',
                        rows: [ { label: 'Proficiency', text: 'Trained' }, { label: 'Key Attribute', text: 'Strength' } ] } ] }
        ]
      end

      it "should keep an innate spell's name in Spells and the rest of the spellcasting in tables" do
        expect(tables('innate')).to eq [
          { caption: 'Spell Feat', rows: [ { label: 'Spellcasting Attribute Modifier', text: 'Charisma' } ] },
          { caption: 'Innate Top, Innate Spell',
            rows: [ { label: 'Name', text: 'Light' }, { label: 'Spell Rank', text: 'Cantrip' }, { label: 'Tradition', text: 'Arcane, Divine' } ] }
        ]
      end

      it "should put the groups in a fixed order, and nothing a group shows in plain rows as well" do
        expect(headings('feat_choice')).to eq [ 'Feats', 'Choices', 'Class Features', 'When You Finish This Level' ]
        expect(headings('everything_else')).to eq [ 'Attribute Boosts', 'Languages', 'Class Features', 'Archetype', 'Spells' ]
      end

      it "should show nothing for an empty draft" do
        expect(AdvanceGroups.groups({}, {}, :rank_after => lambda { |_skill| nil })).to eq []
      end
    end
  end
end
