module AresMUSH
  module Pf2e

    # The Pathfinder Compendium's index is built from config, so a config reload empties it. The next request
    # builds it again.
    class LookupConfigHandler
      def on_event(event)
        Lookup.clear!
      end
    end
  end
end
