module AresMUSH
  module Pf2e
    # Shell only: `ChargenStep` asks whether the pick may be made, records it for `cg/undo`, and runs it.
    # The rules are in Pf2e::Chargen::Languages.
    class PF2LanguageSetCmd
      include CommandHandler

      attr_accessor :language

      def parse_args
        self.language = titlecase_arg(cmd.args)
      end

      def handle
        result = ChargenStep.run(enactor, 'learn_language', 'language' => self.language)
        ChargenStep.emit!(client, result)
      end
    end
  end
end
