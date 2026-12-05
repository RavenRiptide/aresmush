module AresMUSH
  module AltTracker

    class ChangeCodeWordCmd
      include CommandHandler

      attr_accessor :codeword

      def parse_args
        self.codeword = trim_arg(cmd.args).to_s
      end

      def required_args
        [ self.codeword ]
      end

      def handle
        result = Registration.change_codeword(enactor, self.codeword)
        result[:error] ? client.emit_failure(result[:error]) : client.emit_success(result[:message])
      end

    end

  end
end
