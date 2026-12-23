require "plugin_test_loader"
require_relative "support/auto_builder"
require_relative "support/advance_web_driver"

module AresMUSH
  module Pf2e

    # A familiar and an animal companion during a level-up. The level's feats count toward a familiar's abilities
    # before the level is finished, so a specific familiar they allow can be chosen in the same level. A change to
    # either creature during a level is a step of the level's draft, which undo and reset take back, and nothing
    # goes to staff until the level is finished.
    describe "a familiar and a companion during a level-up", :dbtest => true do
      include AdvanceWebDriver

      before(:each) { set_up_web }
      after(:each) { @chars.each(&:delete) }

      def count
        Familiar::Stats.ability_count(fresh)
      end

      def run(action, args = {})
        ChargenStep.run(fresh, action, args).outcome
      end

      def labels
        DraftJournal.steps(fresh).map(&:action)
      end

      def finish_level
        builder = AutoBuilder.new(fresh)
        6.times { break if builder.resolve_outstanding(:advance).zero? }
        run('finish_advancement')
      end

      # A 3rd-level wizard whose Familiar, taken at 2nd level, staff approved with two abilities, starting 4th level.
      # Enhanced Familiar gives four, which Spellslime needs.
      def wizard_with_familiar
        @char = make('FamLevel')
        builder = AutoBuilder.new(@char)
        builder.prefer.merge!('charclass' => 'Familiar')
        builder.build_level_one('Wizard', option: 'Spell Substitution')
        builder.advance_to(3)
        raise builder.notes.join("\n") unless fresh.pf2_level == 3 && Familiar.approved?(fresh)

        Pf2e.award_xp(fresh, 1000, 'spec', 'level')
        say('advance')
      end

      describe "a level that adds familiar abilities" do
        before(:each) do
          wizard_with_familiar
          @before = count
          @familiar = fresh.pf2_familiar
          say('advance/feat charclass=Enhanced Familiar')
        end

        it "should count the level's feat before the level is finished" do
          expect(@before).to eq 2
          expect(count).to eq 4
        end

        it "should allow a specific familiar the new count allows, in the same level" do
          expect(Familiar::Choices.specific(fresh, 'Spellslime').ok?).to be true
          expect(run('choose_specific_familiar', 'name' => 'Spellslime').ok?).to be true
          expect(Familiar.details(fresh)['specific']).to eq 'Spellslime'
        end

        it "should send nothing to staff, since making a familiar specific needs no approval" do
          outcome = run('choose_specific_familiar', 'name' => 'Spellslime')

          expect(Familiar.job(fresh)).to be_nil
          expect(t(outcome.messages.last['key'], **CharState.symbolize(outcome.messages.last['args'])))
            .to eq t('pf2e.familiar_specific_set', :name => 'Spellslime')
        end

        it "should record the choice as a step of the level, which undo takes back" do
          run('choose_specific_familiar', 'name' => 'Spellslime')

          expect(labels.last).to eq 'chose Spellslime as your specific familiar'
          say('advance/undo')
          expect(Familiar.details(fresh)['specific']).to be_nil
          say('advance/undo')
          expect(count).to eq 2
        end

        it "should put the familiar back as the level found it on reset, with no request" do
          run('choose_specific_familiar', 'name' => 'Spellslime')
          say('advance/reset')

          expect(fresh.pf2_familiar).to eq @familiar
          expect(Familiar.job(fresh)).to be_nil
          expect(count).to eq 2
        end

        it "should count the same once the level is finished, and approve the specific familiar then, with no request" do
          run('choose_specific_familiar', 'name' => 'Spellslime')
          done = finish_level

          expect(done.ok?).to be(true), done.inspect
          expect(count).to eq 4

          expect(Familiar.job(fresh)).to be_nil
          expect(Familiar.approved_record(fresh)['specific']).to eq 'Spellslime'
          expect(Familiar.record(fresh)['pending']).to be_nil
          expect(Familiar.record(fresh)['level_changes']).to be_nil
        end

        it "should offer the specific familiar on the tab as an optional section, without what staff approved" do
          found = view[:familiar]

          expect(found).to include(optional: true, title: 'Your Familiar',
                                   approval: t('pf2e.advance_web_familiar_specific_approval'))
          expect(found[:specific][:options]).to include 'Spellslime'
          expect(found).to_not have_key(:fields)
          expect(view[:open].map { |one| one[:kind] }).to_not include 'familiar'
        end

        it "should refuse the specific familiar once the level that allowed it is reset" do
          say('advance/reset')

          expect(Familiar::Choices.specific(fresh, 'Spellslime').code).to eq :familiar_specific_uses
        end
      end

      # The same wizard, whose familiar staff approved as a Poppet.
      describe "a level that switches the approved specific familiar" do
        before(:each) do
          wizard_with_familiar
          held = Familiar.record(fresh)
          held['approved']['specific'] = 'Poppet'
          fresh.update(:pf2_familiar => held)
          say('advance/feat charclass=Enhanced Familiar')
        end

        it "should say a request opens once the level is finished, and why" do
          outcome = run('choose_specific_familiar', 'name' => 'Spellslime')

          expect(Familiar.job(fresh)).to be_nil
          expect(t(outcome.messages.last['key'], **CharState.symbolize(outcome.messages.last['args'])))
            .to eq t('pf2e.familiar_specific_switch_level', :old => 'Poppet', :new => 'Spellslime')
        end

        it "should say so on the tab too, under the step" do
          outcome = run('choose_specific_familiar', 'name' => 'Spellslime')

          said = AdvanceWeb.notices('choose_specific_familiar', { 'name' => 'Spellslime' }, outcome)
          expect(said.last).to eq t('pf2e.familiar_specific_switch_level', :old => 'Poppet', :new => 'Spellslime')
          expect(said.size).to eq 2
        end

        it "should open a request flagged as a switch when the level is finished, keeping the approved one" do
          run('choose_specific_familiar', 'name' => 'Spellslime')
          done = finish_level

          expect(done.ok?).to be(true), done.inspect
          request = Familiar.job(fresh)
          expect(request).to_not be_nil
          expect(Familiar.approved_record(fresh)['specific']).to eq 'Poppet'
          expect(Familiar.record(fresh)['pending']['specific']).to eq 'Spellslime'
          expect(request.job_replies.map(&:message))
            .to include t('pf2e.familiar_specific_switch_comment', :old => 'Poppet', :new => 'Spellslime')
        end

        it "should open no request when the level switches back to the approved one" do
          run('choose_specific_familiar', 'name' => 'Spellslime')
          run('choose_specific_familiar', 'name' => 'Poppet')
          done = finish_level

          expect(done.ok?).to be(true), done.inspect
          expect(Familiar.job(fresh)).to be_nil
          expect(Familiar.approved_record(fresh)['specific']).to eq 'Poppet'
          expect(Familiar.record(fresh)['pending']).to be_nil
        end
      end

      it "should offer no familiar section for a level that leaves the familiar as it is" do
        wizard_with_familiar

        expect(view[:familiar]).to be_nil
      end

      # A wizard without a familiar takes the Familiar feat at 2nd level.
      describe "a level that gives a familiar" do
        before(:each) do
          @char = make('FamGain')
          builder = AutoBuilder.new(@char)
          builder.build_level_one('Wizard', option: 'Spell Substitution')
          builder.advance_to(1)
          Pf2e.award_xp(fresh, 1000, 'spec', 'level')
          say('advance')
          say('advance/feat charclass=Familiar')
        end

        it "should offer the familiar's details as one of the level's picks" do
          found = open_pick('familiar')

          expect(found).to include(action: 'set_familiar_detail', in_game: false, title: 'Your Familiar',
                                   approval: t('pf2e.advance_web_familiar_approval', :creature => 'familiar'))
          expect(found[:fields].map { |one| one[:field] }).to eq %w(name species form)
          expect(view[:familiar]).to be_nil
        end

        it "should keep its details out of a request until the level is finished" do
          expect(run('set_familiar_detail', 'field' => 'name', 'value' => 'Smudge').ok?).to be true
          expect(Familiar.job(fresh)).to be_nil
          expect(labels.last).to eq 'set your familiar\'s name to Smudge'
        end

        it "should leave no details and no request after a reset" do
          run('set_familiar_detail', 'field' => 'name', 'value' => 'Smudge')
          say('advance/reset')

          expect(Familiar.record(fresh)['pending']).to be_nil
          expect(Familiar.job(fresh)).to be_nil
        end

        it "should open the request when the level is finished" do
          run('set_familiar_detail', 'field' => 'name', 'value' => 'Smudge')
          run('set_familiar_detail', 'field' => 'species', 'value' => 'cat')
          run('set_familiar_detail', 'field' => 'form', 'value' => 'land')
          done = finish_level

          expect(done.ok?).to be(true), done.inspect
          expect(Familiar.job(fresh)).to_not be_nil
          expect(Familiar.record(fresh)['level_changes']).to be_nil
        end
      end

      # A ranger takes Animal Companion at 2nd level and names it.
      describe "a level that gives an animal companion" do
        before(:each) do
          built('Ranger', 1)
          say('advance')
          say('advance/feat charclass=Animal Companion (Ranger)')
          choice = Pf2e.pending_feat_choices(fresh).keys.first
          type = ChargenOptions.choice_rows(fresh, choice, '').find { |row| row[:available] }[:name]
          run('choose_option', 'option' => choice, 'value' => type)
          @companions = fresh.pf2_companions
        end

        it "should keep its name out of a request until the level is finished, and say so" do
          outcome = run('name_companion', 'name' => 'Ash')

          expect(outcome.ok?).to be true
          expect(t(outcome.messages.last['key'], **CharState.symbolize(outcome.messages.last['args'])))
            .to eq t('pf2e.companion_name_set_level', :name => 'Ash')
          expect(Companion.job(fresh)).to be_nil
          expect(labels.last).to eq 'named your animal companion Ash'
        end

        it "should offer its name on the tab, as an optional pick" do
          creature = Companion.main(fresh)['type'].to_s.downcase

          expect(view[:companion_name]).to eq(label: t('pf2e.cg_web_companion_name_label', :creature => creature), value: nil,
                                              hint: t('pf2e.advance_web_companion_name_hint', :creature => creature))
          expect(view[:open].map { |one| one[:kind] }).to_not include 'companion'
          run('name_companion', 'name' => 'Ash')
          expect(view[:companion_name][:value]).to eq 'Ash'
        end

        it "should put the companion back as the level found it on reset" do
          run('name_companion', 'name' => 'Ash')
          say('advance/reset')

          expect(fresh.pf2_companions).to eq @companions
          expect(Companion.job(fresh)).to be_nil
        end
      end

      # The rule `Paths.current` works out a value by starts from the sheet for a value the sheet holds.
      describe "a value the sheet holds" do
        it "should keep a skill's rank in chargen, where effects aren't written yet" do
          @char = make('PathRank')
          AutoBuilder.new(@char).build_level_one('Wizard', option: 'Spell Substitution')
          rank = Paths.rank_number(Pf2eSkills.get_skill_prof(fresh, 'Arcana'))

          expect(rank).to be >= 1
          expect(Paths.current(fresh, 'system.skills.arcana.rank')).to eq rank
        end

        it "should keep a skill's rank while a level is open" do
          wizard_with_familiar
          rank = Paths.rank_number(Pf2eSkills.get_skill_prof(fresh, 'Arcana'))

          expect(Paths.current(fresh, 'system.skills.arcana.rank')).to eq rank
        end
      end
    end
  end
end
