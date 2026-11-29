module AresMUSH
  module Pf2emagic
    class PF2PrepareSpellCmd
      include CommandHandler

      attr_accessor :caster_class, :spell_level, :spell_names

      def parse_args
        # One of the most annoying limitations of Faraday's arg parser is its out-and-out bad
        # handling when cmd.args is nil.
        self.spell_names = []

        if cmd.args
          args = cmd.parse_args(ArgParser.arg1_equals_arg2)

          parse_arg_1 = args.arg1.to_s.split("/")

          self.caster_class = trim_arg(parse_arg_1[0])
          self.spell_level = integer_arg(parse_arg_1[1])
          self.spell_names = Pf2emagic.spell_names_in(args.arg2)
        end
      end

      def required_args
        [ self.caster_class, self.spell_names.first ]
      end

      def check_is_approved
        return t('pf2e.not_approved') unless enactor.is_approved?
      end

      # Several spells, separated by commas, are each prepared in turn as if entered on their own, so one
      # that fails leaves the others prepared. A failure names its spell when there are several.
      def handle
        # A spell level is either a cantrip or a number. Validate and normalize spell level expression.

        level = if self.spell_level.nil?
                  nil
                elsif self.spell_level.zero?
                  "cantrip"
                else
                  self.spell_level.to_s
                end

        several = self.spell_names.size > 1

        self.spell_names.each do |name|
          msg = Pf2emagic.prepare_spell(name, enactor, self.caster_class, level)

          # If the prepare succeeded, msg will be a hash, if failure, it'll be a string.
          if msg.is_a?(String)
            client.emit_failure(several ? t('pf2emagic.spell_prepare_one_failed', :name => name, :error => msg) : msg)
            next
          end

          if msg["is_signature"]
            client.emit_success t('pf2emagic.spell_prepare_as_signature_ok',
              :name => msg["name"],
              :level => msg["level"]
              )
          else
            client.emit_success t('pf2emagic.spell_prepare_ok',
              :name => msg["name"],
              :level => msg["level"],
              :as => msg["caster class"]
              )
          end
        end
      end

    end
  end
end
