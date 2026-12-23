module AresMUSH
  module Pf2e

    class PF2AdvanceRaiseCmd
      include CommandHandler

      attr_accessor :type, :value

      def parse_args
        args = cmd.parse_args(ArgParser.arg1_equals_arg2)

        self.type = downcase_arg(args.arg1)
        self.value = trim_arg(args.arg2)
      end

      def required_args
        [ self.type, self.value ]
      end

      def handle
        result = Pf2e::ChargenStep.run(enactor, 'advance_raise', 'type' => self.type, 'value' => self.value)
        Pf2e::ChargenStep.emit!(client, result)
      end

    end
  end
end
