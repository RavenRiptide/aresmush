module AresMUSH
  module AltTracker

    class RegisterPlayerCmd
      include CommandHandler

      attr_accessor :codeword, :email, :target

      def parse_args
        args = cmd.parse_args(ArgParser.arg1_equals_arg2)
        self.target = trim_arg(args.arg1)
        self.codeword = trim_arg(args.arg2)
      end

      def required_args
        [ self.target, self.codeword ]
      end

      def handle
        result = Registration.register(enactor, self.target, self.codeword)
        result[:error] ? client.emit_failure(result[:error]) : client.emit_success(result[:message])
      end
    end

  end
end
