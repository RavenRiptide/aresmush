module AresMUSH
  module AltTracker

    class ViewAltsCmd
      include CommandHandler

      attr_accessor :target

      def parse_args
        self.target = cmd.args ? trim_arg(cmd.args) : nil
      end

      def check_can_view
        return nil if !self.target
        return nil if enactor.has_permission?("manage_alts")
        return t('alttracker.view_own_alts')
      end

      def handle
        # Themselves first: with no argument there's nothing to search for.
        if !self.target
          players = enactor.player ? [ enactor.player ] : []
        else
          players = AltTracker.lookup_players(self.target, enactor)
        end

        if players.empty?
          client.emit_failure t('alttracker.not_registered', :name => self.target || enactor.name)
          return
        end

        players.each do |player|
          client.emit AltsDisplayTemplate.new(player, enactor).render
        end
      end
    end

  end
end
