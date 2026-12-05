module AresMUSH
  module AltTracker

    class ChangeEmailCmd
      include CommandHandler

      attr_accessor :email

      def parse_args
        self.email = trim_arg(cmd.args)
      end

      def required_args
        [ self.email ]
      end

      def handle
        result = Registration.change_email(enactor, self.email)
        result[:error] ? client.emit_failure(result[:error]) : client.emit_success(result[:message])
      end

    end

  end
end
