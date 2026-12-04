module AresMUSH
  module Pf2emagic

    # addspell <class>/<rank>=<spell>, or =<old spell>/<new spell> to replace one: a chargen spell pick. The class
    # may be `innate` for an innate spell or `makeshift` for a Staff Nexus makeshift staff's, and a switch names
    # a gate the spell must pass (`addspell/<gate>`). The checks and the pick are `Pf2e::ChargenStep`'s, as the
    # portal's are.
    class PF2ChargenSpellsCmd
      include CommandHandler

      attr_accessor :caster_class, :spell_level, :new_spell, :old_spell

      def parse_args
        args = cmd.parse_args(ArgParser.arg1_slash_arg2_equals_arg3)

        self.caster_class = titlecase_arg(args.arg1)
        self.spell_level = integer_arg(args.arg2)

        spells = trimmed_list_arg(args.arg3, "/")

        if !spells
          self.new_spell = nil
          self.old_spell = nil
        elsif spells && spells[1]
          self.new_spell = spells[1]
          self.old_spell = spells[0]
        else
          self.new_spell = spells[0]
          self.old_spell = nil
        end
      end

      def required_args
        [ self.caster_class, self.spell_level, self.new_spell ]
      end

      def handle
        args = { 'rank' => self.spell_level.to_s, 'spell' => self.new_spell, 'old' => self.old_spell }

        result = if self.caster_class.casecmp?('innate')
                   Pf2e::ChargenStep.run(enactor, 'learn_innate_spell', args)
                 elsif self.caster_class.casecmp?('makeshift')
                   Pf2e::ChargenStep.run(enactor, 'choose_makeshift_spell', args)
                 else
                   Pf2e::ChargenStep.run(enactor, 'learn_spell', args.merge('class' => self.caster_class, 'gate' => cmd.switch))
                 end

        Pf2e::ChargenStep.emit!(client, result)
      end
    end

  end
end
