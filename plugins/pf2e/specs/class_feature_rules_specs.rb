require "plugin_test_loader"

module AresMUSH
  module Pf2e

    # A class feature's rules apply as a feat's do. The class tables grant a feature as what it amounts to
    # at that level - "Sneak Attack 1d6" - and the catalogue holds Foundry's one item, "Sneak Attack", that
    # works the amount out itself.
    describe "a class feature's rules", :dbtest => true do

      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        @char = Character.create(:name => "Rogue#{rand(1000000)}", :pf2_level => 1, :pf2_conditions => {},
                                 :pf2_traits => [], :pf2_derived => {}, :pf2_feats => {},
                                 :pf2_base_info => { 'charclass' => 'Rogue' },
                                 :pf2_features => { 'charclass_features' => [ 'Sneak Attack 1d6' ] })
        @combat = Pf2eCombat.create(:character => @char,
                                    :weapon_prof => { 'simple' => 'trained', 'martial' => 'trained', 'unarmed' => 'trained' })
        @char.update(:combat => @combat)
        @abilities = Pf2e::ABILITIES.map { |name| Pf2eAbilities.create(:character => @char, :name => name, :base_val => 16) }
        Paths.apply_all!(Character[@char.id])
      end

      after(:each) do
        Array(@items).each(&:delete)
        @abilities.each(&:delete)
        @combat.delete
        @char.delete
      end

      def char
        Character[@char.id]
      end

      def attack(name)
        weapon = Pf2egear.create_item(char, 'weapons', name, 1, Global.read_config('pf2e_weapons', name))
        weapon.update(:equipped => true)
        (@items ||= []) << weapon

        Pf2eCombat.attack_descriptor(char, weapon)
      end

      def precision(name, options)
        Damage.of(char, attack(name), options)['instances'].select { |one| one['category'] == 'precision' }
      end

      it "should name a granted feature by the item that works it out" do
        expect(Effects.feature_named('Sneak Attack 1d6')).to eq 'Sneak Attack'
        expect(Effects.feature_named('Precise Strike 3 (3d6)')).to eq 'Precise Strike'
        expect(Effects.feature_named('Incredible Movement (+10 feet)')).to eq 'Incredible Movement'
      end

      it "should add sneak attack's precision dice to a finesse Strike at an off-guard target" do
        found = precision('Rapier', [ 'target:condition:off-guard' ])

        expect(found.map { |one| one['dice'] }).to eq [ [ [ 1, 'd6' ] ] ]
      end

      it "should add none at a target that is not off-guard" do
        expect(precision('Rapier', [])).to eq []
      end

      it "should add none with a weapon that is neither agile nor finesse" do
        expect(precision('Longsword', [ 'target:condition:off-guard' ])).to eq []
      end

      # What a feature works out - sneak attack's dice - is the character's as they stand in a fight from
      # the moment they join it, before anything else has happened to them there.
      it "should add sneak attack to a Strike in an encounter the character has just joined" do
        attack('Rapier')
        encounter = PF2Encounter.create(:organizer => 'GM', :round => 1, :is_active => true)
        Combatants.join(encounter, char.name, 10, :holder => char)
        state = CombatantStates.of(encounter, char)
        rapier = Pf2eCombat.attack_descriptor(state, state.weapons.to_a.first)

        found = Damage.of(state, rapier, [ 'target:condition:off-guard' ])['instances'].select { |one| one['category'] == 'precision' }

        expect(found.map { |one| one['dice'] }).to eq [ [ [ 1, 'd6' ] ] ]
        encounter.delete
      end

      # Rage's +2 is the Rage action's own rule, while the barbarian rages; an instinct raises it.
      describe "a barbarian's rage" do
        before(:each) do
          char.update(:pf2_base_info => { 'charclass' => 'Barbarian', 'specialize' => 'Fury' },
                      :pf2_features => { 'charclass_features' => [ 'Rage', 'Instinct' ] })
          Paths.apply_all!(char)
        end

        def rage_bonus(weapon)
          Damage.of(char, attack(weapon))['instances'].first['sources'].count { |one| one.to_s.match?(/rage/i) }
        end

        def damage_of(weapon)
          instance = Damage.of(char, attack(weapon))['instances'].first

          instance['modifier']
        end

        it "should add nothing while they are not raging" do
          expect(Damage.of(char, attack('Longsword'))['formula']).to eq '1d8+3 S'
        end

        it "should add the instinct's rage damage to a melee Strike while they rage" do
          ActiveEffects.apply(char, 'Effect: Rage')

          expect(Damage.of(char, attack('Longsword'))['formula']).to eq '1d8+6 S'
        end
      end

      # From 9th level a raging barbarian resists what their instinct says, by 3 + their Constitution modifier.
      describe "raging resistance" do
        def resisted(instinct, choice = nil, features: [ 'Rage', 'Instinct', 'Raging Resistance' ], rage: true)
          char.update(:pf2_level => 9, :pf2_features => { 'charclass_features' => features },
                      :pf2_base_info => { 'charclass' => 'Barbarian', 'specialize' => instinct, 'specialize_info' => choice })
          Paths.apply_all!(char)
          ActiveEffects.apply(char, 'Effect: Rage') if rage

          IWR.of(char)['resistance'].map { |one| [ Array(one['type']).sort, one['value'] ] }
        end

        it "should resist each instinct's damage by 3 + Constitution" do
          expect(resisted('Animal', 'Ape')).to eq [ [ %w(piercing slashing), 6 ] ]
          expect(resisted('Dragon', 'Brine')).to eq [ [ %w(bludgeoning piercing), 6 ] ]
          expect(resisted('Fury')).to eq [ [ [ 'physical' ], 6 ] ]
          expect(resisted('Spirit')).to include [ [ 'void' ], 6 ]
        end

        it "should resist bludgeoning and the element a Giant barbarian chose" do
          expect(resisted('Giant', 'Fire')).to eq [ [ %w(bludgeoning fire), 6 ] ]
        end

        # Superstition resists every kind of damage from spells of the two traditions chosen at 9th level.
        describe "for a Superstition barbarian" do
          def traditions(label)
            char.update(:pf2_level_tracker => { '9' => { 'feat_choices' => { 'Superstition Instinct' => [ label ] } } })
            resisted('Superstition')
            IWR.of(char)
          end

          def fireball(held, tradition)
            about = DamageAbout.of_spell({ 'traits' => [ 'fire' ] }, 'Fireball', { 'tradition' => tradition })

            IWR.apply(held, 20, 'fire', about)['amount']
          end

          it "should resist spells of the two traditions they chose, and no others" do
            held = traditions('Arcane and Primal')

            expect(%w(arcane primal divine occult).map { |one| fireball(held, one) }).to eq [ 14, 14, 20, 20 ]
          end

          it "should not resist the same damage from anything but a spell" do
            expect(IWR.apply(traditions('Arcane and Primal'), 20, 'fire')['amount']).to eq 20
          end

          it "should name the traditions on the sheet" do
            expect(IWR.summary(traditions('Divine and Occult'))['resistance']).to eq [ 'divine and occult spells 6' ]
          end

          it "should have a rule for every pair the level offers" do
            offered = Global.read_config('pf2e_specialty', 'Barbarian', 'Superstition').dig('advance', 9, 'feat_choice', 'Superstition Instinct', 'options').keys

            expect(offered.size).to eq 4
            offered.each { |label| expect(IWR.summary(traditions(label))['resistance']).to eq([ "#{label.downcase} spells 6" ]), label }
          end

          it "should give nothing until they choose" do
            expect(resisted('Superstition')).to eq []
          end
        end

        it "should give nothing while they are not raging" do
          expect(resisted('Fury', :rage => false)).to eq []
        end

        it "should give nothing before they have the feature" do
          expect(resisted('Fury', :features => [ 'Rage', 'Instinct' ])).to eq []
        end
      end

      # Barbarian Dedication names an instinct and gives none of its abilities; Instinct Ability gives them.
      describe "an archetype barbarian's instinct" do
        def join(instinct, choice: '', feats: [ 'Barbarian Dedication', 'Instinct Ability' ])
          char.update(:pf2_level => 6, :pf2_base_info => { 'charclass' => 'Fighter' },
                      :pf2_archetypeinfo => { 'archetype1' => 'Barbarian Archetype', 'archetype_specialty1' => instinct,
                                              'archetype_specialty_choice1' => choice },
                      :pf2_feats => { 'charclass' => feats },
                      :pf2_features => { 'archetype_features' => [ 'Rage' ] })
          Paths.apply_all!(char)
          ActiveEffects.apply(char, 'Effect: Rage')
        end

        def granted
          Pf2eCombat.granted_strikes(char).map { |strike| strike['name'] }
        end

        it "should leave Rage's damage alone with the dedication only" do
          join('Fury', :feats => [ 'Barbarian Dedication' ])

          expect(Damage.of(char, attack('Longsword'))['formula']).to eq '1d8+5 S'
        end

        it "should raise Rage's damage once they have Instinct Ability" do
          join('Fury')

          expect(Damage.of(char, attack('Longsword'))['formula']).to eq '1d8+6 S'
        end

        it "should give only the chosen animal's attacks, and only with Instinct Ability" do
          join('Animal', :choice => 'Frog')
          expect(granted).to contain_exactly('Jaws', 'Tongue')

          join('Animal', :choice => 'Frog', :feats => [ 'Barbarian Dedication' ])
          expect(granted).to eq []
        end

        it "should know which dragon they chose" do
          join('Dragon', :choice => 'Brine')
          instinct = Effects.features(char).find { |one| one['name'] == 'Dragon Instinct' }

          expect(instinct['item'].dig('flags', 'system', 'rulesSelections', 'dragon', 'damageType')).to eq 'bludgeoning'
        end

        it "should find the rules of every instinct the archetype offers" do
          Global.read_config('pf2e_archetype_specialty', 'Barbarian Archetype').each_key do |instinct|
            join(instinct)

            expect(Effects.features(char).map { |one| one['name'] }).to include("#{instinct} Instinct")
          end
        end
      end

      it "should add more dice at a higher level, as the feature's own rule says" do
        char.update(:pf2_level => 5)
        Paths.apply_all!(char)

        expect(precision('Rapier', [ 'target:condition:off-guard' ]).map { |one| one['dice'] }).to eq [ [ [ 2, 'd6' ] ] ]
      end
    end
  end
end
