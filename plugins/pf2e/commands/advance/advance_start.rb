module AresMUSH
  module Pf2e

    # Opens the next level, then shows what it gives.
    class PF2ADvancementStartCmd
      include CommandHandler

      def handle
        result = Pf2e::ChargenStep.run(enactor, 'start_advancement')
        Pf2e::ChargenStep.emit!(client, result)

        return unless result.outcome.ok?

        template = Pf2e::PF2AdvanceReviewTemplate.new(enactor, client)
        client.emit template.render
      end

    end
  end
end
