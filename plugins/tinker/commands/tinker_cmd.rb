module AresMUSH
  module Tinker
    class TinkerCmd
      include CommandHandler
      
      def check_can_manage
        return t('dispatcher.not_allowed') if !enactor.is_coder?
        return nil
      end
      
      # Lists approved characters holding an animal companion with no type: a feat granted in a level
      # (Order Explorer's Animal Companion) whose type choice was lost at advance/done. Reads only.
      #
      # To set one, once the character isn't advancing:
      #   Pf2e.answer_held_feat_choice(Character.find_one_by_name('Tawyse'), 'Animal Companion', 'Wolf', client)
      def handle
        found = Character.all.select { |c| c.is_approved? && c.pf2_feats.present? }.flat_map do |char|
          Pf2e::Companion.list(char, :draft => false).select { |one| one['type'].blank? }.map do |one|
            "#{char.name}: #{one['source']}, no type#{char.advancing ? ' (advancing)' : ''}"
          end
        end

        client.emit_ooc found.empty? ? "No approved character has a companion without a type." : found.join("%r")
      end

    end
  end
end
