module AresMUSH
  module Pf2e
    # Shell only: `ChargenStep` asks whether the pick may be made, records it for `cg/undo`, and runs it.
    # The rules are in Pf2e::Chargen::Skills.
    class PF2SkillUnSetCmd
      include CommandHandler

      attr_accessor :type, :value

      def parse_args
        args = cmd.parse_args(ArgParser.arg1_equals_arg2)
        self.type = downcase_arg(args.arg1)
        self.value = titlecase_arg(args.arg2)
      end

      def required_args
        [ self.type, self.value ]
      end

      def handle
        result = ChargenStep.run(enactor, 'untrain_skill', 'type' => self.type, 'skill' => self.value)
        ChargenStep.emit!(client, result)
      end
    end
  end
end
