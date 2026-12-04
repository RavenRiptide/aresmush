module AresMUSH
  module Pf2e
    # Shell only: `ChargenStep` asks whether the pick may be made, records it for `cg/undo`, and runs it.
    # The rules - option resolution, the champion and deity cross-checks, clearing dependent picks - are in
    # Pf2e::Chargen::BaseInfo.
    class PF2SetChargenCmd
      include CommandHandler

      attr_accessor :element, :value

      def parse_args
        args = cmd.parse_args(ArgParser.arg1_equals_arg2)
        self.element = downcase_arg(args.arg1)
        self.value = trim_arg(args.arg2)
      end

      def required_args
        [ self.element, self.value ]
      end

      def handle
        result = ChargenStep.run(enactor, 'set_base_info', 'element' => self.element, 'value' => self.value)
        ChargenStep.emit!(client, result)
      end
    end
  end
end
