require "plugin_test_loader"
require_relative "support/auto_builder"

module AresMUSH
  module Pf2e

    # A specific familiar after staff approve the familiar. Making an ordinary familiar a specific one, and the
    # choices a specific familiar asks for, need no staff. Switching from the approved specific familiar to another,
    # or back to an ordinary familiar, goes to staff in a request flagged as a switch, since changing a specific
    # familiar ordinarily means losing the familiar.
    describe "a specific familiar after approval", :dbtest => true do

      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        allow(Jobs).to receive(:notify)
        allow(Login).to receive(:notify)

        @staff = Character.create(:name => "Boss#{rand(1000000)}")
        @char = Character.create(:name => "Morwen#{rand(1000000)}")
        @combat = Pf2eCombat.create(:character => @char, :key_abil => 'Intelligence', :perception => 'trained',
                                    :armor_prof => { 'unarmored' => 'trained' })
        @char.update(:combat => @combat, :pf2_conditions => {}, :pf2_traits => [], :pf2_derived => {},
                     :pf2_lang => [ 'Kamin' ])
        @abilities = Pf2e::ABILITIES.map { |name| Pf2eAbilities.create(:character => @char, :name => name, :base_val => 14) }
        @char.update(:pf2_base_info => { 'charclass' => 'Witch', 'specialize' => 'Night' }, :pf2_level => 6,
                     :pf2_feats => { 'charclass' => [ 'Enhanced Familiar' ] },
                     :pf2_features => { 'charclass_features' => [ 'Familiar' ] })
        Paths.apply_all!(char)
        Roles.add_role(char, 'approved')
      end

      after(:each) do
        Familiar.job(char)&.delete
        @abilities.each(&:delete)
        @combat.delete
        @char.delete
        @staff.delete
      end

      def char
        Character[@char.id]
      end

      def run(action, args)
        ChargenStep.run(char, action, args).outcome
      end

      def said(outcome)
        outcome.messages.map { |message| t(message['key'], **CharState.symbolize(message['args'])) }
      end

      # An approved familiar: ordinary, or the specific familiar given with its choices.
      def approved(specific = nil, choices = {})
        held = { 'pending' => { 'name' => 'Whisk', 'species' => 'fox', 'form' => 'land', 'specific' => specific,
                                'choices' => choices.empty? ? nil : choices }.compact }
        char.update(:pf2_familiar => held)
        raise 'not approved' unless Familiar.approve!(char, :by => @staff, :close => false).ok?
      end

      describe "an ordinary familiar made a specific familiar" do
        before(:each) { approved }

        it "should take effect at once, with no request" do
          outcome = run('choose_specific_familiar', 'name' => 'Pipefox')

          expect(outcome.ok?).to be true
          expect(Familiar.approved_record(char)['specific']).to eq 'Pipefox'
          expect(Familiar.record(char)['pending']).to be_nil
          expect(Familiar.job(char)).to be_nil
          expect(said(outcome)).to include t('pf2e.familiar_specific_set', :name => 'Pipefox')
        end

        it "should take its choices at once too" do
          run('choose_specific_familiar', 'name' => 'Pipefox')
          run('make_familiar_choice', 'choice' => 'skill', 'answer' => 'Arcana')

          expect(Familiar.approved_record(char)['choices']).to eq('skill' => 'Arcana')
          expect(Familiar.job(char)).to be_nil
        end

        it "should add it to a request already open, so approving that request keeps it" do
          run('set_familiar_detail', 'field' => 'name', 'value' => 'Inky')
          request = Familiar.job(char)
          run('choose_specific_familiar', 'name' => 'Pipefox')

          expect(Familiar.approved_record(char)['specific']).to eq 'Pipefox'
          expect(Familiar.record(char)['pending']['specific']).to eq 'Pipefox'
          expect(Familiar.job(char).id).to eq request.id
        end
      end

      describe "an approved specific familiar's choices" do
        before(:each) { approved('Pipefox', 'skill' => 'Arcana', 'language' => 'Myrrish') }

        it "should change with no request" do
          run('make_familiar_choice', 'choice' => 'skill', 'answer' => 'Nature')

          expect(Familiar.approved_record(char)['choices']).to eq('skill' => 'Nature', 'language' => 'Myrrish')
          expect(Familiar.job(char)).to be_nil
        end
      end

      describe "a switch from the approved specific familiar" do
        before(:each) { approved('Poppet') }

        it "should go to staff in a request flagged as a switch, keeping the approved one in force" do
          outcome = run('choose_specific_familiar', 'name' => 'Pipefox')
          request = Familiar.job(char)

          expect(request).not_to be_nil
          expect(Familiar.approved_record(char)['specific']).to eq 'Poppet'
          expect(Familiar.details(char)['specific']).to eq 'Pipefox'
          expect(request.job_replies.map(&:message))
            .to include t('pf2e.familiar_specific_switch_comment', :old => 'Poppet', :new => 'Pipefox')
          expect(said(outcome))
            .to include t('pf2e.familiar_specific_switch_request', :old => 'Poppet', :new => 'Pipefox', :number => request.id)
        end

        it "should count going back to an ordinary familiar as a switch" do
          run('choose_specific_familiar', 'name' => 'none')

          expect(Familiar.job(char)).not_to be_nil
          expect(Familiar.approved_record(char)['specific']).to eq 'Poppet'
        end

        it "should send the new familiar's choices to the same request" do
          run('choose_specific_familiar', 'name' => 'Pipefox')
          run('make_familiar_choice', 'choice' => 'skill', 'answer' => 'Arcana')

          expect(Familiar.details(char)['choices']).to eq('skill' => 'Arcana')
          expect(Familiar.approved_record(char)['choices']).to be_nil
        end
      end
    end
  end
end
