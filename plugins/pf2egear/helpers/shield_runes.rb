module AresMUSH
  module Pf2egear

    # A shield's Hardness and Hit Points with its reinforcing rune (GM Core). Each grade adds to both, up to
    # a maximum; a shield already past the maximum keeps its own, so the rune never lowers it. The broken
    # threshold is half the Hit Points, as for every shield.
    #
    # The shield's stored `hardness` and `hp` stay its own, so taking the rune off puts them back. Anything
    # reading a shield's Hardness or Hit Points reads them here. A creature's stat-block shield has no runes
    # and reads as it is.
    #
    # The shield a champion with Blessed Shield has equipped counts as having the rune of the champion's level.
    # Where its own rune is that grade or higher, or it's a sturdy shield of that rune's level or higher, it keeps
    # what it has and its Hardness is 1 higher instead.
    module ShieldRunes

      GRADES = (0..6).freeze

      BLESSING = 'Blessed Shield'.freeze

      STURDY = 'Sturdy Shield'.freeze

      def self.reinforcing(shield)
        return 0 unless shield.respond_to?(:runes)

        (shield.runes || {}).dig('fundamental', 'reinforcing').to_i
      end

      # The grade's row in `pf2e_fundamental_runes.yml`, or nil for none.
      def self.grade(number)
        return nil unless number.to_i.positive?

        (Global.read_config('pf2e_fundamental_runes', 'shield', 'reinforcing') || {})[number.to_i]
      end

      def self.hardness(shield)
        number, extra = in_force(shield)

        raised(shield.hardness.to_i, grade(number), 'hardness') + extra
      end

      def self.max_hp(shield)
        raised(shield.hp.to_i, grade(in_force(shield).first), 'hp')
      end

      # The rune's name, or nil for a shield with none. What Blessed Shield gives says so.
      def self.name(shield)
        number, extra = in_force(shield)
        name = grade(number)&.dig('name')

        return [ name, t('pf2egear.blessed_shield_hardness', :bonus => extra) ].compact.join('; ') if extra.positive?

        number == reinforcing(shield) ? name : t('pf2egear.blessed_shield_rune', :rune => name)
      end

      # The grade that counts, and what Blessed Shield adds to the Hardness on top of it.
      def self.in_force(shield)
        own = reinforcing(shield)
        blessed = blessed_grade(shield)

        return [ own, 0 ] if blessed.zero?

        own >= blessed || sturdy?(shield, grade(blessed)['level']) ? [ own, 1 ] : [ blessed, 0 ]
      end

      # The grade Blessed Shield gives this shield, or 0: the highest of the bearer's level, and at least minor.
      # An encounter's copy is borne by their state there.
      def self.blessed_grade(shield)
        return 0 unless shield.is_a?(PF2Shield) && shield.equipped

        bearer = shield.state || shield.character

        return 0 unless bearer && Pf2e::Effects.chosen_options(bearer).include?(BLESSING)

        level = bearer.pf2_level.to_i

        [ GRADES.select { |number| number.positive? && grade(number)['level'].to_i <= level }.max.to_i, 1 ].max
      end

      def self.sturdy?(shield, level)
        shield.name.to_s.start_with?(STURDY) && shield.level.to_i >= level.to_i
      end

      # Foundry's `adjustFromUpgrades`: the increase on top, and past the maximum, the maximum or the
      # shield's own, whichever is higher.
      def self.raised(own, row, field)
        change = row && row[field]

        return own unless change

        sum = own + change['increase'].to_i
        max = change['max'].to_i

        sum > max ? [ own, max ].max : sum
      end
    end
  end
end
