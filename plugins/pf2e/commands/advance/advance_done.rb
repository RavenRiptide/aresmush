module AresMUSH
  module Pf2e

    # Finishes the level. The work is Pf2e::AdvancePicks.finish.
    class PF2AdvanceFinishCmd
      include CommandHandler

      def handle
        result = Pf2e::ChargenStep.run(enactor, 'finish_advancement')
        Pf2e::ChargenStep.emit!(client, result)
      end

    end
  end
end
