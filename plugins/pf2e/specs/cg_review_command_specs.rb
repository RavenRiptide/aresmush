require "plugin_test_loader"

module AresMUSH
  module Pf2e

    # cg/review shows the player their own chargen review and nothing else. It takes no name, so one player
    # can't read another character's sheet in progress.
    describe PF2ReviewChargenCmd do

      def player(admin: false)
        double(:name => 'Someone', :is_admin? => admin, :is_approved? => false, :chargen_locked => false,
               :chargen_stage => 1, :pf2_baseinfo_locked => false)
      end

      def handler(text, enactor)
        client = double(:logged_in? => true)
        command = PF2ReviewChargenCmd.new(client, Command.new(text), enactor)
        command.parse_args

        [ command, client ]
      end

      it "should refuse a player in chargen who names another character" do
        command, _client = handler('cg/review Bob', player)

        expect(command.error_check).to eq t('dispatcher.invalid_syntax', :cmd => 'cg/review')
      end

      it "should refuse an admin who names another character" do
        command, _client = handler('cg/review Bob', player(:admin => true))

        expect(command.error_check).to eq t('dispatcher.invalid_syntax', :cmd => 'cg/review')
      end

      it "should show the player their own review" do
        enactor = player
        command, client = handler('cg/review', enactor)

        expect(command.error_check).to be_nil

        expect(PF2CGReviewUnlockDisplay).to receive(:new).with(enactor, client).and_return(double(:render => 'their review'))
        expect(client).to receive(:emit).with('their review')

        command.handle
      end
    end
  end
end
