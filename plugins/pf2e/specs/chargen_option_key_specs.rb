require "plugin_test_loader"

module AresMUSH
  module Pf2e

    # Which card an option of a choice opens, from the game's own catalogue: the feat, spell, item, action or
    # minion the option hands over, and never one that only shares its name.
    describe "ChargenOptions.option_key" do

      before(:all) do
        @catalogue = {}

        Dir.glob("game/config/pf2*.yml").sort.each do |file|
          (YAML.load_file(file) || {}).each do |section, table|
            held = @catalogue[section]
            @catalogue[section] = held.is_a?(Hash) && table.is_a?(Hash) ? held.merge(table) : table
          end
        end

        Lookup.clear!
      end

      after(:all) { Lookup.clear! }

      before(:each) do
        allow(Global).to receive(:read_config) do |section, *keys|
          keys.reduce(@catalogue[section]) { |table, key| table.is_a?(Hash) ? table[key] : nil }
        end
      end

      def key(block, option)
        ChargenOptions.option_key(block, option)
      end

      def feat_block(name)
        @catalogue['pf2e_feats'][name]['feat_choice']
      end

      # Every choice block with named options, on a feat, class, or specialty, each step of a chained one included.
      def named_blocks(found, trail = [])
        return [] unless found.is_a?(Hash)

        here = found['options'].is_a?(Hash) && (found.key?('summary') || trail.last == 'feat_choice') ? [ [ trail, found ] ] : []

        here + found.flat_map { |name, inner| named_blocks(inner, trail + [ name ]) }
      end

      it "should open the feat an option from a list of feats is" do
        expect(key(feat_block('Basic Fury'), 'Acute Scent')).to eq 'feat:Acute Scent'
      end

      it "should open the spell an option from a list of spells is" do
        expect(key({ 'from_spells' => { 'base_level' => 0 } }, 'Shield')).to eq 'spell:Shield'

        %w(subclass_spell deity_cleric_spells secondary_gift_spells devotion_spells).each do |source|
          expect(key({ 'from' => source }, 'Lay on Hands')).to eq 'spell:Lay on Hands'
        end
      end

      it "should open the item a formula or a weapon is" do
        formula, = @catalogue['pf2e_consumables'].find { |_name, info| Array(info['traits']).include?('alchemical') }

        expect(key({ 'from_formulas' => { 'traits' => [ 'alchemical' ] } }, formula)).to eq "item:#{formula}"
        expect(key({ 'from_weapons' => { 'category' => 'advanced' } }, 'Longsword')).to eq 'item:Longsword'
      end

      it "should open an animal companion's type and its specialization" do
        expect(key({ 'from' => 'companion_types' }, 'Bear')).to eq 'minion:Bear'
        expect(key({ 'from' => 'companion_specializations' }, 'Ambusher')).to eq 'minion:Ambusher'
      end

      it "should open the advanced companion a named option makes an animal companion" do
        [ 'Incredible Companion (Druid)', 'Incredible Companion (Ranger)', 'Imposing Destrier' ].each do |feat|
          expect(key(feat_block(feat), 'Nimble')).to eq 'minion:Nimble Animal Companion'
          expect(key(feat_block(feat), 'Savage')).to eq 'minion:Savage Animal Companion'
        end
      end

      it "should open the one card of a companion type that comes in sizes" do
        [ 'Horse (Medium)', 'Horse (Large)' ].each { |label| expect(key({ 'from' => 'companion_types' }, label)).to eq 'minion:Horse' }
        expect(key({ 'from' => 'companion_types' }, 'Bassin Riding Dog (Medium)')).to eq 'minion:Bassin Riding Dog'
      end

      it "should open the spell or feat a named option grants" do
        expect(key(feat_block('Celestial Magic'), 'Everlight')).to eq 'spell:Everlight'
        expect(key(feat_block('Fiendish Magic'), 'Invisibility')).to eq 'spell:Invisibility'
        expect(key(feat_block('Extraplanar Supplication'), 'Bane')).to eq 'spell:Bane'
        expect(key(feat_block('Beast Trainer'), 'Train Animal')).to eq 'feat:Train Animal'
      end

      it "should open the action a named option is, when the option gives nothing else" do
        expect(key(feat_block("Champion's Reaction"), 'Retributive Strike')).to eq 'action:Retributive Strike'
      end

      it "should have no card for an option that only shares a card's name" do
        expect(key(feat_block('Armor Proficiency'), 'Light')).to be_nil
        expect(key(feat_block('War Conditioning'), 'Climb')).to be_nil
        expect(key(feat_block('Ciith Armaments'), 'Fangs')).to be_nil
      end

      it "should have no card for an option the game has none for" do
        expect(key(feat_block('Bestial Manifestation'), 'Claw')).to be_nil
        expect(key(feat_block('Second Blessing'), 'Blessed Armament')).to be_nil
        expect(key({ 'from_skills' => { 'min_prof' => 'trained' } }, 'Stealth')).to be_nil
        expect(key({ 'from' => 'deity_domains' }, 'Healing')).to be_nil
      end

      it "should have no card for an earlier step's pick that the current step's list has no card for" do
        cantrip = feat_block('Adapted Cantrip')['then_choose']

        expect(key(cantrip, 'Occult')).to be_nil
        expect(key(cantrip, 'Shield')).to eq 'spell:Shield'
      end

      it "should open a card for every key a named option has" do
        blocks = %w(pf2e_feats pf2e_class pf2e_specialty pf2e_archetype_specialty).flat_map { |section| named_blocks(@catalogue[section]) }
        keys = blocks.flat_map { |_trail, block| block['options'].keys.map { |option| key(block, option) } }.compact

        expect(keys).to include('spell:Augury', "spell:Patron's Puppet", 'action:Liberating Step', 'feat:Pet')
        expect(keys.select { |one| Lookup.card_for_key(one)[:missing] }).to eq []
      end
    end
  end
end
