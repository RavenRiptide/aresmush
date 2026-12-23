module AresMUSH
  module EaEvents

    # ---- The limit, the roster, and the waitlist ------------------------------------------------
    #
    # Nothing records who is on the roster. The first `max_players` sign-ups, by the time they
    # signed up, are the roster and the rest are the waitlist, so a cancellation or a change to the
    # limit moves people between the two without anything else being written. Changing a sign-up's
    # comment keeps its place, because the stock plugin updates the comment on the existing record.

    # The player limit, or nil for none.
    def self.max_players(event)
      limit = event.max_players.to_i
      limit > 0 ? limit : nil
    end

    # Sign-ups in the order they were made. The stock ordered_signups sorts by created_at, which
    # is whole seconds, so two sign-ups in the same second could swap places between one look and
    # the next - and swap who is on the roster. Record ids only go up, so they break the tie.
    def self.ordered_signups(event)
      event.signups.to_a.sort_by { |s| s.id.to_i }
    end

    def self.roster(event)
      limit = EaEvents.max_players(event)
      signups = EaEvents.ordered_signups(event)
      limit ? signups.first(limit) : signups
    end

    def self.waitlist(event)
      limit = EaEvents.max_players(event)
      limit ? EaEvents.ordered_signups(event).drop(limit) : []
    end

    def self.is_full?(event)
      limit = EaEvents.max_players(event)
      !!limit && event.signups.count >= limit
    end

    def self.roster_ids(event)
      EaEvents.roster(event).map { |s| s.id }
    end

    # 1 for the first person waiting, or nil when the character isn't on the waitlist.
    def self.waitlist_position(event, char)
      index = EaEvents.waitlist(event).index { |s| s.character == char }
      index ? index + 1 : nil
    end

    def self.is_waitlisted?(event, char)
      !!EaEvents.waitlist_position(event, char)
    end

    # Whether any of the player's characters is waiting, the way the stock is_signed_up? counts
    # sign-ups across alts.
    def self.any_alt_waitlisted?(event, char)
      return false if !char
      AresCentral.alts(char).any? { |alt| EaEvents.is_waitlisted?(event, alt) }
    end

    # ---- Changing the limit and the flag --------------------------------------------------------

    # Sets the limit (nil for none) and tells everyone it moved. Returns the characters who moved
    # onto the roster and the ones who moved to the waitlist, in that order.
    def self.set_max_players(event, limit)
      before = EaEvents.roster_ids(event)
      event.update(max_players: limit)

      after = EaEvents.roster(event)
      promoted = after.reject { |s| before.include?(s.id) }.map { |s| s.character }.compact
      demoted = EaEvents.ordered_signups(event).select { |s| before.include?(s.id) && !after.include?(s) }
                     .map { |s| s.character }.compact

      promoted.each { |c| EaEvents.notify_promoted(event, c) }
      demoted.each do |c|
        EaEvents.notify(c, event, t('eaevents.moved_to_waitlist_notice', :title => event.title,
          :limit => limit, :position => EaEvents.waitlist_position(event, c)))
      end

      [ promoted, demoted ]
    end

    # Sets the death-consent flag. Turning it on tells everyone signed up or waiting, since they
    # signed up for an event that didn't carry that risk; turning it off tells no one.
    def self.set_death_consent(event, on)
      was_on = !!event.death_consent
      event.update(death_consent: on)
      return if !on || was_on

      event.signups.each do |s|
        next if !s.character
        EaEvents.notify(s.character, event, t('eaevents.death_consent_added_notice',
          :title => event.title, :num => EaEvents.event_number(event),
          :wiki_title => EaEvents.death_consent_wiki_title, :wiki_url => EaEvents.death_consent_wiki_url))
      end
    end

    # The wiki page that explains death-consent events. The game gets the full URL, since a
    # MUSH client can't follow a relative link; the portal links by page name.
    def self.death_consent_wiki_page
      Global.read_config("eaevents", "death_consent_wiki_page")
    end

    def self.death_consent_wiki_title
      Global.read_config("eaevents", "death_consent_wiki_title")
    end

    def self.death_consent_wiki_url
      "#{Game.web_portal_url}/wiki/#{EaEvents.death_consent_wiki_page}"
    end

    # The "Death Consent:" line on `event <#>`, in the screen-reader form if `screen_reader`.
    def self.death_consent_line(screen_reader)
      key = screen_reader ? 'eaevents.sr_death_consent_yes' : 'eaevents.death_consent_yes'
      t(key, :wiki_title => EaEvents.death_consent_wiki_title, :wiki_url => EaEvents.death_consent_wiki_url)
    end

    # Notifies whoever moved onto the roster since `roster_before` (from roster_ids) was taken.
    # The stock cancel_signup calls this after it deletes a sign-up.
    def self.notify_promotions(event, roster_before)
      EaEvents.roster(event).each do |s|
        next if roster_before.include?(s.id) || !s.character
        EaEvents.notify_promoted(event, s.character)
      end
    end

    def self.notify_promoted(event, char)
      EaEvents.notify(char, event, t('eaevents.promoted_notice', :title => event.title, :name => char.name))
    end

    # A notice on the web portal, and the same line in game if the character is connected.
    def self.notify(char, event, message)
      Login.notify(char, :event, message, event.id)
      Login.emit_ooc_if_logged_in(char, message)
    end

    # The event's number in the `events` list, which is what event commands take.
    def self.event_number(event)
      index = Event.sorted_events.index(event)
      index ? index + 1 : "?"
    end

    # ---- The event's scene ----------------------------------------------------------------------
    #
    # The stock create_event_scene starts a public temp-room scene titled after the event and
    # invites the roster. These fill in the rest from the event and keep each event to one
    # unfinished scene.

    # The event's scene while it is still running, or nil when there is none, it has finished,
    # or it has been deleted, so the next try makes a new one.
    def self.open_event_scene(event)
      scene = event.scene
      scene && !scene.completed ? scene : nil
    end

    # Adds the enactor to the event's open scene and returns it, or nil when there isn't one.
    def self.join_open_event_scene(event, enactor)
      scene = EaEvents.open_event_scene(event)
      return nil if !scene
      Scenes.add_participant(scene, enactor, enactor)
      scene
    end

    # Copies the event's description, start date (in IC time), content warning, and tags onto a
    # new scene, makes it an Event scene if the game has that type, and records it on the event.
    def self.apply_event_details(scene, event)
      updates = {
        summary: event.description,
        content_warning: event.content_warning
      }
      updates[:icdate] = ICTime.convert_to_ictime(event.starts).strftime("%Y-%m-%d") if event.starts
      updates[:scene_type] = "Event" if (Scenes.scene_types || []).include?("Event")
      scene.update(updates)
      Website.update_tags(scene, event.content_tags)
      event.update(scene: scene)
    end

    # ---- What players see -----------------------------------------------------------------------

    # What the game says to someone who just signed up (or changed their comment), with a note
    # when the character is outside the event's level range.
    def self.signup_message(event, char)
      position = EaEvents.waitlist_position(event, char)
      note = EaEvents.level_note(event, char)
      if (position)
        message = t('eaevents.signed_up_waitlisted', :title => event.title, :position => position)
        return note ? "#{message}%r#{note}" : message
      end
      note ? t('eaevents.signed_up_with_note', :note => note) : t('events.signed_up')
    end

    # "Lvl 5 Wizard" (or "Level 5 Wizard" in the :long form screen readers get), or blank for a
    # character without a class (no sheet yet).
    def self.class_label(char, form = :short)
      return "" if !char
      charclass = (char.pf2_base_info || {})['charclass']
      return "" if charclass.blank?
      key = form == :long ? 'eaevents.class_label_long' : 'eaevents.class_label'
      t(key, :level => char.pf2_level, :charclass => charclass)
    end

    # The player count in words: "5 of 5, full, 2 on the waitlist", "3 of 6", or
    # "4 signed up, no limit".
    def self.screen_reader_players(event)
      count = event.signups.count
      limit = EaEvents.max_players(event)
      return t('eaevents.sr_players_no_limit', :count => count) if !limit

      waiting = EaEvents.waitlist(event).count
      if (waiting > 0)
        t('eaevents.sr_players_waitlist', :count => limit, :limit => limit, :waiting => waiting)
      elsif (count >= limit)
        t('eaevents.sr_players_full', :count => count, :limit => limit)
      else
        t('eaevents.sr_players_open', :count => count, :limit => limit)
      end
    end

    # The roster's average level to at most two decimal places, without trailing zeros ("4.67",
    # "5.2", "5"), for the organizer's encounter math; nil with nobody on the roster. The waitlist
    # isn't the party, so it doesn't count. Only approved characters can sign up, so everyone on
    # the roster has a real level.
    def self.average_level(event)
      levels = EaEvents.roster(event).map { |s| s.character }.compact.map { |c| c.pf2_level.to_i }
      return nil if levels.empty?
      format("%.2f", levels.sum.to_f / levels.count).sub(/0+\z/, "").sub(/\.\z/, "")
    end

    # "5/5 (Full) - 2 on the waitlist", "3/6", or "4 signed up" with no limit.
    def self.players_summary(event)
      count = event.signups.count
      limit = EaEvents.max_players(event)
      return t('eaevents.players_no_limit', :count => count) if !limit

      waiting = EaEvents.waitlist(event).count
      if (waiting > 0)
        t('eaevents.players_waitlist', :count => [count, limit].min, :limit => limit, :waiting => waiting)
      elsif (count >= limit)
        t('eaevents.players_full', :count => count, :limit => limit)
      else
        t('eaevents.players_open', :count => count, :limit => limit)
      end
    end

    # ---- The web portal -------------------------------------------------------------------------

    # Added to each sign-up the event page shows.
    def self.signup_web_fields(signup)
      char = signup.character
      fit = signup.event ? EaEvents.level_fit(signup.event, char) : nil
      {
        level: char ? char.pf2_level : nil,
        charclass: char ? ((char.pf2_base_info || {})['charclass'] || "") : "",
        class_label: EaEvents.class_label(char),
        level_fit: fit ? t("eaevents.web_#{fit}_range") : nil
      }
    end

    # Added to the event page. `signups` is the list the stock handler built; it is put back in
    # this plugin's order (see ordered_signups) by character name, which is unique within an
    # event, and split at the limit into the roster and the waitlist. Each entry also gets its
    # place ("1.", or "W1" on the waitlist), since the portal has no arithmetic helper to number them.
    def self.event_web_fields(event, signups)
      limit = EaEvents.max_players(event)
      order = EaEvents.ordered_signups(event).map { |s| s.char_name }
      signups = signups.sort_by { |h| order.index(h[:char][:name]) || order.count }
      roster = limit ? signups.first(limit) : signups
      waitlist = limit ? signups.drop(limit) : []
      range = EaEvents.level_range(event)
      {
        max_players: limit,
        death_consent: !!event.death_consent,
        open_scene_id: EaEvents.open_event_scene(event)&.id,
        min_level: range ? range[0] : nil,
        max_level: range ? range[1] : nil,
        level_range: EaEvents.level_range_label(range),
        tiers_wiki_page: Global.read_config("eaevents", "tiers_wiki_page"),
        tiers_wiki_title: Global.read_config("eaevents", "tiers_wiki_title"),
        death_consent_wiki_page: EaEvents.death_consent_wiki_page,
        death_consent_wiki_title: EaEvents.death_consent_wiki_title,
        is_full: EaEvents.is_full?(event),
        players_summary: EaEvents.players_summary(event),
        # The portal shows this only to someone who can manage the event. It isn't hidden from
        # the API, since each sign-up's level is already public on the roster.
        average_level: EaEvents.average_level(event),
        roster_count: roster.count,
        roster: roster.each_with_index.map { |s, i| s.merge(position: "#{i + 1}.") },
        waitlist: waitlist.each_with_index.map { |s, i| s.merge(position: "W#{i + 1}") }
      }
    end

    # Added to each row of the events list.
    def self.event_list_web_fields(event, enactor)
      limit = EaEvents.max_players(event)
      waiting = EaEvents.waitlist(event).count
      {
        death_consent: !!event.death_consent,
        level_range: EaEvents.event_level_label(event, :short),
        is_waitlisted: EaEvents.any_alt_waitlisted?(event, enactor),
        players: limit ? "#{[event.signups.count, limit].min} / #{limit}#{EaEvents.is_full?(event) ? ' · Full' : ''}" : t('eaevents.players_no_limit', :count => event.signups.count),
        players_note: !limit ? t('eaevents.no_limit') : (waiting > 0 ? t('eaevents.waiting_count', :waiting => waiting) : "")
      }
    end

    # Checks the portal's create and edit forms. Returns an error message, or nil.
    def self.check_web_fields(args)
      EaEvents.parse_limit(args['max_players'])[1] || EaEvents.parse_web_level_range(args)[1]
    end

    # Saves the portal form's limit, flag, and level range. Run after check_web_fields passes.
    def self.save_web_fields(event, args)
      limit, error = EaEvents.parse_limit(args['max_players'])
      return if error
      range, error = EaEvents.parse_web_level_range(args)
      return if error

      EaEvents.set_max_players(event, limit) if limit != EaEvents.max_players(event)
      EaEvents.set_death_consent(event, "#{args['death_consent']}".downcase == "true")
      EaEvents.set_level_range(event, range) if range != EaEvents.level_range(event)
    end

    # The form's From and To levels as a range. Both blank is no range; one blank is that level
    # alone. Returns [[min, max] or nil, error or nil].
    def self.parse_web_level_range(args)
      ends = [ args['min_level'], args['max_level'] ].map { |v| "#{v}".strip }.reject { |v| v.blank? }
      return [ nil, nil ] if ends.empty?
      return [ nil, t('eaevents.invalid_level_range', :cap => EaEvents.level_cap) ] if ends.any? { |v| v !~ /\A\d+\z/ }
      EaEvents.parse_level_range(ends.join("-"))
    end

    # Blank or "none" is no limit. Returns [limit or nil, error or nil].
    def self.parse_limit(value)
      text = "#{value}".strip.downcase
      return [ nil, nil ] if text.blank? || text == "none"
      return [ text.to_i, nil ] if text =~ /\A\d+\z/ && text.to_i > 0
      [ nil, t('eaevents.invalid_limit') ]
    end
  end
end
