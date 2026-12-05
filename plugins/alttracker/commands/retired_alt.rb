module AresMUSH
  module AltTracker

    # alt/remove became alt/unregister and the stock app/unapprove; alt/ban became the stock ban. Tell staff who
    # type the old commands which ones replaced them.
    class RetiredAltCmd
      include CommandHandler

      def handle
        if cmd.switch_is?("remove")
          client.emit_failure t('alttracker.alt_remove_retired')
        else
          client.emit_failure t('alttracker.alt_ban_retired')
        end
      end
    end

  end
end
