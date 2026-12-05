module AresMUSH
  module AltTracker
    # What the portal's Alt Registration tabs, Alt Lookup page, and Banned page draw. Registration is private: only
    # the character's own player (on any of their registered characters) and staff who manage alts see it.
    module Web

      def self.can_view?(viewer, char)
        Registration.same_player?(viewer, char) || Registration.can_manage?(viewer)
      end

      def self.blurb
        Website.format_markdown_for_html(Global.read_config("chargen", "registration_blurb"))
      end

      # The profile's custom fields: whether to draw the tab, and the intro an unregistered character's form shows.
      def self.profile_fields(char, viewer)
        return {} if !can_view?(viewer, char)
        { show_registration: true, registration_blurb: blurb }
      end

      def self.chargen_fields(char)
        { registration_blurb: blurb }
      end

      # The registration as the tab shows it to viewer, with what viewer may do: is_self (register or move this
      # character), is_own (change the email and code word), is_staff (the staff tools).
      def self.registration_view(char, viewer)
        player = char.player
        view = {
          name: char.name,
          can_view: true,
          registered: !!player,
          is_self: viewer == char,
          is_own: Registration.same_player?(viewer, char),
          is_staff: Registration.can_manage?(viewer)
        }
        return view if !player

        names = AltTracker.get_altlist_by_object(player)
        view.merge(
          email: player.name,
          codeword: player.codeword,
          characters: name_list(names),
          characters_text: names.to_sentence,
          banned: !!player.banned
        )
      end

      # A player as Alt Lookup shows them, with every ban newest first.
      def self.lookup_view(player, viewer)
        names = AltTracker.get_altlist_by_object(player)
        current = !!player.current_ban
        bans = (player.ban_history || []).reverse.each_with_index.map do |entry, i|
          ban_view(entry, player, viewer, i == 0 && current)
        end
        {
          email: player.name,
          codeword: player.codeword,
          characters: name_list(names),
          banned: !!player.banned,
          unrecorded_ban: player.banned && !current ? sentence(player.banned) : nil,
          bans: bans
        }
      end

      def self.ban_view(entry, player, viewer, current)
        alts = entry['alts'] || []
        {
          current: current,
          by: entry['by'],
          date: date(viewer, entry['at']),
          reason: sentence(entry['reason']),
          job: entry['job'],
          lifted_by: entry['lifted_by'],
          lifted_date: entry['lifted_at'] ? date(viewer, entry['lifted_at']) : nil,
          characters: name_list(alts),
          hint: ban_hint(alts, player, current)
        }
      end

      # Which of a ban's characters are gone, and, while the ban stands, which are still registered.
      def self.ban_hint(alts, player, current)
        gone = alts.select { |name| !Character.find_one_by_name(name) }
        lines = []
        if gone.any?
          lines << t(gone.count == 1 ? 'alttracker.web_gone_one' : 'alttracker.web_gone_many', :names => gone.to_sentence)
        end
        if current
          registered = player.characters.to_a.select { |c| alts.any? { |name| name.casecmp?(c.name) } }
          if registered.any?
            key = registered.all? { |c| c.is_approved? } ? 'web_still_approved' : 'web_still_registered'
            key = "#{key}_one" if registered.count == 1
            lines << t("alttracker.#{key}", :names => registered.map { |c| c.name }.sort.to_sentence)
          end
        end
        lines.empty? ? nil : lines.join(" ")
      end

      # Names with the text that goes before each, so the portal can write "Vael, Mirren, and Osk" with a link on
      # each name that is still a character.
      def self.name_list(names)
        count = names.count
        names.each_with_index.map do |name, i|
          before = if i == 0 then ""
                   elsif i < count - 1 then ", "
                   elsif count == 2 then " and "
                   else ", and "
                   end
          { name: name, before: before, exists: !!Character.find_one_by_name(name) }
        end
      end

      # A ban reason ends a sentence on the page, so give it a full stop if staff typed none.
      def self.sentence(text)
        text = text.to_s.strip
        text.empty? || text =~ /[.!?]\z/ ? text : "#{text}."
      end

      def self.date(viewer, epoch)
        return "" if !epoch
        OOCTime.localtime(viewer, Time.at(epoch.to_i)).strftime("%B %-d, %Y")
      end

      # What the Banned page says after staff remove a site: the ban it belonged to still stands. With no recorded
      # ban on the site, a general reminder.
      def self.site_removed_note(site, viewer)
        bans = Bans.removed_site_bans(site, viewer)
        return { general: true } if bans.empty?

        bans = bans.map do |ban|
          others = ban[:other_sites]
          ban.merge(other_sites: others.to_sentence, other_sites_many: others.count > 1)
        end
        { general: false, bans: bans }
      end
    end
  end
end
