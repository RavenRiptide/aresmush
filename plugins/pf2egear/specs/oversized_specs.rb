require "plugin_test_loader"

module AresMUSH
  module Pf2egear

    # A weapon built for a Large creature: what the size does to its price and Bulk, who may use one, and
    # what wielding one does to them.
    describe Oversized do

      def row(price, bulk, extra = {})
        { 'price' => price, 'bulk' => bulk, 'traits' => [] }.merge(extra)
      end

      it "should double the price and Bulk, and raise light and negligible Bulk a step" do
        expect(Oversized.sized(row(200, 2), 'large')).to include('price' => 400, 'bulk' => 4, 'built_for' => 'large')
        expect(Oversized.sized(row(20, 0.1), 'large')).to include('price' => 40, 'bulk' => 1)
        expect(Oversized.sized(row(20, 0), 'large')).to include('bulk' => 0.1)
      end

      it "should leave a magic weapon at its listed price" do
        expect(Oversized.sized(row(16_000, 1, 'traits' => [ 'magical' ]), 'large')).to include('price' => 16_000, 'bulk' => 2)
      end

      it "should give the free one no price" do
        expect(Oversized.sized(row(200, 2), 'large', :free => true)['price']).to eq 0
      end

      it "should leave a weapon alone with no size" do
        expect(Oversized.sized(row(200, 2), nil)).to eq row(200, 2)
      end

      it "should read a size however it's typed, and nothing else" do
        expect(Oversized.size_named(' Large ')).to eq 'large'
        expect(Oversized.size_named('huge')).to be_nil
        expect(Oversized.size_named(nil)).to be_nil
      end

      it "should not size a shield's boss, handwraps, or an item only a feature makes" do
        [ 'shield', 'unarmed_runes', 'made_only' ].each do |key|
          expect(Oversized.comes_in_sizes?(row(50, 0, key => true))).to be(false), key
        end

        expect(Oversized.comes_in_sizes?(row(50, 1))).to be true
      end
    end

    describe "a Giant barbarian's larger weapons", :dbtest => true do

      class LargerWeaponClient
        attr_reader :failures, :said

        def initialize
          @failures = []
          @said = []
        end

        def logged_in?
          true
        end

        def screen_reader
          false
        end

        def emit_failure(message)
          @failures << message.to_s
        end

        %w{emit_success emit emit_ooc}.each { |name| define_method(name) { |message| @said << message.to_s } }
      end

      TITAN_MAULER = 'Titan Mauler'.freeze

      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        @client = LargerWeaponClient.new
        @char = Character.create(:name => "Giant#{rand(1000000)}", :pf2_level => 1, :pf2_money => 10_000,
                                 :pf2_base_info => { 'charclass' => 'Barbarian', 'specialize' => 'Giant', 'specialize_info' => 'Fire' },
                                 :pf2_feats => {}, :pf2_conditions => {}, :pf2_traits => [], :pf2_derived => {},
                                 :pf2_level_tracker => { '1' => { 'feat_choices' => { TITAN_MAULER => [ 'Greataxe' ] } } })
        @combat = Pf2eCombat.create(:character => @char, :weapon_prof => { 'simple' => 'trained', 'martial' => 'trained' })
        @char.update(:combat => @combat)
        @abilities = Pf2e::ABILITIES.map { |name| Pf2eAbilities.create(:character => @char, :name => name, :base_val => 14) }

        allow_any_instance_of(Character).to receive(:is_approved?).and_return(true)
      end

      after(:each) do
        char.weapons.each(&:delete)
        @abilities.each(&:delete)
        @combat.delete
        @char.delete
      end

      def char
        Character[@char.id]
      end

      def weapon
        char.weapons.to_a.first
      end

      def archetype!(feats)
        @char.update(:pf2_level => 6, :pf2_base_info => { 'charclass' => 'Fighter' }, :pf2_feats => { 'charclass' => feats },
                     :pf2_archetypeinfo => { 'archetype1' => 'Barbarian Archetype', 'archetype_specialty1' => 'Giant',
                                             'archetype_specialty_choice1' => 'Fire' })
      end

      def run(handler, text)
        one = handler.new(@client, Command.new(text), char)
        one.on_command
      end

      describe "who may use one" do
        it "should be a Giant barbarian" do
          expect(Oversized.may_use?(char)).to be true

          @char.update(:pf2_base_info => { 'charclass' => 'Barbarian', 'specialize' => 'Fury' })
          expect(Oversized.may_use?(char)).to be false
        end

        it "should be an archetype Giant barbarian only once they have Instinct Ability" do
          archetype!([ 'Barbarian Dedication' ])
          expect(Oversized.may_use?(char)).to be false

          archetype!([ 'Barbarian Dedication', 'Instinct Ability' ])
          expect(Oversized.may_use?(char)).to be true
        end
      end

      describe "the free one" do
        def options
          Pf2e.choice_options(char, TITAN_MAULER, Pf2e.find_choice_block(char, TITAN_MAULER))
        end

        it "should be a choice Giant opens in chargen, and Instinct Ability after it" do
          expect(Pf2e.granted_choice_names(Global.read_config('pf2e_specialty', 'Barbarian', 'Giant')['chargen'])).to eq [ TITAN_MAULER ]
          expect(Global.read_config('pf2e_feats', 'Instinct Ability', 'grants')).to eq('grant_choice_once' => [ TITAN_MAULER ])
        end

        it "should open from Instinct Ability for the Giant instinct alone" do
          archetype!([ 'Barbarian Dedication', 'Instinct Ability' ])
          @char.update(:pf2_level_tracker => {})
          Pf2e.do_feat_grants(char, { 'grant_choice_once' => [ TITAN_MAULER ] }, 'Fighter', nil)
          expect(char.pf2_to_assign.dig('feat choice', TITAN_MAULER)).to eq [ 'open' ]

          @char.update(:pf2_to_assign => {}, :pf2_archetypeinfo => char.pf2_archetypeinfo.merge('archetype_specialty1' => 'Fury'))
          Pf2e.do_feat_grants(char, { 'grant_choice_once' => [ TITAN_MAULER ] }, 'Fighter', nil)
          expect(char.pf2_to_assign.dig('feat choice', TITAN_MAULER)).to be_nil
        end

        it "should offer common weapons worth 9 gp or less that come in sizes" do
          @char.update(:pf2_level_tracker => {})
          catalogue = Global.read_config('pf2e_weapons')

          expect(options).to include('Greataxe', 'Dagger', 'Longbow')
          expect(options).not_to include('Shield Boss', 'Composite Longbow')
          expect(options.select { |name| catalogue[name]['price'] > 900 }).to eq []
          expect(options.reject { |name| Pf2e::ItemAccess.common?(catalogue[name]) }).to eq []
        end

        it "should be made once, bound to Titan Mauler, with no value" do
          expect(Pf2e::BoundItems.settle!(char)).to eq [ 'Large Greataxe' ]
          expect(Pf2e::BoundItems.settle!(char)).to eq []

          expect(weapon.name).to eq 'Greataxe'
          expect(weapon.built_for).to eq 'large'
          expect(weapon.bulk).to eq 4
          expect(weapon.price).to eq 0
          expect(weapon.level).to eq 0
          expect(Pf2e::BoundItems.usable?(char, weapon)).to be true
        end

        it "should not come back at a later level" do
          @char.update(:pf2_level => 2)

          expect(Pf2e::BoundItems.settle!(char)).to eq []
        end

        it "should give no proficiency with the weapon chosen" do
          expect(Pf2e.chosen_weapons(char)).to eq []
        end

        it "should sell only once runes add to its price" do
          Pf2e::BoundItems.settle!(char)
          run(PF2SellCmd, 'sell weapons=0')

          expect(@client.failures.last).to include 'Titan Mauler'
          expect(char.weapons.size).to eq 1

          weapon.update(:price => 3500)
          run(PF2SellCmd, 'sell weapons=0')

          expect(char.weapons.size).to eq 0
          expect(char.pf2_money).to eq 11_750
        end
      end

      describe "buying one" do
        it "should cost twice the price and have twice the Bulk" do
          run(PF2BuyCmd, 'buy weapons=Greataxe/large')

          expect(@client.failures).to eq []
          expect(weapon.built_for).to eq 'large'
          expect(weapon.bulk).to eq 4
          expect(char.pf2_money).to eq 9_600
          expect(@client.said.first).to include 'Large Greataxe'
        end

        it "should refuse anyone else" do
          @char.update(:pf2_base_info => { 'charclass' => 'Fighter' })
          run(PF2BuyCmd, 'buy weapons=Greataxe/large')

          expect(@client.failures.first).to include 'Giant instinct'
          expect(char.weapons.size).to eq 0
        end

        it "should refuse a weapon that has no larger size" do
          run(PF2BuyCmd, 'buy weapons=Shield Boss/large')

          expect(char.weapons.size).to eq 0
          expect(@client.failures.size).to eq 1
        end
      end

      describe "buying one made of a precious material" do
        before(:each) { @char.update(:pf2_level => 2) }

        it "should work its price out from its Large Bulk" do
          run(PF2BuyMaterialCmd, 'buy/material weapons=Greataxe/cold iron/low/large')

          expect(@client.failures).to eq []
          expect(weapon.built_for).to eq 'large'
          expect(weapon.bulk).to eq 4
          expect(weapon.material).to eq('name' => 'Cold Iron', 'grade' => 'low')
          expect(char.pf2_money).to eq 4_400
          expect(@client.said.first).to include 'Large Greataxe (cold iron, low grade)'
        end

        it "should leave a normal one as it was" do
          run(PF2BuyMaterialCmd, 'buy/material weapons=Greataxe/cold iron/low')

          expect(weapon.built_for).to be_nil
          expect(weapon.bulk).to eq 2
          expect(char.pf2_money).to eq 5_200
        end

        it "should refuse anyone else, and anything after the grade that isn't a size" do
          run(PF2BuyMaterialCmd, 'buy/material weapons=Greataxe/cold iron/low/huge')
          @char.update(:pf2_base_info => { 'charclass' => 'Fighter' })
          run(PF2BuyMaterialCmd, 'buy/material weapons=Greataxe/cold iron/low/large')

          expect(@client.failures.size).to eq 2
          expect(@client.failures.last).to include 'Giant instinct'
          expect(char.weapons.size).to eq 0
          expect(char.pf2_money).to eq 10_000
        end
      end

      describe "wielding one" do
        before(:each) { Pf2e::BoundItems.settle!(char) }

        def clumsy
          Pf2e.held_conditions(char)['Clumsy']
        end

        it "should make them clumsy 1 while it's equipped" do
          expect(clumsy).to be_nil

          run(PF2GearEquipCmd, 'equip weapons=0')
          expect(clumsy).to include('value' => 1, 'granted_by' => 'Large Greataxe', 'derived' => true)

          weapon.update(:equipped => false)
          expect(clumsy).to be_nil
        end

        it "should keep a worse clumsy as it is" do
          weapon.update(:equipped => true)
          @char.update(:pf2_conditions => { 'Clumsy' => { 'value' => 2 } })

          expect(clumsy['value']).to eq 2
        end

        it "should keep its penalty out of reach of anything that ignores the clumsy condition" do
          weapon.update(:equipped => true)
          slugs = Pf2e::Effects.conditions(char).flat_map { |source| source['rules'].map { |rule| rule['slug'] } }

          expect(slugs).to include('clumsy', 'larger-weapon')
        end

        it "should be refused to anyone else" do
          @char.update(:pf2_base_info => { 'charclass' => 'Fighter' })
          run(PF2GearEquipCmd, 'equip weapons=0')

          expect(@client.failures.first).to include 'Giant instinct'
          expect(weapon.equipped).to be_falsey
        end

        it "should tell the rules the weapon is oversized" do
          strike = Pf2eCombat.attack_descriptor(char, weapon)
          expect(Pf2eCombat.attack_options(strike, char)).to include 'item:oversized'

          weapon.update(:built_for => nil)
          strike = Pf2eCombat.attack_descriptor(char, weapon)
          expect(Pf2eCombat.attack_options(strike, char)).not_to include 'item:oversized'
        end
      end
    end
  end
end
