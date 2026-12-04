require "plugin_test_loader"
require_relative "support/auto_builder"

module AresMUSH
  module Pf2e

    # A familiar's details and picks, and an animal companion's name, through `ChargenStep`. In chargen each is
    # one journal step named in words, so `cg/undo` takes it back; the commands print what they always have.
    # After approval nothing is journaled, and the change goes to staff in a request as before.
    describe "chargen familiar and companion picks", :dbtest => true do

      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        allow(Jobs).to receive(:notify)
        allow(Login).to receive(:notify)

        @chars = []
      end

      after(:each) { @chars.each(&:delete) }

      def reread
        Character[@char.id]
      end

      def run(text)
        @builder.clear
        @builder.run(text)
        @char = reread
      end

      def labels
        DraftJournal.steps(reread).map(&:action)
      end

      def to_feats(charclass, name: charclass, **options)
        @char = Character.create(:name => "#{name}#{rand(1000000)}")
        @chars << @char
        @builder = AutoBuilder.new(@char)
        @builder.build_level_one(charclass, stop_at_feats: true, **options)
        @char = reread

        expect(@builder.failures).to eq []
      end

      def approve
        Roles.add_role(reread, 'approved')
        Ledger.commit_chargen!(reread)
        @char = reread
        @builder.instance_variable_set(:@char, @char)
      end

      def said(outcome)
        outcome.messages.map { |message| t(message['key'], **CharState.symbolize(message['args'])) }
      end

      def waits
        t('pf2e.familiar_waits_app')
      end

      describe "a witch's familiar" do
        before(:each) { to_feats('Witch') }

        it "should say the detail was set, as before" do
          run 'familiar/name Smudge'

          expect(@builder.failures).to eq []
          expect(@builder.client.successes).to eq [ t('pf2e.familiar_detail_set', :field => 'name', :value => 'Smudge') ]
          expect(Familiar.details(reread)['name']).to eq 'Smudge'
        end

        it "should name each detail's step in words, so cg/undo takes it back" do
          run 'familiar/name Smudge'
          run 'familiar/species black cat'
          run 'familiar/form land'

          expect(labels.last(3)).to eq [ "set your familiar's name to Smudge", "set your familiar's species to black cat",
                                         "set your familiar's form to land" ]

          run 'cg/undo'

          expect(@builder.failures).to eq []
          expect(@builder.client.successes).to eq [ "Taken back: set your familiar's form to land." ]
          expect(Familiar.details(reread)['form']).to be_blank
          expect(Familiar.details(reread)['species']).to eq 'black cat'
        end

        it "should refuse a bad name in its own words and record nothing" do
          before = labels
          run 'familiar/name Smudge%r%rInky'

          expect(@builder.failures).to eq [ t('pf2e.familiar_name_chars') ]
          expect(labels).to eq before
        end

        it "should make a specific familiar, and name the step in words" do
          run 'familiar/specific Poppet'

          expect(@builder.failures).to eq []
          expect(@builder.client.successes).to eq [ "#{t('pf2e.familiar_specific_set', :name => 'Poppet')} #{waits}" ]
          expect(labels.last).to eq 'chose Poppet as your specific familiar'

          run 'familiar/specific none'

          expect(@builder.client.successes).to eq [ "#{t('pf2e.familiar_specific_cleared')} #{waits}" ]
          expect(labels.last).to eq 'made your familiar no longer a specific familiar'
        end

        it "should name a choice its specific familiar asks for" do
          Familiar.change!(reread, 'spec') { |pending| pending['specific'] = 'Pipefox' }
          @char = reread
          @builder.instance_variable_set(:@char, @char)
          run 'familiar/choose skill=Arcana'

          label = t('pf2e.familiar_choice_skilled')
          expect(@builder.failures).to eq []
          expect(@builder.client.successes).to eq [ "#{t('pf2e.familiar_choice_set', :label => label, :answer => 'Arcana')} #{waits}" ]
          expect(labels.last).to eq "chose Arcana as your familiar's #{label}"
        end

        it "should hand back with no client what the command prints" do
          run 'familiar/name Smudge'
          printed = @builder.client.successes

          to_feats('Witch', name: 'Quiet')
          result = ChargenStep.run(reread, 'set_familiar_detail', 'field' => 'name', 'value' => 'Smudge')

          expect(result.outcome.ok?).to be true
          expect(said(result.outcome)).to eq printed
        end

        describe "after approval" do
          before(:each) do
            approve
            Familiar.approve_with_app!(@char)
            @char = reread
            @builder.instance_variable_set(:@char, @char)
          end

          it "should send the change to staff in a request, and journal nothing" do
            before = labels
            run 'familiar/name Inky'

            request = Familiar.job(reread)
            expect(@builder.failures).to eq []
            expect(request).to_not be_nil
            expect(@builder.client.successes).to eq [ t('pf2e.familiar_detail_set_request', :field => 'name', :value => 'Inky', :number => request.id) ]
            expect(labels).to eq before
          end
        end
      end

      describe "a pet" do
        before(:each) do
          to_feats('Fighter', name: 'Petty', ancestry: 'Human', heritage: 'Versatile')
          run 'cg/feat general=Pet'
          expect(@builder.failures).to eq []
        end

        it "should call a pet a pet in the step's words" do
          run 'familiar/name Pip'

          expect(labels.last).to eq "set your pet's name to Pip"
        end

        it "should set its two abilities, as before, and name the step in words" do
          run 'familiar/pet Tough, Scent'

          abilities = Familiar.abilities_text(Familiar.details(reread)['pet_abilities'])
          expect(@builder.failures).to eq []
          expect(@builder.client.successes).to eq [ "#{t('pf2e.familiar_pet_set', :abilities => abilities)} #{waits}" ]
          expect(labels.last).to eq "chose #{abilities} as your pet's abilities"
        end
      end

      it "should refuse a familiar's detail to a character with none" do
        to_feats('Fighter', name: 'Lone')
        run 'familiar/name Smudge'

        expect(@builder.failures).to eq [ t('pf2e.familiar_none_yours') ]
      end

      describe "an animal companion" do
        before(:each) do
          to_feats('Druid', specialty: 'Animal')
          run 'cg/option Animal Companion=Wolf'
          expect(@builder.failures).to eq []
        end

        it "should say the companion was named, as before, and name the step in words" do
          run 'companion/name Ash'

          expect(@builder.failures).to eq []
          expect(@builder.client.successes).to eq [ t('pf2e.companion_name_set', :name => 'Ash') ]
          expect(labels.last).to eq 'named your animal companion Ash'

          run 'cg/undo'

          expect(@builder.client.successes).to eq [ 'Taken back: named your animal companion Ash.' ]
          expect(Companion.unfinished_name?(reread)).to be true
        end

        it "should refuse a bad name in its own words" do
          run 'companion/name Ash Grey'

          expect(@builder.failures).to eq [ t('pf2e.companion_name_chars') ]
        end

        it "should hand back with no client what the command prints" do
          run 'companion/name Ash'
          printed = @builder.client.successes

          to_feats('Druid', name: 'Quiet', specialty: 'Animal')
          run 'cg/option Animal Companion=Wolf'
          result = ChargenStep.run(reread, 'name_companion', 'name' => 'Ash')

          expect(said(result.outcome)).to eq printed
        end

        it "should send a new name to staff in a request after approval, and journal nothing" do
          approve
          before = labels
          run 'companion/name Ember'

          expect(@builder.failures).to eq []
          expect(@builder.client.successes.first).to start_with t('pf2e.companion_name_set_request', :name => 'Ember', :number => 0).split('(').first
          expect(labels).to eq before
        end
      end

      it "should refuse a companion's name to a character with none" do
        to_feats('Witch', name: 'Lone')
        run 'companion/name Ash'

        expect(@builder.failures).to eq [ t('pf2e.companion_none_yours') ]
      end
    end
  end
end
