module AresMUSH
  module Pf2e

    class PF2AdvanceLanguageCmd
      include CommandHandler

      attr_accessor :language

      def parse_args
        self.language = titlecase_arg(cmd.args)
      end

      def required_args
        [ self.language ]
      end

      def handle
        result = Pf2e::ChargenStep.run(enactor, 'advance_language', 'language' => self.language)
        Pf2e::ChargenStep.emit!(client, result)
      end

    end
  end
end
