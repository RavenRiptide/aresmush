module AresMUSH
  module Pf2e
    # Shows the player their own chargen review. It takes no name: one player may not read another character's
    # sheet in progress.
    class PF2ReviewChargenCmd
      include CommandHandler

      def check_arguments
        return nil if cmd.args.to_s.strip.empty?
        return t('dispatcher.invalid_syntax', :cmd => cmd.root_plus_switch)
      end

      def check_in_chargen
        return nil if enactor.is_admin?
        if enactor.is_approved? || enactor.chargen_locked
          return t('pf2e.only_in_chargen')
        elsif !enactor.chargen_stage
          return t('chargen.not_started')
        else
          return nil
        end
      end

      def handle
        char = enactor

        if char.is_admin?
          client.emit_failure t('pf2e.admin_no_sheet')
          return nil
        end

        template = char.pf2_baseinfo_locked ?
          PF2CGReviewLockDisplay.new(char, client) :
          PF2CGReviewUnlockDisplay.new(char, client)

        client.emit template.render
      end
    end
  end
end
