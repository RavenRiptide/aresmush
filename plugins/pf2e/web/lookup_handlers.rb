module AresMUSH
  module Pf2e

    # `pf2Lookup` - every entry in the Pathfinder Compendium, as compact rows: `{ version }`, optional. A
    # caller whose copy is already this version gets `unchanged` and no rows.
    class PF2LookupHandler
      def handle(request)
        Lookup.answer(request) do
          index = Lookup.index

          if request.args['version'].to_s == index['version']
            { version: index['version'], unchanged: true }
          else
            { version: index['version'], rows: index['rows'] }
          end
        end
      end
    end

    # `pf2Card` - cards: `{ key }` ("spell:Fireball") or `{ keys }`, a list of up to MAX_CARDS.
    class PF2CardHandler
      MAX_CARDS = 20

      def handle(request)
        Lookup.answer(request) do
          keys = Array(request.args['keys'] || request.args['key']).map(&:to_s).reject(&:empty?).uniq.first(MAX_CARDS)

          { cards: keys.map { |key| Lookup.card_for_key(key) } }
        end
      end
    end

    module Lookup

      # Whether a visitor who isn't logged in may read cards. One setting, so it can change without a code change.
      def self.anonymous?
        Global.read_config('pf2e', 'lookup_anonymous') == true
      end

      # A web request's answer, or why it may not be had. No character is read.
      def self.answer(request)
        viewer = request.enactor

        login = viewer ? Website.check_login(request) : nil
        return login if login

        return { error: t('pf2e.lookup_login') } if viewer.nil? && !anonymous?

        yield
      end
    end
  end
end
