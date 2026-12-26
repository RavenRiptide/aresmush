module AresMUSH
  module Pf2e

    # What a heritage gives that depends on the scene, where the game can't tell when it applies: a heritage's
    # `reminder` in config, shown on the sheet for the player and GM to apply. It is read when the sheet is shown,
    # so nothing is stored on the character.
    module HeritageReminder

      # The reminders for a character's heritage, and for one a feat lends the benefits of (`heritage_reminder:
      # chosen`, which reads the feat's own choice): Sil Atavism.
      def self.of(char)
        names = [ (char.pf2_base_info || {})['heritage'] ] + lent(char)

        names.reject(&:blank?).uniq.filter_map { |name| (Global.read_config('pf2e_heritage', name) || {})['reminder'].presence }
      end

      def self.lent(char)
        feats = Global.read_config('pf2e_feats') || {}

        Pf2e.feats_in_play(char).uniq.select { |feat| (feats[feat] || {})['heritage_reminder'] }
            .flat_map { |feat| Pf2e.choice_labels_for(char, feat) }
      end
    end
  end
end
