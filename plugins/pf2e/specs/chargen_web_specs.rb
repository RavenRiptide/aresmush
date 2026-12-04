require "plugin_test_loader"
require_relative "support/auto_builder"

module AresMUSH
  module Pf2e

    # The Pathfinder 2e tab of the portal's chargen page: who may see it, the step it shows as a character
    # works through chargen, and the finished sheet on its Done step.
    describe "the chargen tab on the portal", :dbtest => true do

      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        @char = Character.create(:name => "WebCg#{rand(100000)}")
        @others = []
        @builder = AutoBuilder.new(@char)

        allow(Website).to receive(:check_login).and_return(nil)
        allow(AresMUSH::Chargen).to receive(:can_approve?).and_return(false)
      end

      after(:each) do
        @char.delete if @char
        @others.each(&:delete)
      end

      def other(name)
        found = Character.create(:name => "#{name}#{rand(100000)}")
        @others << found
        found
      end

      def ask(handler, viewer: nil, id: nil)
        request = double(:args => { 'id' => id || @char.id }, :enactor => viewer || Character[@char.id])
        handler.new.handle(request)
      end

      def state(viewer: nil)
        ask(PF2ChargenStateHandler, viewer: viewer)
      end

      def build!
        @builder.build_level_one('Fighter')
        @char = Character[@char.id]
      end

      def start!
        @char.update(:chargen_stage => 4)
        Pf2eAbilities.factory_default(@char)
        Pf2eSkills.factory_default(@char)
        @builder = AutoBuilder.new(Character[@char.id])

        [ 'ancestry=Khazad', 'heritage=Forge', 'background=Acolyte', 'charclass=Fighter', 'alignment=BL' ].each do |pick|
          @builder.run("cg/set #{pick}")
        end
      end

      def review_stage
        PF2CGReviewLockDisplay.new(Character[@char.id], AutoBuilder::CaptureClient.new).stage
      end

      def every_line(view)
        view[:outstanding].map { |found| found[:line] } + view[:left] + view[:open].values.flatten
      end

      describe "refusing" do
        before(:each) { build! }

        it "should refuse a character that doesn't exist" do
          expect(ask(PF2ChargenStateHandler, id: 'nobody')).to eq({ error: t('pf2e.profile_sheet_not_found') })
        end

        it "should refuse an admin, who has no sheet" do
          allow_any_instance_of(Character).to receive(:is_admin?).and_return(true)

          expect(state).to eq({ error: t('pf2e.admin_no_sheet') })
        end

        it "should refuse an approved character" do
          Roles.add_role(@char, 'approved')

          expect(state).to eq({ error: t('pf2e.cg_web_approved', :name => @char.name) })
        end

        it "should refuse another player" do
          expect(state(viewer: other('Nosy'))).to eq({ error: t('dispatcher.not_allowed') })
        end

        it "should refuse the finished sheet to another player too" do
          expect(ask(PF2ChargenSheetHandler, viewer: other('Nosy'))).to eq({ error: t('dispatcher.not_allowed') })
        end
      end

      describe "who may see it" do
        before(:each) { build! }

        it "should show the character their own sheet" do
          view = state

          expect(view[:name]).to eq @char.name
          expect(view[:staff]).to be false
          expect(view[:notes]).not_to have_key(:staff)
        end

        it "should show staff the sheet read-only, and say so" do
          staff = other('Approver')
          allow(AresMUSH::Chargen).to receive(:can_approve?) { |viewer| viewer == staff }

          view = state(viewer: staff)

          expect(view[:staff]).to be true
          expect(view[:notes][:staff]).to eq t('pf2e.cg_web_staff', :name => @char.name)
        end
      end

      describe "working through chargen" do
        before(:each) { start! }

        it "should start at the basic information, with what's set and the commit" do
          view = state

          expect(view[:step]).to eq 'info'
          expect(view[:info]).to include({ label: 'Ancestry', value: 'Khazad' }, { label: 'Class', value: 'Fighter' })
          expect(view[:left]).to eq [ ChargenView.plain(t('pf2e.cg_todo_commit_info', :command => "'commit info'")) ]
          expect(view[:attributes]).to be_nil
        end

        it "should follow each commit, agreeing with cg/review's stage" do
          @builder.run('commit info')
          view = state
          expect(view[:step]).to eq 'attributes'
          expect(review_stage).to eq 'attributes'
          expect(view[:open]['boosts']).not_to be_empty
          expect(view[:steps].map { |step| step[:state] }).to eq %w{done now later later later}

          @builder.assign_boosts
          @builder.run('commit attributes')
          view = state
          expect(view[:step]).to eq 'skills'
          expect(review_stage).to eq 'skills'
          expect(view[:attributes][:boosts].map { |row| row[:source] }).to include('Ancestry', 'Class')
          expect(view[:skills][:skills]).not_to be_empty
          expect(view[:feats]).to be_nil

          3.times { break if @builder.resolve_outstanding(:chargen).zero? }
          @builder.run('commit skills')
          3.times { break if @builder.resolve_outstanding(:chargen).zero? }
          @builder.run('commit featskills') if @builder.outstanding_free_skill?
          view = state
          expect(view[:step]).to eq 'done'
          expect(review_stage).to eq 'final'
          expect(view[:outstanding]).to eq []
          expect(view[:notes][:done]).to eq t('pf2e.cg_web_done')
          expect(view[:feats][:feats]).not_to be_empty
        end

        it "should show open choices with plain commands and no colour codes" do
          @builder.run('commit info')
          lines = every_line(state)

          expect(lines).not_to be_empty
          expect(lines.join).not_to include('%x')
          expect(lines).to all(satisfy { |line| line == line.strip })
          expect(lines).to include(a_string_including("'boost/set "))
        end
      end

      describe "on a finished sheet" do
        before(:each) { build! }

        it "should show a skill a feat reopened as left in the feats step" do
          to_assign = @char.pf2_to_assign
          to_assign['open skills'] = [ 'open' ]
          @char.update(:pf2_to_assign => to_assign, :pf2_skills_locked => false)

          view = state

          expect(view[:step]).to eq 'feats'
          expect(view[:left]).to include(a_string_including("'skill/set free=<skill>'"), a_string_including("'commit featskills'"))
          expect(view[:notes][:feats_left]).to eq t('pf2e.cg_web_feats_left')
        end

        it "should give the Done step the finished sheet" do
          sheet = ask(PF2ChargenSheetHandler)

          expect(sheet[:name]).to eq @char.name
          expect(sheet[:level]).to eq 1
        end
      end

      # The Done step lays the sheet out as the profile does, before the character is approved.
      describe "SheetView on a character still in chargen" do
        before(:each) { build! }

        it "should read the live attributes and skills" do
          sheet = SheetView.of(@char)

          sheet[:attributes].each do |row|
            expect(row[:modifier]).to eq Pf2eAbilities.abilmod(Pf2eAbilities.get_score(@char, row[:name]))
          end

          trained = @char.skills.to_a.reject { |skill| skill.prof_level.to_s.blank? || skill.prof_level == 'untrained' }
          expect(sheet[:skills].map { |row| row[:name] }).to match_array trained.map(&:name)
        end

        it "should read the feats chargen gave, draft included" do
          names = SheetView.of(@char)[:feats].flat_map { |group| group[:items].map { |found| found[:name].upcase } }

          expect(names).to match_array DraftSheet.of(@char).feats_by_bucket.values.flatten.map(&:upcase)
        end

        it "should read a language still in the chargen draft" do
          language = (Global.read_config('pf2e_languages', 'common') || {}).keys.find { |one| !DraftSheet.of(@char).languages.include?(one) }
          @char.update(:pf2_advancement => (@char.pf2_advancement || {}).merge('languages' => [ language ]))

          names = SheetView.of(Character[@char.id])[:languages].map { |found| found[:name] }

          expect(Array(@char.pf2_lang)).not_to include(language)
          expect(names).to include(language)
        end
      end
    end
  end
end
