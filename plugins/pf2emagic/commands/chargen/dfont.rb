module AresMUSH
  module Pf2emagic

    # dfont <font> (`cg/font`): a cleric's divine font, when their deity offers both. A level whose magic grants a
    # choice of font opens the same pick during that level-up, and this is the command that fills it. The checks
    # and the pick are `Pf2e::ChargenStep`'s, as the portal's are.
    class PF2DivineFontCmd
      include CommandHandler

      attr_accessor :font

      def parse_args
        self.font = downcase_arg(cmd.args)
      end

      def required_args
        [ self.font ]
      end

      def handle
        Pf2e::ChargenStep.emit!(client, Pf2e::ChargenStep.run(enactor, 'choose_divine_font', 'font' => self.font))
      end
    end
  end
end
