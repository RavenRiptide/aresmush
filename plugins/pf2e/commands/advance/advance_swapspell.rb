module AresMUSH
  module Pf2e

    # Trades one spell in a spontaneous caster's repertoire for another, once per level-up. The swap waits in
    # the draft, and advance/done makes it, so until then the old spell is still known and castable. The pick is
    # Pf2e::AdvanceSpellPicks.swap.
    class PF2AdvanceSwapSpellCmd
      include CommandHandler

      attr_accessor :type, :level, :old_value, :new_value

      def parse_args
        args = cmd.parse_args(ArgParser.arg1_slash_arg2_equals_arg3)

        self.type = downcase_arg(args.arg1)
        self.level = trim_arg(args.arg2)

        spells = trimmed_list_arg(args.arg3, "/")

        if spells
          self.old_value = spells[0]
          self.new_value = spells[1]
        end
      end

      def required_args
        [ self.type, self.level, self.old_value, self.new_value ]
      end

      def handle
        args = { 'type' => self.type, 'rank' => self.level, 'old' => self.old_value, 'new' => self.new_value }
        result = Pf2e::ChargenStep.run(enactor, 'swap_spell', args)
        Pf2e::ChargenStep.emit!(client, result)
      end
    end
  end
end
