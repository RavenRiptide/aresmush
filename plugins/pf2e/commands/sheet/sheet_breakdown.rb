module AresMUSH
  module Pf2e

    # `sheet/breakdown <figure>` - the arithmetic behind one number on the sheet.
    class PF2StatBreakdownCmd
      include CommandHandler

      attr_accessor :target, :figure

      def parse_args
        # The `=<player>` is optional: without it, the breakdown is of your own sheet.
        args = cmd.parse_args(ArgParser.arg1_equals_optional_arg2)

        self.figure = downcase_arg(args.arg1)
        self.target = trim_arg(args.arg2)
      end

      def check_figure
        return t('pf2e.which_figure') if self.figure.blank?

        nil
      end

      def handle
        char = Pf2e.get_character(self.target, enactor)

        if !char
          client.emit_failure t('pf2e.char_not_found')
          return
        end

        found = Pf2e::Stat.identify(self.figure)

        if !found
          client.emit_failure t('pf2e.no_such_figure', :figure => self.figure)
          return
        end

        kind, name = found

        client.emit PF2StatBreakdownTemplate.new(label(kind, name), Pf2e::Stat.of(char, kind, name), kind, client).render
      end

      # `AC`, `HP` and `Class DC` are abbreviations, and read wrong capitalised as words.
      ABBREVIATIONS = %w{ac hp dc}.freeze

      def label(kind, name)
        (name || kind.to_s.tr('_', ' ')).to_s.split.map { |word|
          ABBREVIATIONS.include?(word.downcase) ? word.upcase : word.capitalize
        }.join(' ')
      end
    end
  end
end
