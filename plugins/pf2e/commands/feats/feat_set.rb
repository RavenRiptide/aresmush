module AresMUSH
  module Pf2e

    # Spends one of the feat slots chargen handed out: `cg/feat <type>=<feat>`. The pick itself is
    # `ChargenStep`'s `select_feat`, which the portal uses too.
    class PF2FeatSetCmd
      include CommandHandler

      attr_accessor :feat_type, :feat_name

      def parse_args
        args = cmd.parse_args(ArgParser.arg1_equals_arg2)

        self.feat_type = downcase_arg(args.arg1)
        self.feat_name = upcase_arg(args.arg2)
      end

      def required_args
        [ self.feat_type, self.feat_name ]
      end

      def check_feat_type_present
        return nil if self.feat_type

        t('pf2e.feat_type_missing')
      end

      def handle
        result = Pf2e::ChargenStep.run(enactor, 'select_feat', 'type' => self.feat_type, 'feat' => self.feat_name)

        Pf2e::ChargenStep.emit!(client, result)
      end
    end
  end
end
