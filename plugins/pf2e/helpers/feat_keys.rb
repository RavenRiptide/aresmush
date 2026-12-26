module AresMUSH
  module Pf2e

    # The rows a key on a feat's own data holds, for each feat in play for the holder, and the rows their
    # heritage's data holds under the same key. A creature has neither, so it has none.
    #
    #   FeatKeys.rows(holder, 'condition_rules')  # => [ [ 'Vigorous Health', { 'condition' => 'Drained', ... } ] ]
    module FeatKeys
      def self.rows(holder, key)
        return [] if Actors.of(holder).creature?

        rows = Pf2e.feats_in_play(holder).uniq.flat_map { |feat| held('pf2e_feats', feat, key) }

        rows + held('pf2e_heritage', (holder.pf2_base_info || {})['heritage'], key)
      end

      def self.held(section, name, key)
        return [] if name.blank?

        details = Global.read_config(section, name)

        return [] unless details.is_a?(Hash) && details[key]

        Array(details[key]).map { |row| [ name, row ] }
      end
    end
  end
end
