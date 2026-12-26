require "plugin_test_loader"

module AresMUSH
  module Pf2e

    # What a champion's Blessed Shield and Blessed Swiftness do. A blessing is chosen with the class feature, which
    # the sheet records as "Blessing of the Devoted (Blessed Shield)", or with a feat (Second Blessing, Devout
    # Blessing), which the level tracker records.
    describe "a champion's blessings", :dbtest => true do

      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        @made = []
        @char = person('Aria', 'Champion')
        @ally = person('Ally', 'Fighter')
      end

      after(:each) do
        @made.reverse.each { |one| one&.delete }
      end

      def person(name, charclass)
        char = Character.create(:name => "#{name}#{rand(1000000)}")
        combat = Pf2eCombat.create(:character => char, :armor_prof => { 'unarmored' => 'trained' },
                                   :saves => { 'Fortitude' => 'trained', 'Reflex' => 'trained', 'Will' => 'trained' })
        hp = Pf2eHP.create(:character => char, :ancestry_hp => 8, :charclass_hp => 10)
        char.update(:combat => combat, :hp => hp, :pf2_level => 3, :pf2_conditions => {}, :pf2_traits => [],
                    :pf2_derived => {}, :pf2_feats => {}, :pf2_base_info => { 'charclass' => charclass },
                    :pf2_movement => { 'base_speed' => 25 },
                    :pf2_features => { 'charclass_features' => [], 'archetype_features' => [] })
        abilities = Pf2e::ABILITIES.map { |one| Pf2eAbilities.create(:character => char, :name => one, :base_val => 10) }
        @made.concat([ char, combat, hp ] + abilities)
        char
      end

      def reread(char)
        Character[char.id]
      end

      def champion
        reread(@char)
      end

      def by_class(*blessings, level: 3)
        @char.update(:pf2_level => level,
                     :pf2_features => { 'charclass_features' => [ "Champion's Aura" ] + blessings.map { |one| "Blessing of the Devoted (#{one})" },
                                        'archetype_features' => [] })
      end

      def by_feat(feat, blessing, level: 8)
        @char.update(:pf2_level => level, :pf2_feats => { 'charclass' => [ feat ] },
                     :pf2_level_tracker => { level.to_s => { 'feat_choices' => { feat => [ blessing ] } } })
      end

      describe "however it was chosen" do
        it "should be found from the class feature, Second Blessing, and Devout Blessing" do
          by_class('Blessed Shield')
          expect(Effects.chosen_options(champion)).to eq [ 'Blessed Shield' ]

          @char.update(:pf2_features => {})
          by_feat('Second Blessing', 'Blessed Swiftness')
          expect(Effects.chosen_options(champion)).to eq [ 'Blessed Swiftness' ]

          by_feat('Devout Blessing', 'Blessed Shield')
          expect(Effects.chosen_options(champion)).to eq [ 'Blessed Shield' ]
        end

        it "should be a fact a predicate can ask for" do
          by_class('Blessed Armament')

          expect(Effects.character_facts(champion)).to include('feature:blessed-armament')
        end

        it "should not count an option that isn't a feature of its own" do
          by_feat('Assurance', 'Athletics')

          expect(Effects.chosen_options(champion)).to eq []
        end
      end

      describe "Blessed Shield" do
        def shield(name = 'Steel Shield', equipped: true, grade: 0)
          held = Pf2egear.create_item(@char, 'shields', name, 1, Global.read_config('pf2e_shields', name))
          held.update(:equipped => equipped, :runes => { 'fundamental' => { 'reinforcing' => grade } })
          @made << held
          PF2Shield[held.id]
        end

        def figures(item)
          [ Pf2egear::ShieldRunes.hardness(item), Pf2egear::ShieldRunes.max_hp(item), Pf2egear::ShieldRunes.name(item) ]
        end

        it "should give the equipped shield the rune of the champion's level" do
          held = shield
          by_class('Blessed Shield')

          found = { 3 => 'Minor', 6 => 'Minor', 7 => 'Lesser', 10 => 'Moderate', 13 => 'Greater', 16 => 'Major', 19 => 'Supreme' }
          found.each_pair do |level, grade|
            @char.update(:pf2_level => level)

            expect(Pf2egear::ShieldRunes.name(PF2Shield[held.id])).to eq "#{grade} Reinforcing (Blessed Shield)"
          end
        end

        it "should raise its Hardness and Hit Points as the rune does" do
          by_class('Blessed Shield')

          expect(figures(shield)).to eq [ 8, 64, 'Minor Reinforcing (Blessed Shield)' ]
        end

        it "should leave a shield that isn't equipped alone, and someone without the blessing's" do
          by_class('Blessed Shield')
          expect(figures(shield(:equipped => false))).to eq [ 5, 20, nil ]

          by_class('Blessed Swiftness')
          expect(figures(shield)).to eq [ 5, 20, nil ]
        end

        it "should replace a lower rune" do
          by_class('Blessed Shield', :level => 10)

          expect(figures(shield(:grade => 1))).to eq [ 8, 84, 'Moderate Reinforcing (Blessed Shield)' ]
        end

        it "should keep a rune of its level or higher, with 1 more Hardness" do
          by_class('Blessed Shield')

          expect(figures(shield(:grade => 1))).to eq [ 9, 64, 'Minor Reinforcing; +1 Hardness (Blessed Shield)' ]
          expect(figures(shield(:grade => 2))).to eq [ 9, 72, 'Lesser Reinforcing; +1 Hardness (Blessed Shield)' ]
        end

        it "should give a sturdy shield of the rune's level 1 more Hardness, and a lesser one the rune" do
          by_class('Blessed Shield', :level => 7)

          expect(figures(shield('Sturdy Shield (Lesser)'))).to eq [ 11, 80, '+1 Hardness (Blessed Shield)' ]
          expect(figures(shield('Sturdy Shield (Minor)'))).to eq [ 10, 80, 'Lesser Reinforcing (Blessed Shield)' ]
        end

        it "should show 0 Hit Points when a shield damaged past its own is unequipped, and the rest when it's equipped again" do
          by_class('Blessed Shield')
          held = shield
          held.update(:damage => 24)

          expect(Pf2egear.shield_hp(PF2Shield[held.id])).to eq({ current: 40, max: 64, broken: false })

          held.update(:equipped => false)
          expect(Pf2egear.shield_hp(PF2Shield[held.id])).to eq({ current: 0, max: 20, broken: true })
        end

        it "should count for the encounter's copy, by its bearer's state there" do
          by_class('Blessed Shield')
          encounter = PF2Encounter.create(:round => 1, :is_active => true)
          @made << encounter
          held = shield
          state = CombatantStates.fresh(encounter, champion)
          @made << state
          copy = state.shields.to_a.find { |one| one.copied_from.to_s == held.id.to_s }

          expect(figures(copy)).to eq [ 8, 64, 'Minor Reinforcing (Blessed Shield)' ]
        end
      end

      describe "Blessed Swiftness" do
        def speed
          Movement.for(champion)
        end

        it "should add 5 feet to Speed on the sheet and in its breakdown" do
          by_class('Blessed Swiftness')

          expect(Movement.speed_text(speed)).to eq '30-ft (25-ft from ancestry, +5 ft from Blessed Swiftness)'
          expect(Stat.total(champion, 'speed')).to eq 30
        end

        it "should add it for the archetype's Devout Blessing too" do
          by_feat('Devout Blessing', 'Blessed Swiftness')

          expect(speed['land']).to eq 30
        end

        it "should not raise the champion's own Speed while they're mounted" do
          by_class('Blessed Swiftness')
          ActiveEffects.apply(champion, Companion::Riding::EFFECT)

          expect(speed['land']).to eq 25
        end

        it "should give an ally in the aura +2 against a reaction to their movement, once it's switched on" do
          by_class('Blessed Swiftness')
          Auras.enter(champion, reread(@ally), 'champions-aura', 'ally')
          Auras.enter(champion, champion, 'champions-aura', 'ally')

          expect(ActiveEffects.on(reread(@ally)).map(&:name)).to eq [ 'Effect: Blessed Swiftness' ]
          expect(ActiveEffects.on(champion).map(&:name)).to eq []

          before = [ 'Fortitude', 'Reflex', 'Will' ].map { |save| Stat.total(reread(@ally), 'save', save) }
          ac = Stat.total(reread(@ally), 'ac')
          RollOptions.set(reread(@ally), RollOptions.find(reread(@ally), 'blessed-swiftness')['option'], true)

          expect([ 'Fortitude', 'Reflex', 'Will' ].map { |save| Stat.total(reread(@ally), 'save', save) }).to eq before.map { |one| one + 2 }
          expect(Stat.total(reread(@ally), 'ac')).to eq ac + 2

          Auras.leave(champion, reread(@ally), 'champions-aura')
          expect(Stat.total(reread(@ally), 'ac')).to eq ac
        end
      end

      it "should give the champion's aura with Champion Dedication" do
        expect(Global.read_config('pf2e_archetype', 'Champion Archetype', 'initial_dedication')['archetype_feature']).to eq [ "Champion's Aura" ]

        found = Pf2e.get_feat_details('Champion Dedication')
        advancement = {}
        @ally.update(:pf2_faith => { 'alignment' => 'OL', 'deity' => '' }, :advancing => true)
        Advancement::FeatGain.apply(reread(@ally), found[0], found[1], :bucket => 'charclass', :to_assign => {}, :advancement => advancement)

        expect(advancement['archetype_features']).to eq [ "Champion's Aura" ]
      end
    end
  end
end
