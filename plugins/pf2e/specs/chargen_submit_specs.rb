require "plugin_test_loader"
require_relative "support/auto_builder"

module AresMUSH
  module Pf2e

    # Submitting an application is refused while the PF2e sheet is unfinished, in the game and on the
    # portal, and every place that says whether the sheet is finished gives the same answer.
    describe "submitting a chargen application", :dbtest => true do

      before(:each) do
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        @char = Character.create(:name => "Submitter#{rand(100000)}")
        AutoBuilder.new(@char).build_level_one('Fighter')
        @char = Character[@char.id]

        allow(AresMUSH::Chargen).to receive(:can_submit_app?).and_return(true)
      end

      after(:each) do
        @char.delete if @char
      end

      def open_ancestry_feat!
        to_assign = @char.pf2_to_assign
        to_assign['feats'] = (to_assign['feats'] || {}).merge('ancestry' => [ 'open' ])
        @char.update(:pf2_to_assign => to_assign)
        @char = Character[@char.id]
      end

      def app_submit_refusal
        AresMUSH::Chargen::AppSubmitCmd.new(AutoBuilder::CaptureClient.new, Command.new("app/submit"), @char).check_approval
      end

      def web_submit
        request = double(:args => { 'char_id' => @char.name, 'app_notes' => '' }, :enactor => @char, :log_request => nil)
        allow(Website).to receive(:check_login).and_return(nil)

        AresMUSH::Chargen::ChargenSubmitRequestHandler.new.handle(request)
      end

      it "should agree with cg/review that a finished sheet is finished" do
        expect(Chargen::Outstanding.items(@char)).to eq []
        expect(Pf2e.sheet_complete?(@char)).to be true
        expect(PF2CGReviewLockDisplay.new(@char, AutoBuilder::CaptureClient.new).stage).to eq 'final'
        expect(Pf2e.app_review(@char)).to include t('pf2e.app_sheet_ok')
      end

      it "should let a finished sheet be submitted" do
        expect(app_submit_refusal).to be_nil
      end

      describe "with a feat still to choose" do
        before(:each) { open_ancestry_feat! }

        it "should agree with cg/review that the sheet isn't finished" do
          expect(Pf2e.sheet_complete?(@char)).to be false
          expect(PF2CGReviewLockDisplay.new(@char, AutoBuilder::CaptureClient.new).stage).to eq 'feats'
        end

        it "should refuse app/submit and say what's left, with its command" do
          refusal = app_submit_refusal

          expect(refusal).to start_with t('pf2e.cg_submit_unfinished')
          expect(refusal).to include "'%xwcg/feat ancestry=<feat>%xn%xr'"
        end

        it "should refuse the portal's Submit and point to the review page" do
          expect(web_submit).to eq({ :error => t('pf2e.cg_submit_unfinished_web') })
          expect(Character[@char.id].approval_job).to be_nil
        end

        it "should list what's left on the review page, under its heading" do
          review = Pf2e.web_app_review(@char)

          expect(review).to include Global.read_config('chargen', 'ability_system_app_review_header')
          expect(review).to include t('pf2e.app_sheet_incomplete')
          expect(review).to include "'%xccg/feat ancestry=<feat>%xn'"
        end
      end

      it "should refuse while an animal companion has no name" do
        allow(Companion).to receive(:unfinished_name?).and_return(true)

        expect(app_submit_refusal).to include "'%xwcompanion/name <name>%xn%xr'"
      end

      it "should refuse while a familiar's details are missing" do
        allow(Familiar).to receive(:unfinished).and_return([ 'name' ])

        expect(app_submit_refusal).to include "'%xwhelp chargen_familiar%xn%xr'"
      end
    end
  end
end
