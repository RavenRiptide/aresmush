module AresMUSH
  module Pf2e

    # Spends one of the feat slots this level handed out. The pick is Pf2e::AdvancePicks.select_feat.
    class PF2AdvanceFeatCmd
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
        result = Pf2e::ChargenStep.run(enactor, 'select_advance_feat', 'type' => self.type, 'feat' => self.value)
        Pf2e::ChargenStep.emit!(client, result)
      end

    end
  end
end
