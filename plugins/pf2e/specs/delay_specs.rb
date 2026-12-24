require "plugin_test_loader"
require_relative "support/fight_bench"

module AresMUSH
  module Pf2e

    # Delay: someone whose turn has begun waits. What ends their turn happens at once, and they come back
    # as the turn of whoever they wait for ends: directly after them, with the turn theirs, and that is
    # where they act from then on. A round gone by without coming back is a turn lost.
    describe "delaying", :dbtest => true do
      include FightBench

      # The order is an ogre warrior, a giant rat, the hero, and another giant rat.
      before(:each) do
        bench!
        add('ogre warrior')
        add('giant rat')
        add('giant rat')
        run(PF2InitModCmd, 'encounter/mod #2=60')
        run(PF2InitModCmd, 'encounter/mod #3=50')
        run(PF2InitModCmd, "encounter/mod #{@hero.name}=40")
        run(PF2InitModCmd, 'encounter/mod #4=30')
        next_turn
      end

      after(:each) { clear_bench! }

      def order
        Combatants.order(encounter).map { |row| row['name'] }
      end

      def delaying?
        !TurnState.of(hero)['delaying'].nil?
      end

      def current
        ActiveEffects.current_turn(encounter)
      end

      it "should not be begun in someone else's turn" do
        hero_types('e/act delay')

        expect(refused).to eq [ t('pf2e.delay_not_turn', :actor => @hero.name) ]
      end

      describe "waiting for" do
        before(:each) { turn_to(@hero.name) }

        it "should not be themselves" do
          hero_types("e/act delay=#{@hero.name}")

          expect(refused).to eq [ t('pf2e.delay_self', :actor => @hero.name) ]
          expect(delaying?).to be false
        end

        it "should not be whoever goes directly before them, which is the whole round" do
          hero_types('e/act delay=#3')

          expect(refused).to eq [ t('pf2e.delay_whole_round', :actor => @hero.name, :target => 'Giant Rat #3') ]
          expect(delaying?).to be false
        end
      end

      describe "once begun until another's turn ends" do
        before(:each) do
          turn_to(@hero.name)
          PersistentDamage.add(hero, '1d6', 'fire')
          @before = hero_hp
          hero_types('e/act delay=#2', 0.5)
        end

        it "should say whose turn they wait for" do
          expect(refused).to eq []
          expect(heard).to include(t('pf2e.delay_begun_after', :actor => @hero.name, :after => 'Ogre Warrior #2').gsub(/%x\w/, ''))
          expect(delaying?).to be true
        end

        it "should have what ends their turn happen at once" do
          expect(hero_hp).to eq @before - 3
          expect(heard).to include('persistent fire damage')
        end

        it "should leave them without their reaction while they wait" do
          expect(TurnState.turn(hero)['reaction']).to be true
        end

        it "should not bring them back as any other turn ends" do
          next_turn

          expect(current).to eq 'Giant Rat #4'
          expect(delaying?).to be true
        end

        describe "and that turn ended" do
          before(:each) do
            next_turn
            next_turn
            next_turn
          end

          it "should make it their turn, directly after it, from here on" do
            expect(order).to eq [ 'Ogre Warrior #2', @hero.name, 'Giant Rat #3', 'Giant Rat #4' ]
            expect(current).to eq @hero.name
            expect(heard).to include(t('pf2e.delay_returned', :name => @hero.name, :init => 55))
          end

          it "should give them their turn: three actions and their reaction" do
            expect(delaying?).to be false
            expect(TurnState.turn(hero)).to include('actions' => 0, 'reaction' => false)
          end

          it "should not have what ends their turn happen again as that turn ends" do
            next_turn

            expect(current).to eq 'Giant Rat #3'
            expect(hero_hp).to eq @before - 3
          end

          it "should have it happen as their next turn ends" do
            4.times { next_turn }
            next_turn

            expect(hero_hp).to be < @before - 3
          end
        end
      end

      describe "once begun until the next turn ends" do
        before(:each) do
          turn_to(@hero.name)
          hero_types('e/act delay=#4')
          next_turn
          next_turn
        end

        it "should bring them back at the end of the round, not the start of the next" do
          expect(current).to eq @hero.name
          expect(encounter.round).to eq 1
          expect(order).to eq [ 'Ogre Warrior #2', 'Giant Rat #3', 'Giant Rat #4', @hero.name ]
        end
      end

      describe "once begun with no one named" do
        before(:each) do
          turn_to(@hero.name)
          hero_types('e/act delay')
        end

        it "should say how to choose when they come back" do
          expect(heard).to include(t('pf2e.delay_begun', :actor => @hero.name).gsub(/%x\w/, ''))
        end

        it "should not choose the turn they delayed in" do
          hero_types('e/act delay')

          expect(refused).to eq [ t('pf2e.delay_not_passed', :actor => @hero.name) ]
        end

        it "should bring them back as the turn running ends, chosen in it" do
          next_turn
          hero_types('e/act delay')
          next_turn

          expect(heard).to include(t('pf2e.delay_returned', :name => @hero.name, :init => 29))
          expect(current).to eq @hero.name
          expect(order).to eq [ 'Ogre Warrior #2', 'Giant Rat #3', 'Giant Rat #4', @hero.name ]
        end

        it "should take someone named instead" do
          hero_types('e/act delay=#2')

          expect(heard).to include(t('pf2e.delay_waits_for', :actor => @hero.name, :after => 'Ogre Warrior #2').gsub(/%x\w/, ''))

          3.times { next_turn }

          expect(current).to eq @hero.name
          expect(order).to eq [ 'Ogre Warrior #2', @hero.name, 'Giant Rat #3', 'Giant Rat #4' ]
        end

        it "should be a turn lost where a round goes by, with their place unchanged" do
          4.times { next_turn }

          expect(current).to eq @hero.name
          expect(heard).to include(t('pf2e.delay_lost', :name => @hero.name))
          expect(delaying?).to be false
          expect(order).to eq [ 'Ogre Warrior #2', 'Giant Rat #3', @hero.name, 'Giant Rat #4' ]
        end
      end

      describe "by two waiting for the same turn" do
        before(:each) do
          turn_to(@hero.name)
          hero_types('e/act delay=#2')
          next_turn
          as(4, 'act delay=#2')
          next_turn
          next_turn
        end

        it "should bring back first whoever began first, and the other after them" do
          expect(current).to eq @hero.name

          next_turn

          expect(current).to eq 'Giant Rat #4'
          expect(order).to eq [ 'Ogre Warrior #2', @hero.name, 'Giant Rat #4', 'Giant Rat #3' ]
        end
      end
    end
  end
end
