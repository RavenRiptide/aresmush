module AresMUSH
  module AltTracker
    # Staff try not to unapprove characters who have played, so stock `app/unapprove` asks for `=confirm` before
    # unapproving a character with scenes or encounters. Called from Chargen::AppUnapproveCmd.
    module Unapprove

      def self.scene_count(char)
        Scene.all.select { |s| s.owner == char || s.participants.include?(char) }.count
      end

      # Ended encounters are kept (is_active false), so this counts every encounter the character took part in.
      def self.encounter_count(char)
        return 0 if !Pf2e.is_enabled?
        PF2Encounter.all.select { |e| e.characters.include?(char) }.count
      end

      # The warning to show instead of unapproving, or nil when unapproving can go ahead.
      def self.warning(char, confirmed)
        return nil if confirmed
        scenes = scene_count(char)
        encounters = encounter_count(char)
        return nil if scenes == 0 && encounters == 0

        played = []
        played << t(scenes == 1 ? 'alttracker.played_one_scene' : 'alttracker.played_scenes', :count => scenes) if scenes > 0
        played << t(encounters == 1 ? 'alttracker.played_one_encounter' : 'alttracker.played_encounters', :count => encounters) if encounters > 0
        t('alttracker.unapprove_warning', :name => char.name, :played => played.join(t('alttracker.played_and')))
      end

      def self.confirmed?(arg)
        arg.to_s.strip.downcase == "confirm"
      end
    end
  end
end
