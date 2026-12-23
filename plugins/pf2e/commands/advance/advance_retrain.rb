module AresMUSH
  module Pf2e

    # advance/retrain <feat>: retrains the feat this level owes a retrain (a witch familiar taking over the
    # familiar a basic feat gave) into another, in the old feat's slot. The pick is Pf2e::AdvancePicks.retrain.
    class PF2AdvanceRetrainCmd
      include CommandHandler

      attr_accessor :value

      def parse_args
        self.value = trim_arg(cmd.args)
      end

      def required_args
        [ self.value ]
      end

      def handle
        result = Pf2e::ChargenStep.run(enactor, 'retrain_feat', 'feat' => self.value)
        Pf2e::ChargenStep.emit!(client, result)
      end
    end
  end
end
