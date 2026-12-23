require "plugin_test_loader"

module AresMUSH
  module Pf2e

    # `sheet/breakdown <stat>` reads your own sheet, and `sheet/breakdown <stat>=<player>` someone else's.
    # The name is optional, so a stat on its own has to parse.
    describe PF2StatBreakdownCmd do

      def parsed(text)
        command = PF2StatBreakdownCmd.new(double, Command.new(text), double)
        command.parse_args

        command
      end

      it "should read a stat with no player as your own" do
        command = parsed('sheet/breakdown ac')

        expect(command.figure).to eq 'ac'
        expect(command.target).to be_nil
        expect(command.check_figure).to be_nil
      end

      it "should keep a stat name that has a space in it" do
        command = parsed('sheet/breakdown Class DC')

        expect(command.figure).to eq 'class dc'
        expect(command.target).to be_nil
      end

      it "should read the player after the equals sign" do
        command = parsed('sheet/breakdown reflex=Vral')

        expect(command.figure).to eq 'reflex'
        expect(command.target).to eq 'Vral'
      end

      it "should ask which stat when none is given" do
        command = parsed('sheet/breakdown')

        expect(command.check_figure).to eq t('pf2e.which_figure')
      end
    end
  end
end
