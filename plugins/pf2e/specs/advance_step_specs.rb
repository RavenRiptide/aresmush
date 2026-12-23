require "plugin_test_loader"
require_relative "support/auto_builder"

module AresMUSH
  module Pf2e

    # The level-up commands through `ChargenStep`: `advance`, `advance/raise`, `advance/language`, `advance/feat`,
    # `advance/retrain`, `advance/reset`, and `advance/done` print what they always have, in the same order and
    # the same kind of line, and refuse in the same words. Each pick is one journal step named in words, and the
    # runner hands back the same lines with no client.
    describe "advancement commands through the step runner", :dbtest => true do

      # Every line a command sends, in order, with the kind of line it was.
      class AdvanceStepTranscript
        attr_reader :lines

        def initialize; @lines = []; end
        def logged_in?; true; end
        def screen_reader; false; end
        def char; nil; end
        def width; 80; end
        def to_s; "AdvanceStepTranscript"; end
        def emit_success(msg); @lines << [ :success, msg.to_s ]; end
        def emit_failure(msg); @lines << [ :failure, msg.to_s ]; end
        def emit_ooc(msg); @lines << [ :ooc, msg.to_s ]; end
        def emit(msg); @lines << [ :plain, msg.to_s ]; end
      end

      # What the commands printed before they went through the runner.
      LEVEL_TWO_OPENS = "You have a charclass feat to select.%r%%%bYou have a skill feat to select.".freeze
      BARBARIAN_SAID = [
        [ :success, "You select Barbarian Dedication as a class feat." ],
        [ :ooc, "Your archetype trains Athletics, which you already have or are gaining this level, so you get a skill training for a skill you are untrained in instead. Use '%xwadvance/raise skill%xn%xc' to train it." ],
        [ :ooc, "You have been granted the following feature(s) from your archetype: Rage" ],
        [ :ooc, "You need to make a specialty choice for Barbarian Archetype. Options: Animal, Dragon, Fury, Giant, Spirit, Superstition" ],
        [ :ooc, "You have added Barbarian Archetype to your archetypes list." ]
      ].freeze
      BARBARIAN_OWES = "You have a skill feat to select.%rYou have an untrained skill to raise.%rYou have an archetype specialty to select.".freeze
      NO_SUCH_FEAT = "I didn't find a feat named '%xwnothing like it%xn%xr' in my list. Check to be sure that you have the correct spelling.".freeze
      RENAMED_FEAT = "%xwPower Attack%xr was renamed %xwVicious Swing%xr in the Remaster. Look that name up instead.".freeze
      BOOSTS_SAID = [
        [ :success, "You select Strength, Dexterity, Constitution, Intelligence to raise." ],
        [ :ooc, "Since your Intelligence modifier has been raised to a higher number, you get training in a skill you aren't trained in and a language you don't know." ]
      ].freeze
      NO_SUCH_SKILL = "No skill named '%xwNothing%xn%xr' in the list of valid skills. See '%xwhelp skills%xn%xr' for a list of valid skills.%xn".freeze
      NO_SUCH_LANGUAGE = "There is no language called Nothing. Use `lang/info common` or `lang/info uncommon` to see the languages you can choose.".freeze
      RETRAIN_TOO_HIGH = "Bespell Strikes is a level 4 feat, and the slot is level 1. A retrain can't choose a feat they couldn't have chosen then.".freeze
      RETRAIN_NO_SUCH_FEAT = "I didn't find a feat named '%xwNothing Like It%xn%xr' in my list. Check to be sure that you have the correct spelling.".freeze

      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        allow(Jobs).to receive(:notify)
        allow(Login).to receive(:notify)

        @chars = []
      end

      after(:each) { @chars.each(&:delete) }

      def fresh
        Character[@char.id]
      end

      # What one command printed.
      def say(text)
        client = AdvanceStepTranscript.new
        cmd = Command.new(text)
        handler = AutoBuilder::PLUGINS.lazy.map { |name| (AresMUSH.const_get(name).get_cmd_handler(client, cmd, fresh) rescue nil) }.find { |h| h }

        raise "no handler for #{text}" unless handler

        handler.new(client, cmd, fresh).on_command
        client.lines
      end

      # What the runner handed back, as the lines a command would print from it.
      def lines_of(outcome)
        return [ [ :failure, t(outcome.key, **CharState.symbolize(outcome.args)) ] ] if outcome.err?

        kinds = { nil => :success, 'ooc' => :ooc, 'plain' => :plain, 'failure' => :failure }
        outcome.messages.map { |message| [ kinds.fetch(message['type']), t(message['key'], **CharState.symbolize(message['args'])) ] }
      end

      def labels
        DraftJournal.steps(fresh).map(&:action)
      end

      def builder_for(char)
        builder = AutoBuilder.new(char)
        builder.instance_variable_set(:@char, Character[char.id])
        builder
      end

      def resolve_level(char)
        builder = builder_for(char)
        6.times { break if builder.resolve_outstanding(:advance).zero? }
        builder
      end

      # An approved level 1 fighter with the XP for the next level, who can take Barbarian Dedication.
      def fighter(name = "AdvStep")
        @char = Character.create(:name => "#{name}#{rand(1000000)}")
        @chars << @char
        builder = AutoBuilder.new(@char)
        builder.build_level_one('Fighter')
        builder.advance_to(1)

        Ledger.write(fresh, :source_type => 'staff', :source_ref => 'spec', :effective_level => nil) do |txn|
          txn.grant('set_ability_score', 'ability' => 'Strength', 'to' => 16)
          txn.grant('set_ability_score', 'ability' => 'Constitution', 'to' => 14)
        end

        fresh
      end

      describe "advance" do
        before(:each) { fighter }

        it "should refuse a character who isn't approved" do
          @char = Character.create(:name => "Unapproved#{rand(1000000)}")
          @chars << @char

          expect(say('advance')).to eq [ [ :failure, t('pf2e.not_approved') ] ]
        end

        it "should say what the level opens, that it started, then show the review" do
          said = say('advance')

          expect(said.size).to eq 3
          expect(said[0]).to eq [ :ooc, LEVEL_TWO_OPENS ]
          expect(said[1]).to eq [ :success, t('pf2e.advance_started', :level => 2, :charclass => 'Fighter') ]
          expect(said[2]).to eq [ :plain, PF2AdvanceReviewTemplate.new(fresh, AdvanceStepTranscript.new).render ]
          expect(fresh.advancing).to be true
        end

        it "should refuse a second start" do
          say('advance')

          expect(say('advance')).to eq [ [ :failure, t('pf2e.already_advancing') ] ]
        end

        it "should not be a step that advance/undo takes back" do
          say('advance')

          expect(labels).to eq []
        end

        it "should hand back with no client what the command prints before the review" do
          outcome = ChargenStep.run(fresh, 'start_advancement').outcome

          expect(lines_of(outcome)).to eq [ [ :ooc, LEVEL_TWO_OPENS ],
                                            [ :success, t('pf2e.advance_started', :level => 2, :charclass => 'Fighter') ] ]
          expect(fresh.advancing).to be true
        end

        it "should refuse with no client in the words the command uses" do
          ChargenStep.run(fresh, 'start_advancement')

          outcome = ChargenStep.run(fresh, 'start_advancement').outcome

          expect(outcome.code).to eq :cannot_advance
          expect(outcome.key).to eq 'pf2e.already_advancing'
        end
      end

      describe "before a level-up starts" do
        before(:each) { fighter }

        [ 'advance/raise skill=Athletics', 'advance/language Kamin', 'advance/feat charclass=Toughness',
          'advance/retrain Toughness', 'advance/reset', 'advance/done' ].each do |text|
          it "should refuse #{text.split(' ').first}" do
            expect(say(text)).to eq [ [ :failure, t('pf2e.not_advancing') ] ]
          end
        end

        it "should refuse each row with no client" do
          [ [ 'advance_raise', { 'type' => 'skill', 'value' => 'Athletics' } ],
            [ 'advance_language', { 'language' => 'Kamin' } ],
            [ 'select_advance_feat', { 'type' => 'charclass', 'feat' => 'toughness' } ],
            [ 'retrain_feat', { 'feat' => 'Toughness' } ],
            [ 'reset_advancement', {} ],
            [ 'finish_advancement', {} ] ].each do |action, args|
            expect(ChargenStep.run(fresh, action, args).outcome.code).to eq(:not_advancing), action
          end
        end
      end

      describe "during level 2" do
        before(:each) do
          fighter
          say('advance')
        end

        it "should refuse a raise the level doesn't give" do
          expect(say('advance/raise skill=Athletics')).to eq [ [ :failure, t('pf2e.adv_not_an_option') ] ]
        end

        it "should refuse a language the level doesn't give" do
          expect(say('advance/language Kamin')).to eq [ [ :failure, t('pf2e.cannot_assign_type', :element => 'language') ] ]
        end

        describe "advance/feat" do
          it "should say the feat was selected, then what it gave" do
            expect(say('advance/feat charclass=Barbarian Dedication')).to eq BARBARIAN_SAID
          end

          it "should refuse a feat it can't find" do
            expect(say('advance/feat charclass=Nothing Like It')).to eq [ [ :failure, NO_SUCH_FEAT ] ]
          end

          it "should refuse a feat by its old name" do
            expect(say('advance/feat charclass=Power Attack')).to eq [ [ :failure, RENAMED_FEAT ] ]
          end

          it "should refuse a dedication to the character's own class" do
            expect(say('advance/feat charclass=Fighter Dedication')).to eq [ [ :failure, t('pf2e.does_not_qualify') ] ]
          end

          it "should refuse a second feat in a slot already filled" do
            say('advance/feat charclass=Barbarian Dedication')

            expect(say('advance/feat charclass=Sudden Charge')).to eq [ [ :failure, t('pf2e.no_free', :element => Slots.describe([ 'feats', 'charclass' ])) ] ]
          end

          it "should name the step in words, so advance/undo says what it took back" do
            say('advance/feat charclass=Barbarian Dedication')

            expect(labels).to eq [ 'selected Barbarian Dedication as your class feat' ]
            expect(say('advance/undo')).to eq [ [ :success, 'Taken back: selected Barbarian Dedication as your class feat.' ],
                                                [ :ooc, t('pf2e.draft_steps_left', :count => 0) ] ]
          end

          it "should record nothing for a refused feat" do
            say('advance/feat charclass=Fighter Dedication')

            expect(labels).to eq []
          end

          it "should hand back with no client what the command prints" do
            outcome = ChargenStep.run(fresh, 'select_advance_feat', 'type' => 'charclass', 'feat' => 'barbarian dedication').outcome

            expect(lines_of(outcome)).to eq BARBARIAN_SAID
            expect(labels).to eq [ 'selected Barbarian Dedication as your class feat' ]
          end
        end

        it "should refuse a retrain the level doesn't owe" do
          expect(say('advance/retrain Toughness')).to eq [ [ :failure, t('pf2e.retrain_none_owed') ] ]
        end

        describe "advance/done" do
          it "should name what's left to choose" do
            say('advance/feat charclass=Barbarian Dedication')

            expect(say('advance/done')).to eq [ [ :failure, BARBARIAN_OWES ] ]
            expect(fresh.advancing).to be true
          end

          it "should refuse with no client in the words the command uses" do
            say('advance/feat charclass=Barbarian Dedication')

            expect(lines_of(ChargenStep.run(fresh, 'finish_advancement').outcome)).to eq [ [ :failure, BARBARIAN_OWES ] ]
          end

          it "should finish the level" do
            resolve_level(fresh)

            expect(say('advance/done')).to eq [ [ :success, t('pf2e.advance_done') ] ]
            expect(fresh.pf2_level).to eq 2
            expect(fresh.advancing).to be false
          end

          it "should finish the level with no client" do
            resolve_level(fresh)

            expect(lines_of(ChargenStep.run(fresh, 'finish_advancement').outcome)).to eq [ [ :success, t('pf2e.advance_done') ] ]
            expect(fresh.pf2_level).to eq 2
            expect(DraftJournal.steps(fresh)).to be_empty
          end

          # A familiar or companion the level gave waits for staff, and finishing the level says so.
          describe "with approvals to open" do
            before(:each) do
              allow(Familiar).to receive(:after_level!).and_return('Your familiar waits for staff.')
              allow(Companion).to receive(:after_level!).and_return('Your companion waits for staff.')
              resolve_level(fresh)
            end

            def finished
              [ [ :success, t('pf2e.advance_done') ], [ :ooc, 'Your familiar waits for staff.' ], [ :ooc, 'Your companion waits for staff.' ] ]
            end

            it "should say so after saying the level is done" do
              expect(say('advance/done')).to eq finished
            end

            it "should hand them back with no client" do
              expect(lines_of(ChargenStep.run(fresh, 'finish_advancement').outcome)).to eq finished
            end
          end
        end

        describe "advance/reset" do
          it "should say it backed out, and leave nothing to take back" do
            say('advance/feat charclass=Barbarian Dedication')

            expect(say('advance/reset')).to eq [ [ :success, t('pf2e.adv_reset_ok') ] ]
            expect(fresh.advancing).to be false
            expect(fresh.pf2_advancement).to be_blank
            expect(labels).to eq []
          end

          it "should back out with no client" do
            say('advance/feat charclass=Barbarian Dedication')

            expect(lines_of(ChargenStep.run(fresh, 'reset_advancement').outcome)).to eq [ [ :success, t('pf2e.adv_reset_ok') ] ]
            expect(fresh.advancing).to be false
            expect(labels).to eq []
          end
        end
      end

      # Level 5 gives a fighter four attribute boosts and a skill increase. Boosting Intelligence from 14
      # opens a skill and a language as well.
      describe "during level 5" do
        before(:each) do
          @char = Character.create(:name => "AdvFive#{rand(1000000)}")
          @chars << @char
          AutoBuilder.new(@char).build('Fighter', 4)
          say('advance')
        end

        def new_language
          known = DraftSheet.of(fresh).languages.map(&:downcase)
          Advancement::Languages.available(CharState.of(fresh)).find { |name| !known.include?(name.downcase) }
        end

        describe "advance/raise" do
          it "should refuse fewer than four boosts" do
            expect(say('advance/raise attributes=Strength Dexterity')).to eq [ [ :failure, t('pf2e.adv_ability_boost_count') ] ]
          end

          it "should say which attributes it raised, and what Intelligence opened" do
            expect(say('advance/raise attributes=strength dexterity constitution intelligence')).to eq BOOSTS_SAID
          end

          it "should refuse a skill it doesn't know" do
            expect(say('advance/raise skill=Nothing')).to eq [ [ :failure, NO_SUCH_SKILL ] ]
          end

          it "should say which skill it raised" do
            expect(say('advance/raise skill=athletics')).to eq [ [ :success, "You select Athletics to raise." ] ]
          end

          it "should name each step in words, so advance/undo says what it took back" do
            say('advance/raise attributes=strength dexterity constitution intelligence')
            say('advance/raise skill=athletics')

            expect(labels).to eq [ 'chose Strength, Dexterity, Constitution, and Intelligence for your attribute boosts',
                                   'chose Athletics for your skill increase' ]
            expect(say('advance/undo').first).to eq [ :success, 'Taken back: chose Athletics for your skill increase.' ]
            expect(say('advance/undo').first).to eq [ :success, 'Taken back: chose Strength, Dexterity, Constitution, and Intelligence for your attribute boosts.' ]
          end

          it "should record nothing for a refused raise" do
            say('advance/raise skill=Nothing')

            expect(labels).to eq []
          end

          it "should hand back with no client what the command prints" do
            outcome = ChargenStep.run(fresh, 'advance_raise', 'type' => 'attributes', 'value' => 'strength dexterity constitution intelligence').outcome

            expect(lines_of(outcome)).to eq BOOSTS_SAID
            expect(lines_of(ChargenStep.run(fresh, 'advance_raise', 'type' => 'skill', 'value' => 'athletics').outcome))
              .to eq [ [ :success, "You select Athletics to raise." ] ]
          end
        end

        describe "advance/language" do
          before(:each) { say('advance/raise attributes=strength dexterity constitution intelligence') }

          it "should refuse a language that doesn't exist" do
            expect(say('advance/language Nothing')).to eq [ [ :failure, NO_SUCH_LANGUAGE ] ]
          end

          it "should refuse a language the character knows" do
            expect(say('advance/language Kamin')).to eq [ [ :failure, t('pf2e.already_knows_language', :language => 'Kamin') ] ]
          end

          it "should say the language was added, and name the step in words" do
            language = new_language

            expect(say("advance/language #{language.downcase}")).to eq [ [ :success, t('pf2e.add_ok', :item => language, :list => 'languages') ] ]
            expect(labels.last).to eq "added #{language} to your languages"
            expect(say('advance/undo').first).to eq [ :success, "Taken back: added #{language} to your languages." ]
          end

          it "should hand back with no client what the command prints" do
            language = new_language
            outcome = ChargenStep.run(fresh, 'advance_language', 'language' => language).outcome

            expect(lines_of(outcome)).to eq [ [ :success, t('pf2e.add_ok', :item => language, :list => 'languages') ] ]
          end
        end
      end

      # A human wizard whose Familiar came from Natural Ambition takes Witch Dedication, and owes a retrain of
      # Familiar in that level.
      describe "advance/retrain" do
        before(:each) do
          @char = Character.create(:name => "AdvWiz#{rand(1000000)}")
          @chars << @char
          builder = AutoBuilder.new(@char)
          builder.prefer.merge!('ancestry' => 'Natural Ambition', 'Natural Ambition' => 'Familiar')
          builder.build_level_one('Wizard', ancestry: 'Human', heritage: 'Skilled', option: 'Spell Substitution')

          Roles.add_role(fresh, 'approved')
          Ledger.commit_chargen!(fresh)
          builder_for(fresh).settle_familiar
          Pf2e.award_xp(fresh, 3000, 'spec', 'level')

          say('advance')
          say('advance/feat charclass=Witch Dedication')
        end

        it "should refuse a replacement above the old feat's level" do
          expect(say('advance/retrain Bespell Strikes')).to eq [ [ :failure, RETRAIN_TOO_HIGH ] ]
        end

        it "should refuse a feat it can't find" do
          expect(say('advance/retrain Nothing Like It')).to eq [ [ :failure, RETRAIN_NO_SUCH_FEAT ] ]
        end

        it "should say what it retrained, and name the step in words" do
          expect(say('advance/retrain Reach Spell')).to eq [ [ :success, t('pf2e.retrain_chosen', :old => 'Familiar', :new => 'Reach Spell') ] ]
          expect(labels.last).to eq 'retrained Familiar into Reach Spell'
          expect(say('advance/undo').first).to eq [ :success, 'Taken back: retrained Familiar into Reach Spell.' ]
        end

        it "should hand back with no client what the command prints" do
          outcome = ChargenStep.run(fresh, 'retrain_feat', 'feat' => 'Reach Spell').outcome

          expect(lines_of(outcome)).to eq [ [ :success, t('pf2e.retrain_chosen', :old => 'Familiar', :new => 'Reach Spell') ] ]
          expect(labels.last).to eq 'retrained Familiar into Reach Spell'
        end
      end
    end
  end
end
