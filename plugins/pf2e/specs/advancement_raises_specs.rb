require "plugin_test_loader"

module AresMUSH
  module Pf2e
    module Advancement
      describe Raises do

        ABILITIES = %w(Strength Dexterity Constitution Intelligence Wisdom Charisma).freeze

        def config
          ConfigView.fixture(
            'pf2e' => {
              'prof_progression' => %w(untrained trained expert master legendary),
              'min_level_for_prof' => [ 1, 1, 3, 7, 15 ]
            },
            'pf2e_skills' => {
              'Acrobatics' => {}, 'Arcana' => {}, 'Stealth' => {}, 'Khazadi Lore' => {}, 'Bardic Lore' => { 'hidden' => true }
            }
          )
        end

        def state(to_assign:, level: 6, skills: {}, lores: {}, scores: {}, advancement: {})
          CharState.build(
            {
              'to_assign' => to_assign,
              'advancement' => advancement,
              'level' => level,
              'abilities' => ABILITIES,
              'ability_scores' => { 'Intelligence' => 10 }.merge(scores)
            },
            :sheet => { 'skills' => skills, 'lores' => lores },
            :config => config
          )
        end

        describe "ability boosts" do
          def boost_state(slots: Array.new(4, 'open'), scores: {})
            state(:to_assign => { 'raise ability' => slots }, :scores => scores)
          end

          it "should take all four boosts at once" do
            result = Raises.set(boost_state, 'type' => 'attributes', 'value' => 'Strength, Dexterity, Wisdom, Charisma')

            expect(result.ok?).to be true
            expect(result.state['to_assign']['raise ability']).to eq %w(Charisma Dexterity Strength Wisdom)
            expect(result.state['advancement']['raise ability']).to eq %w(Charisma Dexterity Strength Wisdom)
          end

          it "should refuse fewer than four" do
            result = Raises.set(boost_state, 'type' => 'attributes', 'value' => 'Strength, Dexterity')

            expect(result.code).to eq :boost_count
          end

          it "should refuse the same ability twice" do
            result = Raises.set(boost_state, 'type' => 'attributes', 'value' => 'Strength, Strength, Wisdom, Charisma')

            expect(result.code).to eq :boost_unique
          end

          it "should refuse an ability that is not one of the six" do
            result = Raises.set(boost_state, 'type' => 'attributes', 'value' => 'Luck, Dexterity, Wisdom, Charisma')

            expect(result.code).to eq :bad_option
          end

          it "should refuse an ability already boosted at this level" do
            slots = [ 'Strength', 'open', 'open', 'open' ]
            result = Raises.set(state(:to_assign => { 'raise ability' => slots }), 'type' => 'attributes', 'value' => 'Strength, Dexterity, Wisdom, Charisma')

            expect(result.code).to eq :no_free
          end

          # Raising Intelligence past an even score moves the modifier, and PF2e hands out a
          # skill and a language when it does.
          it "should hand out a skill and a language when the Intelligence modifier moves" do
            result = Raises.set(boost_state(:scores => { 'Intelligence' => 12 }), 'type' => 'attributes', 'value' => 'Intelligence, Dexterity, Wisdom, Charisma')

            expect(result.ok?).to be true
            expect(result.state['to_assign']['raise skill']).to eq [ 'open untrained' ]
            expect(result.state['to_assign']['open languages']).to eq [ 'open' ]
            expect(result.messages.last['key']).to eq 'pf2e.adv_int_mod_bonus'
          end

          # At 18 and above a boost is worth 1 rather than 2, so 18 -> 19 leaves the
          # modifier where it was and nothing extra is owed.
          it "should not hand anything out when the modifier does not move" do
            result = Raises.set(boost_state(:scores => { 'Intelligence' => 18 }), 'type' => 'attributes', 'value' => 'Intelligence, Dexterity, Wisdom, Charisma')

            expect(result.ok?).to be true
            expect(result.state['to_assign']['raise skill']).to be_nil
            expect(result.state['to_assign']['open languages']).to be_nil
          end
        end

        describe "skill increases" do
          it "should spend an open slot on a named skill" do
            result = Raises.set(state(:to_assign => { 'raise skill' => [ 'open' ] }, :skills => { 'Arcana' => 'trained' }), 'type' => 'skill', 'value' => 'Arcana')

            expect(result.ok?).to be true
            expect(result.state['to_assign']['raise skill']).to eq [ 'Arcana' ]
          end

          it "should refuse a skill the game does not have" do
            result = Raises.set(state(:to_assign => { 'raise skill' => [ 'open' ] }), 'type' => 'skill', 'value' => 'Basketweaving')

            expect(result.code).to eq :bad_skill
          end

          # A hidden skill comes only from the feat or feature that grants it, and rises only by that
          # feature's own rules - Bardic Lore, for one, can't be increased by any other means.
          it "should refuse a hidden skill, trained or not" do
            untrained = Raises.set(state(:to_assign => { 'raise skill' => [ 'open' ] }), 'type' => 'skill', 'value' => 'Bardic Lore')
            trained = Raises.set(state(:to_assign => { 'raise skill' => [ 'open' ] }, :lores => { 'Bardic Lore' => 'trained' }),
                                 'type' => 'skill', 'value' => 'Bardic Lore')

            expect(untrained.code).to eq :bad_skill
            expect(trained.code).to eq :bad_skill
          end

          it "should still take a hidden skill a restricted increase lists by name" do
            result = Raises.set(state(:to_assign => { 'raise skill choice' => [ 'Bardic Lore', 'Stealth' ] }, :lores => { 'Bardic Lore' => 'trained' }),
                                'type' => 'skill choice', 'value' => 'Bardic Lore')

            expect(result.ok?).to be true
          end

          it "should refuse a raise the character is not high enough level for" do
            # Trained -> expert needs level 3, and this character is levelling into 3.
            result = Raises.set(state(:to_assign => { 'raise skill' => [ 'open' ] }, :level => 1, :skills => { 'Arcana' => 'trained' }), 'type' => 'skill', 'value' => 'Arcana')

            expect(result.code).to eq :not_minimum_level
            expect(result.args['level']).to eq 3
          end

          it "should refuse a trained skill for a slot reserved for untrained ones" do
            result = Raises.set(state(:to_assign => { 'raise skill' => [ 'open untrained' ] }, :skills => { 'Arcana' => 'trained' }), 'type' => 'skill', 'value' => 'Arcana')

            expect(result.code).to eq :untrained_only
          end

          # The Level Advancement tab lists a free increase and one for an untrained skill apart, and says which it's for.
          it "should spend only the increase asked for, when one is" do
            both = { 'raise skill' => [ 'open', 'open untrained' ] }
            spent = lambda { |slot| Raises.set(state(:to_assign => both), { 'type' => 'skill', 'value' => 'Stealth', 'slot' => slot }.compact).state['to_assign']['raise skill'] }

            expect(spent.call('free')).to eq [ 'Stealth', 'open untrained' ]
            expect(spent.call('untrained')).to eq [ 'open', 'Stealth' ]
            expect(spent.call(nil)).to eq [ 'open', 'Stealth' ]
          end

          it "should let an untrained skill take an untrained-only slot" do
            result = Raises.set(state(:to_assign => { 'raise skill' => [ 'open untrained' ] }), 'type' => 'skill', 'value' => 'Stealth')

            expect(result.ok?).to be true
            expect(result.state['to_assign']['raise skill']).to eq [ 'Stealth' ]
          end

          it "should refuse a non-lore skill for a lore slot" do
            result = Raises.set(state(:to_assign => { 'raise skill' => [ 'open lore' ] }, :skills => { 'Arcana' => 'trained' }), 'type' => 'skill', 'value' => 'Arcana')

            expect(result.code).to eq :lore_required
          end

          it "should prefer the lore slot for a lore, leaving the general one open" do
            result = Raises.set(
              state(:to_assign => { 'raise skill' => [ 'open', 'open lore' ] }, :lores => { 'Khazadi Lore' => 'trained' }),
              'type' => 'skill', 'value' => 'Khazadi Lore'
            )

            expect(result.ok?).to be true
            expect(result.state['to_assign']['raise skill']).to eq [ 'open', 'Khazadi Lore' ]
          end

          # With nothing left open the slot is being re-picked, which replaces what is there
          # rather than failing - the same way the command has always behaved.
          it "should replace an already-chosen raise when nothing is open" do
            result = Raises.set(state(:to_assign => { 'raise skill' => [ 'Acrobatics' ] }, :skills => { 'Arcana' => 'trained' }), 'type' => 'skill', 'value' => 'Arcana')

            expect(result.ok?).to be true
            expect(result.state['to_assign']['raise skill']).to eq 'Arcana'
          end

          it "should treat a bare open marker as an open slot" do
            result = Raises.set(state(:to_assign => { 'raise skill' => 'open' }, :skills => { 'Arcana' => 'trained' }), 'type' => 'skill', 'value' => 'Arcana')

            expect(result.ok?).to be true
            expect(result.state['to_assign']['raise skill']).to eq [ 'Arcana' ]
          end
        end

        describe "restricted skill increases" do
          it "should accept one of the listed skills" do
            result = Raises.set(state(:to_assign => { 'raise skill choice' => [ 'Acrobatics', 'Stealth' ] }), 'type' => 'skill choice', 'value' => 'Stealth')

            expect(result.ok?).to be true
            expect(result.state['to_assign']['raise skill choice']).to eq 'Stealth'
          end

          it "should refuse a skill that is not on the list" do
            result = Raises.set(state(:to_assign => { 'raise skill choice' => [ 'Acrobatics', 'Stealth' ] }), 'type' => 'skill choice', 'value' => 'Arcana')

            expect(result.code).to eq :bad_skill_choice
          end
        end

        # Legendary is the highest rank, so an increase to a legendary skill would be spent for nothing.
        describe "a skill at the highest rank" do
          def legendary(key = 'pf2e.adv_already_legendary')
            YAML.load_file(File.join(__dir__, '..', 'locales', 'locale_en.yml'))['en']['pf2e'][key.delete_prefix('pf2e.')]
          end

          it "should refuse a skill increase for a legendary skill" do
            result = Raises.set(state(:to_assign => { 'raise skill' => [ 'open' ] }, :level => 16, :skills => { 'Stealth' => 'legendary' }),
                                'type' => 'skill', 'value' => 'Stealth')

            expect(result.code).to eq :already_legendary
            expect(result.key).to eq 'pf2e.adv_already_legendary'
            expect(result.args).to eq('skill' => 'Stealth')
          end

          it "should refuse a legendary lore" do
            result = Raises.set(state(:to_assign => { 'raise skill' => [ 'open' ] }, :level => 16, :lores => { 'Khazadi Lore' => 'legendary' }),
                                'type' => 'skill', 'value' => 'Khazadi Lore')

            expect(result.code).to eq :already_legendary
          end

          it "should refuse a restricted increase for a legendary skill" do
            result = Raises.set(state(:to_assign => { 'raise skill choice' => [ 'Acrobatics', 'Stealth' ] }, :level => 16,
                                      :skills => { 'Stealth' => 'legendary' }),
                                'type' => 'skill choice', 'value' => 'Stealth')

            expect(result.code).to eq :already_legendary
          end

          it "should refuse a second increase for a skill the level already makes legendary" do
            result = Raises.set(state(:to_assign => { 'raise skill choice' => [ 'Acrobatics', 'Stealth' ] }, :level => 16,
                                      :skills => { 'Stealth' => 'master' }, :advancement => { 'raise skill' => [ 'Stealth' ] }),
                                'type' => 'skill choice', 'value' => 'Stealth')

            expect(result.code).to eq :already_legendary
          end

          it "should still raise a master skill to legendary" do
            result = Raises.set(state(:to_assign => { 'raise skill' => [ 'open' ] }, :level => 16, :skills => { 'Stealth' => 'master' }),
                                'type' => 'skill', 'value' => 'Stealth')

            expect(result.ok?).to be true
          end

          it "should name the skill in the refusal" do
            expect(legendary).to eq "Your character is already legendary in %{skill}. Choose another skill."
          end
        end

        # A level can hold more than one increase - the regular one beside an archetype's skill choice,
        # Stylish Tricks', or a feat's staged grant - and each is judged at the rank the ones before it
        # leave, so two of them cannot carry a skill past what the level allows.
        describe "two increases to one skill in a level" do
          def choice(level:, advancement:)
            state(:to_assign => { 'raise skill choice' => [ 'Acrobatics', 'Stealth' ] }, :level => level,
                  :skills => { 'Acrobatics' => 'trained' }, :advancement => advancement)
          end

          it "should refuse the second raise to master before 7th level" do
            result = Raises.set(choice(:level => 2, :advancement => { 'raise skill' => [ 'Acrobatics' ] }),
                                'type' => 'skill choice', 'value' => 'Acrobatics')

            expect(result.code).to eq :not_minimum_level
            expect(result.args['level']).to eq 7
          end

          it "should allow it at 7th level" do
            result = Raises.set(choice(:level => 6, :advancement => { 'raise skill' => [ 'Acrobatics' ] }),
                                'type' => 'skill choice', 'value' => 'Acrobatics')

            expect(result.ok?).to be true
          end

          it "should judge the regular increase after the restricted one the same way" do
            result = Raises.set(
              state(:to_assign => { 'raise skill' => [ 'open' ] }, :level => 2, :skills => { 'Acrobatics' => 'trained' },
                    :advancement => { 'raise skill choice' => 'Acrobatics' }),
              'type' => 'skill', 'value' => 'Acrobatics'
            )

            expect(result.code).to eq :not_minimum_level
          end

          it "should count a feat's raise waiting for advance/done" do
            grants = { 'Skill Mastery (Rogue) (Acrobatics)' => { 'raise_skill' => [ 'Acrobatics' ] } }
            result = Raises.set(choice(:level => 2, :advancement => { 'grants' => grants }),
                                'type' => 'skill choice', 'value' => 'Acrobatics')

            expect(result.code).to eq :not_minimum_level
          end

          it "should not count a pick that is being replaced" do
            result = Raises.set(
              state(:to_assign => { 'raise skill' => [ 'Acrobatics' ] }, :level => 2, :skills => { 'Acrobatics' => 'trained' },
                    :advancement => { 'raise skill' => [ 'Acrobatics' ] }),
              'type' => 'skill', 'value' => 'Acrobatics'
            )

            expect(result.ok?).to be true
          end

          it "should refuse a skill another raise is training for a slot reserved for untrained ones" do
            result = Raises.set(
              state(:to_assign => { 'raise skill' => [ 'open untrained' ] }, :advancement => { 'raise skill choice' => 'Stealth' }),
              'type' => 'skill', 'value' => 'Stealth'
            )

            expect(result.code).to eq :untrained_only
          end
        end

        it "should refuse a raise the level did not offer" do
          result = Raises.set(state(:to_assign => {}), 'type' => 'skill', 'value' => 'Arcana')

          expect(result.code).to eq :bad_option
        end

        # Attribute boosts are `advance/raise attributes`; the old word has no alias.
        it "should refuse the old ability word for attribute boosts" do
          result = Raises.set(state(:to_assign => { 'raise ability' => %w(open open open open) }), 'type' => 'ability', 'value' => 'Strength, Dexterity, Wisdom, Charisma')

          expect(result.code).to eq :bad_option
        end

        it "should refuse a type that is not a raise at all" do
          result = Raises.set(state(:to_assign => { 'raise skill' => [ 'open' ] }), 'type' => 'morale', 'value' => 'Arcana')

          expect(result.code).to eq :bad_option
        end
      end
    end
  end
end
