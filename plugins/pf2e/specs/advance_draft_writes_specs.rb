require "plugin_test_loader"
require_relative "support/auto_builder"

module AresMUSH
  module Pf2e

    # A dedication's features and a repertoire swap are picks of the level like any other: they wait in the
    # draft, `advance/done` writes them, and `advance/reset` and `advance/undo` take them back by throwing the
    # draft away. Until the level is done the sheet is the sheet it was, so a Barbarian Dedication's Rage isn't
    # on it yet and a swapped-out spell is still known and castable.
    describe "picks of a level that wait for advance/done", :dbtest => true do

      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        allow(Jobs).to receive(:notify)
        allow(Login).to receive(:notify)

        @char = Character.create(:name => "Draft#{rand(1000000)}")
        @builder = AutoBuilder.new(@char)
      end

      after(:each) do
        @char.delete if @char
      end

      # An approved level 1 character with the XP for the next level.
      def approved(charclass)
        @builder.build_level_one(charclass)
        @builder.advance_to(1)
        @char = Character[@char.id]
      end

      def run(text)
        @builder.clear
        @char = @builder.run(text)
        Character[@char.id]
      end

      def said
        client = @builder.client
        (client.successes + client.oocs).join("\n")
      end

      def fresh
        Character[@char.id]
      end

      def finish_level
        6.times { break if @builder.resolve_outstanding(:advance).zero? }
        @builder.settle_familiar
        run 'advance/done'
        expect(@builder.failures).to eq []
      end

      describe "a dedication's features" do
        before(:each) do
          approved('Fighter')

          # Barbarian Dedication asks for Strength 14 and Constitution 14, which the builder's boosts don't aim for.
          Ledger.write(fresh, :source_type => 'staff', :source_ref => 'spec', :effective_level => nil) do |txn|
            txn.grant('set_ability_score', 'ability' => 'Strength', 'to' => 16)
            txn.grant('set_ability_score', 'ability' => 'Constitution', 'to' => 14)
          end
          @char = fresh
          @builder.instance_variable_set(:@char, @char)

          @features_before = fresh.pf2_features
          @archetypes_before = fresh.pf2_archetypeinfo
          @summary_before = @builder.summary

          run 'advance'
          expect(@builder.failures).to eq []

          run 'advance/feat charclass=Barbarian Dedication'
          expect(@builder.failures).to eq []
        end

        it "should wait in the draft, and stay off the sheet" do
          expect(fresh.pf2_advancement['archetype_features']).to eq [ 'Rage' ]
          expect(Array(fresh.pf2_features['archetype_features'])).not_to include 'Rage'
        end

        it "should count for the level's own questions, which read the draft" do
          expect(DraftSheet.of(fresh).feature_names).to include 'Rage'
        end

        it "should show on the review" do
          run 'advance/review'

          expect(said).to include 'Rage'
        end

        it "should be gone after advance/reset, with the sheet as it was before advance" do
          run 'advance/reset'
          expect(@builder.failures).to eq []

          expect(fresh.pf2_features).to eq @features_before
          expect(fresh.pf2_archetypeinfo).to eq @archetypes_before
          expect(fresh.pf2_advancement).to be_blank
          expect(@builder.summary).to eq @summary_before
        end

        it "should be gone after advance/undo" do
          run 'advance/undo'
          expect(@builder.failures).to eq []

          expect(fresh.pf2_features).to eq @features_before
          expect(fresh.pf2_advancement['archetype_features']).to be_nil
        end

        it "should be on the sheet, recorded as the level's, after advance/done" do
          run 'advance/archetype specialty=Fury'
          expect(@builder.failures).to eq []

          finish_level

          expect(fresh.pf2_level).to eq 2
          expect(fresh.pf2_features['archetype_features']).to include 'Rage'

          granted = Ledger.explain_for(fresh, :kind => 'grant_feature', :key => 'Rage')
          expect(granted.map { |g| [ g['source_type'], g['effective_level'] ] }).to eq [ [ 'level_up', 2 ] ]
        end
      end

      describe "a repertoire swap" do
        before(:each) do
          approved('Sorcerer')

          char = fresh
          specialty = Global.read_config('pf2e_specialty', 'Sorcerer', char.pf2_base_info['specialize'])
          locked = Advancement::Repertoire.granted(specialty, char.pf2_level).map(&:downcase)

          @repertoire_before = char.magic.repertoire
          @summary_before = @builder.summary
          @old = Array(@repertoire_before['Sorcerer']['1']).find { |spell| !locked.include?(spell.downcase) }

          known = @repertoire_before.values.flat_map { |by_rank| by_rank.values.flatten }.map(&:downcase)
          @new, @extra = Pf2emagic.pickable_spells(char, 'Sorcerer', '1').keys.select do |name|
            !known.include?(name.downcase) && !Pf2emagic.check_spell(char, 'Sorcerer', '1', name, true, @old).is_a?(String)
          end.first(2)

          expect(@old).not_to be_nil
          expect(@new).not_to be_nil
          expect(@extra).not_to be_nil

          run 'advance'
          expect(@builder.failures).to eq []

          run "advance/swapspell repertoire/1=#{@old}/#{@new}"
          expect(@builder.failures).to eq []
        end

        it "should be recorded in the draft, with the stored repertoire unchanged" do
          expect(fresh.pf2_advancement['repertoire_swap']).to eq('level' => '1', 'old' => @old, 'new' => @new)
          expect(fresh.magic.repertoire).to eq @repertoire_before
        end

        it "should leave the old spell known, and castable, until advance/done" do
          known = Pf2emagic::Entries.known_lists(fresh)['Sorcerer']['1'].map(&:downcase)

          expect(known).to include @old.downcase
          expect(known).not_to include @new.downcase
        end

        it "should show the new spell in the old one's place to the level's own questions" do
          at_rank = DraftSheet.of(fresh).repertoire['Sorcerer']['1']

          expect(at_rank).to include @new
          expect(at_rank).not_to include @old
        end

        it "should refuse the new spell as a pick, and allow the old one" do
          run "advance/spell repertoire/1=#{@new}"
          expect(@builder.failures.join).to include t('pf2emagic.spell_already_in_repertoire')

          run "advance/spell repertoire/1=#{@old}"
          expect(@builder.failures).to eq []
        end

        it "should show on the review" do
          run 'advance/review'

          expect(said).to include @new
        end

        it "should be gone after advance/reset, with the sheet as it was before advance" do
          run 'advance/reset'
          expect(@builder.failures).to eq []

          expect(fresh.magic.repertoire).to eq @repertoire_before
          expect(fresh.pf2_advancement).to be_blank
          expect(@builder.summary).to eq @summary_before
        end

        it "should be gone after advance/undo" do
          run 'advance/undo'
          expect(@builder.failures).to eq []

          expect(fresh.magic.repertoire).to eq @repertoire_before
          expect(fresh.pf2_advancement['repertoire_swap']).to be_nil
        end

        it "should be made by advance/done" do
          run "advance/spell repertoire/1=#{@extra}"
          expect(@builder.failures).to eq []

          finish_level

          at_rank = fresh.magic.repertoire['Sorcerer']['1']
          expect(at_rank).to include @new
          expect(at_rank).not_to include @old

          known = Pf2emagic::Entries.known_lists(fresh)['Sorcerer']['1'].map(&:downcase)
          expect(known).to include @new.downcase
          expect(known).not_to include @old.downcase
        end

        it "should make the swap and keep the old spell, when the level picked it again" do
          run "advance/spell repertoire/1=#{@old}"
          expect(@builder.failures).to eq []

          finish_level

          at_rank = fresh.magic.repertoire['Sorcerer']['1']
          expect(at_rank.count(@new)).to eq 1
          expect(at_rank.count(@old)).to eq 1
        end
      end
    end
  end
end
