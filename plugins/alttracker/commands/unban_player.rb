module AresMUSH
  module AltTracker

    # Lifts a player's ban: the email ban, and the sites the ban blocked. Admin only, as `ban` is.
    class UnbanPlayerCmd
      include CommandHandler

      attr_accessor :target

      def parse_args
        self.target = trim_arg(cmd.args)
      end

      def required_args
        [ self.target ]
      end

      def check_can_unban
        return nil if enactor.is_admin?
        return t('dispatcher.not_allowed')
      end

      def handle
        result = Bans.unban(enactor, self.target)
        return client.emit_failure(result[:error]) if result[:error]

        client.emit_success result[:message]
        client.emit_ooc t('alttracker.unban_passwords')
      end
    end

  end
end
