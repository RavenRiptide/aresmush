module AresMUSH
  module Pf2egear

    # A weapon built for a Large creature, which a Giant barbarian's Titan Mauler lets them use.
    #
    # The weapon is an ordinary catalogue weapon with `built_for` set to the size. Its price and Bulk are
    # worked out once, from Player Core's Differently Sized Items table, and written onto the item.
    #
    # Who may use one is a class feature's own to say, with `larger_weapons: true`, so an archetype barbarian
    # may once a feat gives them their instinct's ability.
    module Oversized

      # What a size does to an item: a multiplier for its price and for whole Bulk, and what light and
      # negligible Bulk become.
      SIZES = {
        'large' => { 'price' => 2, 'bulk' => 2, 'light' => 1, 'negligible' => 0.1 }
      }.freeze

      # The condition that comes with wielding one.
      CLUMSY = 'Clumsy'.freeze

      # The size a player typed, or nil when it isn't one.
      def self.size_named(typed)
        SIZES.keys.find { |size| size.casecmp?(typed.to_s.strip) }
      end

      def self.oversized?(item)
        item.respond_to?(:built_for) && SIZES.key?(item.built_for.to_s)
      end

      # `Large Greataxe`.
      def self.name(name, size)
        size.to_s.empty? ? name : "#{size.to_s.capitalize} #{name}"
      end

      # What an item is called, its size included and its nickname left out.
      def self.label(item)
        oversized?(item) ? name(item.name, item.built_for) : item.name
      end

      # A catalogue row as a weapon of this size has it. `free` is the one Titan Mauler hands over, which has no
      # value until runes add some.
      def self.sized(info, size, free: false)
        row = SIZES[size.to_s]

        return info unless row

        info.merge('built_for' => size.to_s, 'bulk' => bulk(info['bulk'].to_f, row),
                   'price' => free ? 0 : price(info, row))
      end

      def self.bulk(bulk, row)
        return row['negligible'] if bulk.zero?
        return row['light'] if bulk < 1

        bulk * row['bulk']
      end

      # A magic weapon costs its listed price at any size: the magic is what it costs.
      def self.price(info, row)
        magic?(info) ? info['price'].to_i : info['price'].to_i * row['price']
      end

      def self.magic?(info)
        Pf2e.has_trait?(info['traits'], 'magical') || !info['runes'].blank?
      end

      # Whether a weapon comes in another size: one that's wielded, so neither a shield's boss or spikes nor
      # handwraps, and one that anyone sells.
      def self.comes_in_sizes?(info)
        info.is_a?(Hash) && !info['shield'] && !info['unarmed_runes'] && !info['made_only']
      end

      # Whether they may use a weapon built for a larger creature.
      def self.may_use?(char)
        Pf2e::Effects.subclass_features(char).any? do |feature|
          !!(Global.read_config('pf2e_class_features', feature) || {})['larger_weapons']
        end
      end

      # The size a buyer asked for, as an Ok, or why they can't have it.
      def self.ordered(char, category, name, info, typed)
        size = size_named(typed)

        return Pf2e::Err.new(:bad_size, 'pf2egear.larger_weapon_bad_size', 'size' => typed) unless size
        return Pf2e::Err.new(:no_size, 'pf2egear.larger_weapon_none', 'item' => name, 'size' => size.capitalize) unless
          category == 'weapons' && comes_in_sizes?(info)
        return Pf2e::Err.new(:not_giant, 'pf2egear.larger_weapon_buy', 'size' => size.capitalize) unless may_use?(char)

        Pf2e::Ok.new(:state => size)
      end

      # Why they can't equip an item, as an Err, or nil when they can.
      def self.equip_refusal(char, item)
        return nil if !oversized?(item) || may_use?(char)

        Pf2e::Err.new(:too_large, 'pf2egear.larger_weapon_equip', 'item' => label(item), 'size' => item.built_for.capitalize)
      end

      # The larger weapon they have equipped, or nil.
      def self.wielded(holder)
        return nil unless Pf2e::Actors.of(holder).carries_items?

        Pf2e::SheetReads.memo(holder, :larger_weapon) do
          Inventory.held(holder, 'weapons').find { |item| item.equipped && oversized?(item) }
        end
      end

      # The rules of the clumsy 1 that comes with wielding one. They have a slug of their own, so nothing that
      # ignores the penalties of the clumsy condition reaches them. The penalty is a status penalty, so it never
      # adds to that condition's.
      def self.penalty_rules
        Array(Global.read_config('pf2e_conditions', CLUMSY, 'rules')).map do |row|
          row['slug'] ? row.merge('slug' => 'larger-weapon') : row
        end
      end
    end
  end
end
