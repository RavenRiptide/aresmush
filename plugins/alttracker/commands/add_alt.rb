module AresMUSH
  module AltTracker

    class AddAltCmd
      include CommandHandler

      attr_accessor :alt, :newchar

      def parse_args
        args = cmd.parse_args(ArgParser.arg1_equals_arg2)
        self.newchar = trim_arg(args.arg1)
        self.alt = trim_arg(args.arg2)
      end

      def required_args
        [ self.newchar, self.alt ]
      end

      def check_can_modify
        return nil if enactor.has_permission?("manage_alts")
        return t('dispatcher.not_allowed')
      end

      def handle
        result = Registration.add_alt(self.newchar, self.alt)
        result[:error] ? client.emit_failure(result[:error]) : client.emit_success(result[:message])
      end
    end

  end
end
