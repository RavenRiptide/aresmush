module AresMUSH
  module Pf2egear
    class PF2GearEquipCmd
      include CommandHandler

      attr_accessor :category, :item_num

      def parse_args
        args = cmd.parse_args(ArgParser.arg1_equals_arg2)

        self.category = downcase_arg(args.arg1)
        self.item_num = integer_arg(args.arg2)

        @numcheck = trim_arg(args.arg2)
      end

      def required_args
        [ self.category, self.item_num ]
      end

      # Whose things these are: the enactor's own. In an encounter, their copy there.
      def holder
        enactor
      end

      # Only what can be worn or wielded. A bag is carried, and gear is not equipped at all.
      EQUIPPABLE = %w{weapons weapon armor shields shield assistive assistiveitems}.freeze

      def check_valid_category
        return nil if EQUIPPABLE.include?(self.category)

        t('pf2egear.bad_category')
      end

      def check_is_number
        return nil if @numcheck.to_i.to_s == @numcheck
        return t('pf2egear.must_specify_by_number')
      end

      def handle
        # Armour and a shield are worn one at a time, which Inventory says rather than this command.
        if Pf2egear::Inventory.single?(self.category) &&
           Pf2egear::Inventory.held(holder, self.category).any? { |item| item.equipped }
          client.emit_failure t('pf2egear.already_equipped')
          return
        end

        found = Pf2egear::Inventory.item(holder, self.category, self.item_num)

        return if Pf2e::CharState.emit_error!(client, found)

        item = found.state

        # A companion chair their animal companion wears is the companion's until it comes off.
        return if Pf2e::CharState.emit_error!(client, Pf2e::Companion::Gear.worn_refusal(item))

        # Only a Giant barbarian can use a weapon built for a Large creature.
        return if Pf2e::CharState.emit_error!(client, Pf2egear::Oversized.equip_refusal(holder, item))

        # They ride one wheelchair at a time, and only the one they ride carries its own Bulk.
        if Pf2egear::Bulk.wheelchair?(item)
          riding = Pf2egear::Inventory.held(holder, self.category).find { |one| one.id != item.id && Pf2egear::Bulk.ridden?(one) }

          if riding
            client.emit_failure t('pf2egear.already_riding', :name => Pf2egear.get_item_name(riding))
            return
          end
        end

        item.update(equipped: true)

        iname = item.nickname ? item.nickname : Pf2egear::Oversized.label(item)

        client.emit_success t('pf2egear.item_equip_ok', :name => iname)

        sheet_only_note(item)

        # Untrained is allowed, and costs them their proficiency bonus; the player hears so now.
        return unless Pf2egear::Inventory.proficiency(holder, self.category, item.name) == 'untrained'

        if Pf2egear::Inventory.canonical(self.category) == 'armor'
          client.emit_ooc t('pf2egear.equip_untrained_armor', :name => iname,
                            :kind => Global.read_config('pf2e_armor', item.name, 'category'))
        else
          client.emit_ooc t('pf2egear.equip_untrained_weapon', :name => iname)
        end
      end

      # In an encounter, plain `equip` changed their sheet; they hear how to equip it there too.
      # `encounter/equip` works on the encounter's copy already, so it has nothing to say.
      def sheet_only_note(item)
        return unless holder == enactor

        note = Pf2egear::EncounterGear.sheet_only_note(enactor, self.category, item)

        client.emit_ooc note if note
      end

    end
  end
end
