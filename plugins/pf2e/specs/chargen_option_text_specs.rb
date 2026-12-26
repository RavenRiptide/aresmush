require "plugin_test_loader"

module AresMUSH
  module Pf2e

    # What an option without a card says it offers, from the game's own catalogue.
    describe "ChargenOptions option text" do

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
        allow(Pf2e).to receive(:skill_reopens?).and_return(false)
        allow(Pf2e).to receive(:choice_labels_for).and_return([])
      end

      def feat_block(name)
        @catalogue['pf2e_feats'][name]['feat_choice']
      end

      def text(choice, option, block: feat_block(choice), charclass: 'Fighter')
        OptionText.of(double(:pf2_base_info => { 'charclass' => charclass }), choice, block, option)
      end

      it "should describe a domain, with each of its spells under its own label" do
        spells = [ { :label => "Initial domain spell", :value => "Fire Ray" }, { :label => "Advanced domain spell", :value => "Flame Barrier" } ]

        [ 'Domain Initiate', "Deity's Domain", 'Advanced Domain', 'Domain Acumen' ].each do |feat|
          expect(text(feat, 'Fire')).to eq "You control flame."
          expect(OptionText.facts(feat_block(feat), 'Fire')).to eq spells
        end

        expect(OptionText.facts(feat_block('Canny Acumen'), 'Will')).to eq []
      end

      it "should say what a lesson teaches" do
        expect(text('Basic Lesson', 'Lesson of Life')).to eq "You learn the Life Boost hex, and your familiar learns Spirit Link."
        expect(text('Major Lesson', 'Lesson of the Elements (Air Bubble)')).to eq "You learn the Elemental Betrayal hex, and your familiar learns Air Bubble."
      end

      it "should give a bloodline's blood magic" do
        expect(text('Crossblooded Evolution', 'Angelic', :charclass => 'Sorcerer')).to eq(
          "Divine Aura: You project a warming aura that protects you or one target, granting a +1 status bonus to saving throws for 1 round."
        )
      end

      it "should say what a bloodline's own choice changes" do
        step = feat_block('Crossblooded Evolution')['then_choose']

        allow(Pf2e).to receive(:choice_labels_for).and_return([ 'Elemental' ])
        expect(text('Crossblooded Evolution', 'Metal', :block => step, :charclass => 'Sorcerer')).to eq(
          "Blood magic damage type: piercing. Gift spells Greater Crossblooded Evolution can add: Electric Arc, Thunderstrike, Lightning Bolt, and Chain Lightning."
        )

        allow(Pf2e).to receive(:choice_labels_for).and_return([ 'Draconic' ])
        expect(text('Crossblooded Evolution', 'Umbral', :block => step, :charclass => 'Sorcerer')).to eq(
          "Gift spells Greater Crossblooded Evolution can add: Reaper's Lantern, Shadow Blast, and Disappearance."
        )
      end

      it "should name the feat or spell another order or muse gives" do
        expect(text('Order Explorer', 'Storm', :charclass => 'Druid')).to eq "You gain Storm Born."
        expect(text('Multifarious Muse', 'Enigma', :charclass => 'Bard')).to eq "You gain Bardic Lore."
        expect(text('Order Magic', 'Storm', :charclass => 'Druid')).to eq "You learn the Tempest Surge order spell."
      end

      it "should list what an ancestry, a weapon group, and a deity open" do
        expect(text('Adopted Ancestry', 'Khazad')).to start_with "Ancestry feats you can select: Khazadi Doughtiness, "
        expect(text('Advanced Weapon Training', 'Axe')).to eq "Advanced weapons in this group: Khazadi War Axe and Oruch Necksplitter."

        allow(Pf2e).to receive(:deity_cleric_spells).with('Althea').and_return([ 'Sleep', 'Fly' ])
        expect(text('Divine Access', 'Althea', :block => { 'from' => 'mystery_deities' })).to eq "Cleric spells: Fly and Sleep."
      end

      it "should use the feat's own entry for the option" do
        expect(text('Bestial Manifestation', 'Claw')).to eq "1d4 slashing (agile, finesse, unarmed, versatile piercing)."
        expect(text('Bestial Manifestation', 'Tail')).to eq "1d4 bludgeoning (agile, finesse, unarmed)."
        expect(text('Ciith Armaments', 'Claws')).to eq "Your claw attack's damage die increases to 1d6 and it gains the versatile piercing trait."
        expect(text("Witch's Armaments", 'Iron Teeth')).to end_with "deals 1d8 piercing damage and is in the brawling group."
        expect(text('Mercy', 'Mercy of Grace')).to eq "Conditions you can counteract: clumsy, grabbed, paralyzed."
        expect(text('Improved Invigorating Elixir', 'Mental Invigoration')).to eq(
          "Conditions the elixir can counteract: confused, controlled, fleeing, frightened, paralyzed, slowed."
        )
      end

      it "should use the feat's sentence about a skill it lists" do
        expect(text('Consult the Spirits', 'Religion')).to start_with "Religion reveals the presence of angelic, demonic, or other spirits"
        expect(text('Consult the Spirits', 'Nature')).to end_with "the location of nearby water or plant life."
      end

      it "should say what an option's grants give" do
        expect(text('Canny Acumen', 'Will')).to eq "You become an expert in Will saves, then a master at 17th level."
        expect(text('Canny Acumen', 'Perception')).to eq "You become an expert in Perception, then a master at 17th level."
        expect(text("Perfection's Path", 'Reflex')).to eq "You become a master in Reflex saves."
        expect(text('Nephilim Lore', 'Diplomacy')).to eq "You become trained in Diplomacy."
        expect(text('War Conditioning', 'Climb')).to eq "You gain a climb Speed of 20 feet."
        expect(text('Bone Magic', 'Occult')).to eq "You gain an occult cantrip of your choice as an innate spell, cast with Charisma."
        expect(text('Cautious Curiosity', 'Arcane')).to eq(
          "You gain Disguise Magic and Silence as 2nd-rank arcane innate spells, cast with Charisma."
        )

        qi = @catalogue['pf2e_class']['Monk']['feat_choice']['Qi Tradition']
        expect(text('Qi Tradition', 'Divine', :block => qi)).to eq "You cast your qi spells as divine spells, using Wisdom."
      end

      it "should say a skill the character is already trained in becomes another" do
        allow(Pf2e).to receive(:skill_reopens?).with(anything, 'Nature').and_return(true)

        expect(text('Ciith Lore', 'Nature')).to eq "You're already trained in Nature, so you become trained in another skill of your choice."
        expect(text('Ciith Lore', 'Occultism')).to eq "You become trained in Occultism."
      end

      it "should give the damage type a resistance is to, as its feat's rules have it" do
        expect(text('Nephilim Resistance', 'Fire')).to eq "You gain resistance 5 to fire."
      end

      it "should say everything a heritage Sil Atavism lends gives" do
        expect(text('Sil Atavism', 'Cavern')).to eq "You gain darkvision."
        expect(text('Sil Atavism', 'Seer')).to include "Detect Magic as an arcane innate cantrip", "Identify Magic", "Decipher Writing"
        expect(text('Sil Atavism', 'Arctic')).to include "half your level (minimum 1)", "one step less extreme"
        expect(text('Sil Atavism', 'Whisper')).to eq @catalogue['pf2e_heritage']['Whisper']['reminder']
        expect(text('Sil Atavism', 'Woodland')).to eq @catalogue['pf2e_heritage']['Woodland']['reminder']
      end

      it "should describe the blessings wherever they're offered" do
        [ 'Blessed Armament', 'Blessed Shield', 'Blessed Swiftness' ].each do |blessing|
          said = [ 'Second Blessing', 'Devout Blessing' ].map { |feat| text(feat, blessing) }

          expect(said.uniq).to eq [ @catalogue['pf2e_option_text'][blessing] ]
          expect(said.first).to be_present
        end
      end

      it "should say nothing for an option whose name is enough" do
        [ [ 'Assurance', 'Stealth' ], [ 'Automatic Knowledge', 'Arcana' ], [ 'Additional Lore', 'Farming Lore' ],
          [ 'Specialty Crafting', 'Alchemy' ], [ 'Terrain Stalker', 'Rubble' ], [ 'Adapted Cantrip', 'Occult' ] ].each do |feat, option|
          expect(text(feat, option)).to be_nil
        end
      end

      it "should leave no named option of a feat without a card or text, apart from the ones whose names are enough" do
        plain = [ 'Armor Proficiency', 'Specialty Crafting', 'Terrain Expertise', 'Terrain Stalker', 'Virtuosic Performer' ]
        bare = @catalogue['pf2e_feats'].flat_map do |feat, details|
          block = details['feat_choice']
          next [] if plain.include?(feat) || !block.is_a?(Hash) || !block['options'].is_a?(Hash)

          block['options'].keys.reject { |option| ChargenOptions.option_key(block, option) || text(feat, option) }.map { |option| "#{feat}: #{option}" }
        end

        expect(bare).to eq []
      end

      it "should give a row its card or its text" do
        char = double(:pf2_base_info => { 'charclass' => 'Fighter' })
        allow(Pf2e).to receive(:choice_options).and_return([ 'Claw', 'Nimble' ])
        allow(Pf2e).to receive(:validate_feat_choice).and_return([ 'Bestial Manifestation', feat_block('Bestial Manifestation') ])

        claw, nimble = ChargenOptions.choice_rows(char, 'Bestial Manifestation', '')

        expect(claw).to include(:key => nil, :text => "1d4 slashing (agile, finesse, unarmed, versatile piercing).")
        expect(nimble).to include(:text => nil)
      end

      it "should introduce every choice with an article, unless it lists its options or counts them" do
        summaries = lambda do |found|
          next [] unless found.is_a?(Hash)

          choice = (found.keys & %w(options from auto from_feats from_skills from_spells from_weapons from_formulas from_lores from_weapon_groups)).any?
          (choice && found['summary'].is_a?(String) ? [ found['summary'] ] : []) + found.values.flat_map(&summaries)
        end
        said = %w(pf2e_feats pf2e_class pf2e_specialty).flat_map { |section| summaries.call(@catalogue[section]) }.uniq.map { |one| Pf2e.with_article(one) }

        expect(said).to include('a 1st- or 2nd-level barbarian feat', 'an 8th-rank qi spell', 'another bloodline', 'two 2nd-rank divine innate spells')
        expect(said.reject { |one| one.match?(/\A(an?|the|your|one|two|another) /) }.sort).to eq(
          [ 'Animal Empathy or Plant Empathy', 'Diplomacy or Intimidation', 'Fortitude, Reflex, Will, or Perception', 'Nature or Occultism',
            'Nimble or Savage for your animal companion', "Patron's Puppet or Phase Familiar", 'Pet or Train Animal' ]
        )
        expect(said.grep(/\Aan? .*\bspells\z|key ability/)).to eq []
      end

      it "should never call the player's character \"your character\", since the game's rules text says \"you\"" do
        said = YAML.load_file("plugins/pf2e/locales/locale_en.yml")['en']['pf2e'].select { |key, _| key.start_with?('option_text_') }.values
        said << @catalogue['pf2e_option_text'].values
        said << @catalogue['pf2e_heritage'].values.map { |info| (info || {})['reminder'] }

        expect(said.flatten.map(&:to_s).grep(/your character/i)).to eq []
      end
    end
  end
end
