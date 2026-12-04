module AresMUSH
  module Tinker
    class TinkerCmd
      include CommandHandler

      def check_can_manage
        return t('dispatcher.not_allowed') if !enactor.is_coder?
        return nil
      end

      # Takes a new fingerprint of each drafting character's sheet for their newest undo step. The undo
      # snapshot no longer reads the save stamps on the magic, combat, and HP records, so a fingerprint
      # taken with them would make cg/undo and advance/undo refuse as "changed elsewhere" until the
      # character's next step. Run once after that change is loaded.
      def handle
        drafting = Character.all.select { |char| Pf2e::Ledger.drafting?(char) && Pf2e::DraftJournal.rows(char).any? }

        drafting.each { |char| Pf2e::DraftJournal.restamp(char) }

        client.emit_ooc "Restamped the newest undo step of #{drafting.size} drafting character(s): #{drafting.map(&:name).sort.join(', ')}."
      end

    end
  end
end
