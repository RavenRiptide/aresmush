module AresMUSH
  module Pf2e

    # Magical assistive items come only through the Magical Assistive Items RPP spend: staff give the item
    # with `item/give`. A catalogue row marked `assistive_spend` (a magical prosthetic eye, a wand cane, the
    # Batsbreath Cane in the weapons) is hidden from `browse`, refused by `buy` and `sell`, and has no formula.
    module AssistiveSpend

      GATE = 'assistive_spend'.freeze

      def self.gated?(info)
        info.is_a?(Hash) && !!info[GATE]
      end
    end
  end
end
