module AresMUSH
  module AltTracker
    class AltsDisplayTemplate < ErbTemplateRenderer

      attr_accessor :player, :viewer

      def initialize(player, viewer)
        @player = player
        @viewer = viewer
        super File.dirname(__FILE__) + "/alts_display.erb"
      end

      def title
        t('alttracker.alts_title', :email => @player.name)
      end

      def codeword_line
        "%xh#{t('alttracker.codeword_label')}%xn #{@player.codeword}"
      end

      def characters_line
        names = AltTracker.get_altlist_by_object(@player)
        list = names.empty? ? t('alttracker.no_characters') : names.join(", ")
        "%xh#{t('alttracker.characters_label')}%xn #{list}"
      end

      # Newest first.
      def bans
        (@player.ban_history || []).reverse
      end

      # A ban from before the game kept a record has a reason but no history entry.
      def unrecorded_ban?
        @player.banned && !@player.current_ban
      end

      def unrecorded_ban_line
        t('alttracker.ban_unrecorded', :reason => @player.banned)
      end

      def ban_lines(entry)
        lines = [ t('alttracker.ban_line', :by => entry['by'], :date => date(entry['at']), :reason => entry['reason']) ]
        lines << t('alttracker.ban_job_line', :job => entry['job']) if entry['job']
        lines << t('alttracker.ban_alts_line', :names => (entry['alts'] || []).join(", "))
        if entry['lifted_at']
          lines << t('alttracker.ban_lifted_line', :by => entry['lifted_by'], :date => date(entry['lifted_at']))
        end
        lines
      end

      def date(epoch)
        epoch ? OOCTime.local_long_timestr(@viewer, Time.at(epoch.to_i)) : ""
      end

    end
  end
end
