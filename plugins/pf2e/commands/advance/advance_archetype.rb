module AresMUSH
  module Pf2e

    # Settles one of the things the archetype's Dedication feat left open: its specialty, that specialty's own
    # choice, the key attribute for its class DC, its deity, its sanctification. The pick is
    # Pf2e::AdvancePicks.archetype.
    class PF2AdvanceArchetypeCmd
      include CommandHandler

      attr_accessor :type, :value

      def parse_args
        args = cmd.parse_args(ArgParser.arg1_equals_arg2)

        self.type = downcase_arg(args.arg1)
        self.value = downcase_arg(args.arg2)
      end

      def required_args
        [ self.type, self.value ]
      end

      def handle
        result = Pf2e::ChargenStep.run(enactor, 'advance_archetype', 'type' => self.type, 'value' => self.value)
        Pf2e::ChargenStep.emit!(client, result)
      end
    end

  end
end
