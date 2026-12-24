require "plugin_test_loader"

module AresMUSH
  module Pf2e

    # The Pathfinder Compendium's minion cards, from the game's own animal companion and familiar catalogues: every
    # type, stage, specialization, specific familiar and familiar ability has a card, and each card has its parts.
    describe Lookup::MinionCard do

      before(:each) do
        @catalogue = {}
        %w{pf2e_animal_companions pf2e_specific_familiars pf2e_familiar_abilities pf2e_conditions pf2e_actions}.each do |file|
          @catalogue.merge!(YAML.load_file("game/config/#{file}.yml"))
        end
        # Only the feats that open a familiar ability pool: the whole feat catalogue would slow every card down.
        @catalogue['pf2e_feats'] = YAML.load_file("game/config/pf2e_feat_class.yml")['pf2e_feats'].select { |_name, info| info['familiar_pool'] }
        allow(Global).to receive(:read_config) do |section, key = nil|
          table = @catalogue[section]
          key.nil? ? table : (table || {})[key]
        end
        Lookup.clear!
      end

      after(:each) { Lookup.clear! }

      def minion(name)
        Lookup.card('minion', name)
      end

      def stat(found, label)
        (found[:stats].find { |one| one.first == label } || []).last
      end

      it "should have a card for every type, stage and specialization" do
        held = @catalogue['pf2e_animal_companions']
        names = Lookup::MinionCard.entries.keys

        expect(names).to include(*held['types'].keys, *held['specializations'].keys)
        expect(names).to include('Young Animal Companion', 'Mature Animal Companion', 'Nimble Animal Companion',
                                 'Savage Animal Companion', 'Specialized Animal Companion')
        expect(names.size).to eq held['types'].size + held['stages'].size + held['specializations'].size +
                                 @catalogue['pf2e_specific_familiars'].size + @catalogue['pf2e_familiar_abilities'].size
      end

      it "should have a card for every specific familiar and familiar ability, each in its category" do
        rows = Lookup.index['rows'].select { |row| row[0] == 'minion' }
        tags = ->(name) { rows.find { |row| row[1] == name }[6] }

        expect(rows.map { |row| row[1] }).to include(*@catalogue['pf2e_specific_familiars'].keys, *@catalogue['pf2e_familiar_abilities'].keys)
        expect(tags.call('Homunculus')).to eq [ 'specific familiar' ]
        expect(tags.call('Flier')).to eq [ 'familiar ability' ]
        expect(tags.call('Share Senses')).to eq [ 'master ability' ]
        expect(tags.call('Familiar of Balanced Luck')).to eq [ 'patron familiar ability' ]
        expect(tags.call('Poison Reservoir')).to eq [ 'familiar ability' ]
        expect(rows.find { |row| row[1] == 'Spellslime' }[5]).to eq [ 'ooze', 'minion' ]
      end

      it "should put every prerequisite the abilities have into words" do
        unworded = @catalogue['pf2e_familiar_abilities'].values.flat_map { |info| (info['prereq'] || {}).to_a }
                                                       .reject { |kind, wanted| Lookup::FamiliarCard.prerequisite(kind, wanted) }

        expect(unworded).to eq []
      end

      it "should show a specific familiar's abilities, linked, and its specials named for it" do
        found = minion('Homunculus')

        expect(found).to include(:label => 'Specific Familiar', :traits => [ 'Construct', 'Minion' ])
        expect(stat(found, 'Required Number of Abilities')).to eq '6'
        expect(stat(found, 'Granted Abilities')).to include('data-pf2-key="minion:Poison Reservoir"', 'one of ')
        expect(found[:body]).to include '<p><strong>Blood Link</strong> The homunculus shares a telepathic link'
        expect(found[:body]).to include 'data-pf2-key="condition:Dying">dying</a>, the homunculus acts on its next turn'
        expect(found[:body]).to include '<strong>Porter</strong> The homunculus has the item delivery or valet ability'
        expect(stat(minion('Spellslime'), 'Prerequisites')).to eq 'able to cast 1st-rank spells from spell slots'
      end

      it "should leave no choice to fill in on any specific familiar's card" do
        left = @catalogue['pf2e_specific_familiars'].keys.select { |name| minion(name)[:body].include?('%{') }

        expect(left).to eq []
      end

      it "should show an ability's kind, prerequisites, patron, frequency and actions" do
        reservoir = minion('Poison Reservoir')
        focus = minion('Familiar Focus')

        expect(reservoir[:label]).to eq 'Familiar Ability'
        expect(stat(reservoir, 'Prerequisites')).to include 'a specific familiar: <a class="pf2-card-link" href="/pf2/compendium/minion/Homunculus"'
        expect(focus).to include(:label => 'Master Ability', :actions => Lookup::Text.icon('2'))
        expect(stat(focus, 'Frequency')).to eq 'once per day'
        expect(stat(minion('Share Senses'), 'Frequency')).to eq 'once every 10 minutes'
        expect(stat(minion('Kinspeech'), 'Prerequisites')).to include 'level 6', 'a familiar with the animal trait'
        expect(minion('Familiar of Balanced Luck')).to include(:label => 'Patron Familiar Ability')
        expect(stat(minion('Familiar of Balanced Luck'), 'Patron')).to eq 'Fate'
      end

      it "should give a leshy ability Leshy Familiar Secrets as its prerequisite, not as a line of its text" do
        tendrils = minion('Grasping Tendrils')
        burst = minion('Verdant Burst')

        expect(stat(tendrils, 'Prerequisites')).to include 'data-pf2-key="feat:Leshy Familiar Secrets">Leshy Familiar Secrets</a>'
        expect(stat(burst, 'Prerequisites')).to end_with '; able to cast 2nd-rank spells from spell slots'
        expect(tendrils[:body]).to start_with '<p>Your familiar can extend vines'
      end

      it "should keep prerequisites out of every ability's text" do
        written = @catalogue['pf2e_familiar_abilities'].select { |_name, info| info['shortdesc'].to_s =~ /\APrerequisites?\b/ }

        expect(written.keys).to eq []
      end

      it "should leave out the line naming one of Foundry's effects" do
        expect(minion('Familiar of Keen Senses')[:body]).not_to include 'Effect:'
        expect(minion('Familiar of Keen Senses')[:body]).to end_with 'as a free action.</p>'
      end

      it "should give every type's card its template and advanced maneuver" do
        bad = Lookup::MinionCard.entries.select { |_name, details| details['_part'] == Lookup::MinionCard::TYPE }.reject do |name, details|
          found = Lookup::MinionCard.card(name, details)
          labels = found[:stats].map(&:first)

          ([ 'Size', 'Melee', 'Str', 'Hit Points', 'Skill', 'Speed', 'Support Benefit', 'Advanced Maneuver' ] - labels).empty? &&
            found[:body].include?("<strong>#{CGI.escapeHTML(details['maneuver']['name'])}</strong>")
        end

        expect(bad.keys).to eq []
      end

      it "should give every stage, specialization and familiar ability its text" do
        empty = Lookup::MinionCard.entries.reject { |_name, details| details['_part'] == Lookup::MinionCard::TYPE }
                                          .select { |name, details| Lookup::MinionCard.card(name, details)[:body].empty? }

        expect(empty.keys).to eq []
      end
    end
  end
end
