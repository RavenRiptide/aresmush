module AresMUSH
  module Pf2e

    # A spell for a list this level opened, a signature spell, or an innate spell:
    # `advance/spell <list>[/<class>]/<rank>=[<old>/]<spell>`. The pick is Pf2e::AdvanceSpellPicks.spell.
    class PF2AdvanceSpellCmd
      include CommandHandler

      attr_accessor :type, :level, :value, :old_value, :magic_class

      def parse_args
        return unless cmd.args

        parts = cmd.args.split("=", 2)
        left = parts[0]
        right = parts[1]

        left_parts = left.split("/").map { |p| trim_arg(p) }
        list_type = left_parts[0]

        if left_parts.size >= 3
          self.type = downcase_arg(list_type)
          self.magic_class = titlecase_arg(left_parts[1])
          self.level = trim_arg(left_parts[2])
        else
          self.type = downcase_arg(list_type)
          self.magic_class = nil
          self.level = trim_arg(left_parts[1])
        end

        spells = trimmed_list_arg(right, "/")

        if spells
          if spells[1]
            self.value = spells[1]
            self.old_value = spells[0]
          else
            self.value = spells[0]
          end
        end

      end

      def required_args
        [ self.type, self.level, self.value ]
      end

      def handle
        args = { 'type' => self.type, 'rank' => self.level, 'spell' => self.value, 'old' => self.old_value, 'class' => self.magic_class }
        result = Pf2e::ChargenStep.run(enactor, 'advance_spell', args.compact)
        Pf2e::ChargenStep.emit!(client, result)
      end
    end
  end
end
