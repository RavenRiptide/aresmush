require "plugin_test_loader"
require_relative "support/auto_builder"

module AresMUSH
  module Pf2e

    # Feats and feat choices through `ChargenStep`: `cg/feat` and `cg/option` print what they always have and
    # refuse in the same words, each pick is one journal step named in words, and the runner hands back the
    # same messages with no client. `advance/option` goes through the same door during a level-up.
    describe "chargen feat picks", :dbtest => true do

      # What the two commands printed before they went through the runner.
      KHAZADI_LORE_SAID = [
        "This feat grants the skill Khazad Lore.",
        "Your background grants you Additional Lore, with Khazad Lore already chosen for it.",
        "You are already trained in Crafting and Religion, so this feat gives you 2 free skills to assign instead. Your skills have been unlocked. Assign them using '%xwskill/set free=<skill>%xn%xc', then enter '%xwcommit featskills%xn%xc' to lock your skills again. You must do this before you can take another feat."
      ].freeze
      VOICE_OF_NATURE_SAID = [].freeze

      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        allow(Jobs).to receive(:notify)
        allow(Login).to receive(:notify)

        @chars = []
      end

      after(:each) { @chars.each(&:delete) }

      def start(name)
        char = Character.create(:name => "#{name}#{rand(1000000)}")
        @chars << char
        char.update(:chargen_stage => 4)
        Pf2eAbilities.factory_default(char)
        Pf2eSkills.factory_default(char)
        Character[char.id]
      end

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

      # A Khazad druid of the animal order with an Acolyte background, who trains Religion, standing at step 4.
      def to_feats(name = "Feat")
        @char = start(name)
        @builder = AutoBuilder.new(@char)

        [ 'ancestry=Khazad', 'heritage=Forge', 'background=Acolyte', 'charclass=Druid', 'alignment=BL',
          'specialize=Animal' ].each { |pick| run "cg/set #{pick}" }
        run "commit info"
        @builder.assign_boosts
        run "commit attributes"
        fill_skills_and_languages
        run "commit skills"

        expect(@builder.failures).to eq []
        expect(reread.pf2_skills_locked).to be true
      end

      # Step 3's open skills and languages, and nothing on step 4.
      def fill_skills_and_languages
        Array(reread.pf2_to_assign['open skills']).count('open').times do
          skill = reread.skills.to_a.sort_by(&:name).find { |one| one.prof_level == 'untrained' && !Pf2e.lore_skill?(one.name) }.name
          run "skill/set free=#{skill}"
        end

        Array(reread.pf2_to_assign['open languages']).count('open').times do
          held = DraftSheet.of(reread).languages
          run "lang/set #{Chargen::Languages.selectable(CharState.of(reread)).find { |name| !held.include?(name) }}"
        end
      end

      describe "cg/feat" do
        before(:each) { to_feats }

        it "should say the feat was added, then what it gave" do
          run "cg/feat ancestry=Khazadi Lore"

          expect(@builder.failures).to eq []
          expect(@builder.client.successes).to eq [ t('pf2e.feat_set_ok', :name => 'Khazadi Lore', :type => 'ancestry') ]
          expect(@builder.client.oocs).to eq KHAZADI_LORE_SAID
          expect(DraftSheet.of(reread).feat_names).to include 'KHAZADI LORE'
        end

        it "should reopen a skill the feat gave that the character already had" do
          run "cg/feat ancestry=Khazadi Lore"

          expect(reread.pf2_skills_locked).to be false
          expect(Array(reread.pf2_to_assign['open skills'])).to include 'open'
        end

        it "should refuse another feat until the reopened skill is locked in again" do
          run "cg/feat ancestry=Khazadi Lore"
          run "cg/feat general=Toughness"

          expect(@builder.failures).to eq [ t('pf2e.lock_skills_first') ]
        end

        it "should refuse a feat before the skills are locked in" do
          @char = start("Early")
          @builder = AutoBuilder.new(@char)
          run "cg/set ancestry=Khazad"
          run "cg/feat ancestry=Khazadi Lore"

          expect(@builder.failures).to eq [ t('pf2e.lock_skills_first') ]
        end

        it "should refuse a feat it can't find" do
          run "cg/feat ancestry=Nothing Like It"

          expect(@builder.failures).to eq [ Pf2e.feat_lookup_failure('NOTHING LIKE IT', Pf2e.get_feat_details('NOTHING LIKE IT')) ]
        end

        it "should refuse a feat whose prerequisites aren't met" do
          run "cg/feat ancestry=Angelkin"

          expect(@builder.failures).to eq [ t('pf2e.does_not_qualify') ]
        end

        it "should refuse a second feat in a slot already filled" do
          run "cg/feat ancestry=Khazadi Doughtiness"
          run "cg/feat ancestry=Rock Runner"

          expect(@builder.failures.size).to eq 1
          expect(@builder.failures.first).to eq t('pf2e.no_free', :element => Slots.describe([ 'feats', 'ancestry' ]))
        end

        it "should name the step in words, so cg/undo says what it took back" do
          run "cg/feat ancestry=Khazadi Doughtiness"

          expect(labels.last).to eq 'selected Khazadi Doughtiness as your ancestry feat'

          run "cg/undo"

          expect(@builder.client.successes).to eq [ 'Taken back: selected Khazadi Doughtiness as your ancestry feat.' ]
          expect(DraftSheet.of(reread).feat_names).to_not include 'KHAZADI DOUGHTINESS'
        end

        it "should record nothing for a refused feat" do
          before = labels
          run "cg/feat ancestry=Angelkin"

          expect(labels).to eq before
        end

        it "should hand back with no client what the command prints" do
          run "cg/feat ancestry=Khazadi Lore"
          printed = @builder.client.successes + @builder.client.oocs

          to_feats("Quiet")
          result = ChargenStep.run(reread, 'select_feat', 'type' => 'ancestry', 'feat' => 'Khazadi Lore')

          expect(result.outcome.ok?).to be true
          expect(result.outcome.messages.map { |message| t(message['key'], **CharState.symbolize(message['args'])) }).to eq printed
        end
      end

      describe "cg/option" do
        before(:each) { to_feats }

        it "should say the choice was set, then what it gave" do
          run "cg/option Voice of Nature=Animal Empathy"

          expect(@builder.failures).to eq []
          expect(@builder.client.successes).to eq [ t('pf2e.choice_resolved', :choice => 'Voice of Nature', :value => 'Animal Empathy') ]
          expect(@builder.client.oocs).to eq VOICE_OF_NATURE_SAID
        end

        it "should refuse an option the choice doesn't offer" do
          run "cg/option Voice of Nature=Toughness"

          block = Pf2e.validate_feat_choice(reread, 'Voice of Nature')[1]
          expect(@builder.failures).to eq [ Pf2e.describe_bad_choice_option(reread, 'Voice of Nature', block) ]
        end

        it "should refuse a choice the character doesn't have" do
          run "cg/option Nothing Like It=Wolf"

          expect(@builder.failures).to eq [ t('pf2e.no_such_choice', :choice => 'Nothing Like It') ]
        end

        it "should refuse a source it doesn't know" do
          run "cg/option spell/Voice of Nature=Animal Empathy"

          expect(@builder.failures).to eq [ t('pf2e.bad_element', :invalid => 'spell', :options => 'feat, charclass') ]
        end

        it "should name the step in words, so cg/undo says what it took back" do
          run "cg/option Animal Companion=Wolf"

          expect(labels.last).to eq 'chose Wolf for Animal Companion'

          run "cg/undo"

          expect(@builder.client.successes).to eq [ 'Taken back: chose Wolf for Animal Companion.' ]
          expect(Pf2e.pending_feat_choices(reread)['Animal Companion']).to eq [ 'open' ]
        end

        it "should hand back with no client what the command prints" do
          run "cg/option Voice of Nature=Animal Empathy"
          printed = @builder.client.successes + @builder.client.oocs

          to_feats("Quiet")
          result = ChargenStep.run(reread, 'choose_option', 'option' => 'Voice of Nature', 'value' => 'Animal Empathy')

          expect(result.outcome.ok?).to be true
          expect(result.outcome.messages.map { |message| t(message['key'], **CharState.symbolize(message['args'])) }).to eq printed
        end
      end

      # Order Explorer's choice, made during a level-up, is staged for advance/done as before.
      describe "advance/option" do
        before(:each) do
          @char = Character.create(:name => "Storm#{rand(1000000)}")
          @chars << @char
          @builder = AutoBuilder.new(@char)
          @builder.build_level_one('Druid', specialty: 'Storm')

          Roles.add_role(reread, 'approved')
          Ledger.commit_chargen!(reread)
          @char = reread
          @builder.instance_variable_set(:@char, @char)

          Pf2e.award_xp(@char, 2000, 'spec', 'level')
          run 'advance'
          run 'advance/feat charclass=Order Explorer'
        end

        it "should stage the choice and name the step in words" do
          run 'advance/option Order Explorer=Animal'

          expect(@builder.failures).to eq []
          expect(@builder.client.successes.first).to eq t('pf2e.choice_resolved', :choice => 'Order Explorer', :value => 'Animal')
          expect(labels.last).to eq 'chose Animal for Order Explorer'
        end

        it "should say what advance/undo took back" do
          run 'advance/option Order Explorer=Animal'
          run 'advance/undo'

          expect(@builder.failures).to eq []
          expect(@builder.client.successes).to eq [ 'Taken back: chose Animal for Order Explorer.' ]
          expect(Pf2e.pending_feat_choices(reread)['Order Explorer']).to eq [ 'open' ]
        end
      end
    end
  end
end
