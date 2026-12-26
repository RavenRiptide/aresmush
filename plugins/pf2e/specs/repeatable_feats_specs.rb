require "plugin_test_loader"

module AresMUSH
  module Pf2e

    # Feats whose text lets a character select them again, each time for something new: Mercy's three
    # mercies, a skill for each Consult the Spirits, another alchemist feat for each Advanced Concoction.
    describe "Repeatable feats" do

      describe "the shipped data" do
        before(:all) do
          @feats = Dir.glob("game/config/pf2e_feat_*.yml").map { |file| YAML.load_file(file)['pf2e_feats'] }.reduce(:merge)
        end

        def most(name)
          Pf2e.feat_repeat_max(@feats[name])
        end

        it "should let each be selected as often as its text says" do
          expect(most('Advanced Concoction')).to eq Float::INFINITY
          expect(most('Mercy')).to eq 3
          expect(most('Consult the Spirits')).to eq 3
        end

        it "should have Consult the Spirits choose one of its skills, at master" do
          expect(@feats['Consult the Spirits']['feat_choice']['from_skills'])
            .to eq('min_prof' => 'master', 'skills' => %w(Nature Occultism Religion))
        end

        # The words a feat's text uses for it, so one added without the flag is caught here.
        it "should mark every feat whose text says it can be selected again" do
          again = /you can (select|take) this feat (more than once|multiple times|a second time|up to \w+ times)/i
          unmarked = @feats.select { |name, info| info['shortdesc'].to_s =~ again && most(name) <= 1 }

          expect(unmarked.keys).to eq []
        end
      end

      describe "for a character", :dbtest => true do
        before(:each) do
          bootstrapper = AresMUSH::Bootstrapper.new
          bootstrapper.config_reader.load_game_config
          bootstrapper.db.load_config

          @char = Character.create(:name => "Repeat#{rand(1000000)}", :pf2_level => 8,
            :pf2_base_info => { 'charclass' => 'Champion', 'ancestry' => 'Human', 'heritage' => 'Changeling' })
        end

        after(:each) do
          @char.skills.each(&:delete) if @char
          Pf2e::Audit.delete_all!(@char) if @char
          @char.delete if @char
        end

        def char
          Character[@char.id]
        end

        def skilled(ranks)
          ranks.each_pair do |skill, rank|
            Pf2eSkills.create_skill_for_char(skill, @char)
            Pf2eSkills.update_skill_for_char(skill, @char, rank)
          end
        end

        # A feat held once for each pick, as the level tracker records them.
        def holding(feat, picks)
          @char.update(:pf2_feats => { 'charclass' => [ feat ] * picks.size },
                       :pf2_level_tracker => { '1' => { 'feat_choices' => { feat => picks } } })
        end

        def details(feat)
          Pf2e.get_feat_details(feat)[1]
        end

        def options(feat)
          Pf2e.choice_options(char, feat, Pf2e.feat_choice_def(details(feat)))
        end

        def refusal(feat)
          Pf2e.feat_repeat_block(char, feat, details(feat))
        end

        describe "Mercy" do
          it "should offer only the mercies not chosen yet" do
            holding('Mercy', [ 'Mercy of Grace' ])

            expect(refusal('Mercy')).to be_nil
            expect(options('Mercy')).to eq [ 'Mercy of the Body', 'Mercy of the Mind' ]
          end

          it "should be refused a fourth time" do
            holding('Mercy', [ 'Mercy of Grace', 'Mercy of the Body', 'Mercy of the Mind' ])

            expect(refusal('Mercy')).to eq t('pf2e.feat_repeat_maxed', :feat => 'Mercy', :max => 3)
          end
        end

        describe "Advanced Concoction" do
          it "should be allowed again" do
            holding('Advanced Concoction', [ 'Quick Bomber', 'Far Lobber' ])

            expect(refusal('Advanced Concoction')).to be_nil
          end
        end

        describe "Consult the Spirits" do
          def allowed?
            Pf2e.can_take_feat_details?(char, 'Consult the Spirits', details('Consult the Spirits'))
          end

          it "should offer only its own skills, and only at master" do
            skilled('Nature' => 'master', 'Religion' => 'expert', 'Arcana' => 'master', 'Occultism' => 'master')

            expect(options('Consult the Spirits')).to eq %w(Nature Occultism)
            expect(allowed?).to eq true
          end

          it "should be allowed again for another skill" do
            skilled('Nature' => 'master', 'Religion' => 'master')
            holding('Consult the Spirits', [ 'Nature' ])

            expect(refusal('Consult the Spirits')).to be_nil
            expect(options('Consult the Spirits')).to eq [ 'Religion' ]
            expect(allowed?).to eq true
          end

          it "should be refused, saying why, with no skill left to choose" do
            skilled('Nature' => 'master', 'Religion' => 'expert')
            holding('Consult the Spirits', [ 'Nature' ])

            expect(allowed?).to eq false
            expect(Pf2e.explain_feat_block(char, details('Consult the Spirits'), 'Consult the Spirits'))
              .to include("there's nothing left to choose for it")
          end
        end
      end
    end
  end
end
