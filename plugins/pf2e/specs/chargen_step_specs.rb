require "plugin_test_loader"
require_relative "support/auto_builder"

module AresMUSH
  module Pf2e

    # Chargen picks through `ChargenStep`, the one door the commands and the portal share: the same
    # refusals, a journal step for every pick with words saying what it chose, and a commit that reports
    # its setup as a list rather than printing it.
    describe ChargenStep, :dbtest => true do

      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        @chars = []
        @char = start("Step")
        @builder = AutoBuilder.new(@char)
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

      PICKS = [ 'ancestry=Khazad', 'heritage=Forge', 'background=Acolyte', 'charclass=Druid', 'alignment=BL',
                'specialize=Animal' ].freeze

      def choose_info
        PICKS.each { |pick| run "cg/set #{pick}" }
      end

      def to_skills
        choose_info
        run "commit info"
        @builder.assign_boosts
        run "commit attributes"
      end

      def labels
        DraftJournal.steps(reread).map(&:action)
      end

      def untrained_skill
        skip "no free skill for this build" unless Array(reread.pf2_to_assign['open skills']).include?('open')

        reread.skills.to_a.find { |skill| skill.prof_level == 'untrained' && !Pf2e.lore_skill?(skill.name) }.name
      end

      describe "committing a stage" do
        it "should print the commit's notices in the game, then its message" do
          choose_info
          run "commit info"

          expect(@builder.failures).to eq []
          expect(@builder.client.oocs).to include 'Setting up your abilities...', 'Calculating HP...'
          expect(@builder.client.oocs.join(' ')).to include 'Voice of Nature'
          expect(@builder.client.successes.last).to eq t('pf2e.chargen_committed')
        end

        it "should commit with no client, handing back what the command prints" do
          choose_info
          run "commit info"
          printed = @builder.client.oocs

          other = start("Quiet")
          builder = AutoBuilder.new(other)
          PICKS.each { |pick| builder.run("cg/set #{pick}") }

          result = ChargenStep.run(Character[other.id], 'commit_stage', 'stage' => 'info')

          expect(result.outcome.ok?).to be true
          expect(result.notices.map { |entry| entry['text'] }).to eq printed
          expect(Character[other.id].pf2_baseinfo_locked).to be true
        end

        it "should mark which notices are progress, and name the choices the commit opened" do
          choose_info

          result = ChargenStep.run(reread, 'commit_stage', 'stage' => 'info')
          kinds = result.notices.map { |entry| entry['kind'] }

          expect(kinds).to include 'progress'
          expect(result.notices.find { |entry| entry['kind'] == 'choices' }['options']).to include 'Voice of Nature'
        end

        it "should refuse an unfinished stage with the same words as before" do
          run "cg/set ancestry=Khazad"
          run "commit info"

          expect(@builder.failures.last).to start_with 'Commit info failed.'
          expect(reread.pf2_baseinfo_locked).to_not be true
        end
      end

      describe "refusing" do
        it "should refuse basic information once it's locked" do
          choose_info
          run "commit info"
          run "cg/set background=Acolyte"

          expect(@builder.failures.last).to eq t('pf2e.cg_options_locked')
        end

        it "should refuse a skill before the attributes are locked" do
          choose_info
          run "skill/set free=Arcana"

          expect(@builder.failures.last).to eq t('pf2e.lock_abil_first')
        end

        it "should refuse a language before the attributes are locked" do
          choose_info
          run "lang/set Silya"

          expect(@builder.failures.last).to eq t('pf2e.lock_abil_first')
        end

        it "should refuse a boost once the attributes are locked" do
          to_skills
          run "boost/set free=Strength"

          expect(@builder.failures.last).to eq t('pf2e.cg_abilities_locked')
        end

        it "should refuse a pick the runner has no row for, such as a full reset" do
          result = ChargenStep.run(reread, 'reset_chargen', {})

          expect(result.outcome.code).to eq :unknown_action
        end

        it "should record nothing for a refused pick" do
          choose_info
          before = labels
          run "skill/set free=Arcana"

          expect(labels).to eq before
        end
      end

      describe "the journal" do
        it "should say in words what each step chose" do
          choose_info
          run "commit info"

          expect(labels).to eq [ 'set your ancestry to Khazad', 'set your heritage to Forge',
                                 'set your background to Acolyte', 'set your class to Druid', 'set your alignment to BL',
                                 'set your order to Animal', 'locked in your basic information' ]
        end

        it "should name a boost by where it came from" do
          choose_info
          run "commit info"
          run "boost/set free=Strength"

          expect(labels.last).to eq 'set a free boost to Strength'
        end

        it "should say what cg/undo took back" do
          choose_info
          run "cg/undo"

          expect(@builder.client.successes).to eq [ 'Taken back: set your order to Animal.' ]
          expect(reread.pf2_base_info['specialize']).to be_blank
        end

        it "should name the stage cg/restore went back to" do
          choose_info
          run "commit info"
          run "cg/restore info"

          expect(labels.last).to eq 'went back to your basic information'
          expect(reread.pf2_baseinfo_locked).to_not be true
        end

        it "should record a skill pick, so cg/undo takes it back" do
          to_skills
          skill = untrained_skill
          run "skill/set free=#{skill}"

          expect(labels.last).to eq "added #{skill} to your skills"

          run "cg/undo"

          expect(@builder.failures).to eq []
          expect(Pf2eSkills.find_skill(skill, reread).prof_level).to eq 'untrained'
        end

        it "should record taking a skill back" do
          to_skills
          skill = untrained_skill
          run "skill/set free=#{skill}"
          run "skill/unset free=#{skill}"

          expect(labels.last).to eq "removed #{skill} from your skills"
        end

        it "should record a language pick, so cg/undo takes it back" do
          to_skills
          language = Chargen::Languages.selectable(CharState.of(reread)).find { |name| !DraftSheet.of(reread).languages.include?(name) }
          skip "no open language for this build" if Array(reread.pf2_to_assign['open languages']).empty?

          run "lang/set #{language}"

          expect(labels.last).to eq "added #{language} to your languages"

          run "cg/undo"

          expect(@builder.failures).to eq []
          expect(DraftSheet.of(reread).languages).to_not include language
        end
      end

      describe "undo and redo" do
        it "should answer from DraftJournal.move the way the commands print it" do
          choose_info

          outcome = DraftJournal.move(reread, 'undo')

          expect(outcome.state).to eq('action' => 'set your order to Animal', 'left' => PICKS.size - 1)
          expect(DraftJournal.move(reread, 'redo').state['action']).to eq 'set your order to Animal'
        end

        it "should refuse a direction it doesn't know" do
          expect(DraftJournal.move(reread, 'sideways').code).to eq :bad_option
        end

        it "should say when there's nothing to put back" do
          choose_info

          expect(DraftJournal.move(reread, 'redo').code).to eq :nothing_to_move
        end
      end
    end
  end
end
