module AresMUSH
  module Pf2emagic
    class PF2UnprepareSpellCmd
      include CommandHandler

      attr_accessor :caster_class, :spell_level, :spell_names

      def parse_args
        args = cmd.parse_args(ArgParser.arg1_equals_arg2)

        parse_arg_1 = args.arg1.to_s.split("/")

        self.caster_class = trim_arg(parse_arg_1[0])
        self.spell_level = integer_arg(parse_arg_1[1])
        self.spell_names = Pf2emagic.spell_names_in(args.arg2)
      end

      def required_args
        [ self.caster_class, self.spell_names.first, self.spell_level ]
      end

      def check_is_approved
        return t('pf2e.not_approved') unless enactor.is_approved?
        return nil
      end

      # Several spells, separated by commas, are each unprepared in turn, as `prepare` prepares them.
      def handle

        # A spell level is either a cantrip or a number. Validate and normalize spell level expression.

        level = self.spell_level.zero? ? "cantrip" : self.spell_level.to_s
        several = self.spell_names.size > 1

        self.spell_names.each do |name|
          msg = Pf2emagic.unprepare_spell(name, enactor, self.caster_class, level)

          if msg
            client.emit_failure(several ? t('pf2emagic.spell_prepare_one_failed', :name => name, :error => msg) : msg)
          else
            client.emit_success t('pf2emagic.spell_unprepare_ok', :name => titlecase_arg(name), :as => self.caster_class)
          end
        end

      end

    end
  end
end
