module AresMUSH
  module Pf2e

    # Throws away everything picked since `advance`, putting the character back where they started the
    # level. The picks are the draft, so the core clears them, and puts back the archetype slots a
    # Dedication claimed.
    class PF2AdvanceResetCmd
      include CommandHandler

      def handle
        result = Pf2e::ChargenStep.run(enactor, 'reset_advancement')
        Pf2e::ChargenStep.emit!(client, result)
      end

    end
  end
end
