module AresMUSH
  module Pf2e

    # Takes back the last step of an open draft, or puts it back.
    #
    # One command for both drafts, because a step is a step: `cg/undo` before approval and
    # `advance/undo` during a level-up reach the same journal. What it cannot do is reach past the
    # commit boundary - an approved character's history belongs to the grant ledger, and
    # `admin/rollback` is the undo for that. `DraftJournal.move` decides all of it, so the portal's
    # Undo and Redo answer the same way.
    class PF2DraftUndoCmd
      include CommandHandler

      # undo | redo, from the switch.
      attr_accessor :direction

      def parse_args
        self.direction = cmd.switch.to_s.downcase
      end

      def handle
        outcome = DraftJournal.move(enactor, self.direction)

        return if CharState.emit_error!(client, outcome)

        CharState.emit_messages!(client, outcome)
      end
    end
  end
end
