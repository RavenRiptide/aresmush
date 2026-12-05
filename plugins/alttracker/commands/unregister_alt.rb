module AresMUSH
  module AltTracker

    class UnregisterAltCmd
      include CommandHandler

      attr_accessor :name

      def parse_args
        self.name = trim_arg(cmd.args)
      end

      def required_args
        [ self.name ]
      end

      def check_can_modify
        return nil if enactor.has_permission?("manage_alts")
        return t('dispatcher.not_allowed')
      end

      def handle
        ClassTargetFinder.with_a_character(self.name, client, enactor) do |model|
          result = Registration.unregister(model)
          result[:error] ? client.emit_failure(result[:error]) : client.emit_success(result[:message])
        end
      end
    end

  end
end
