module AresMUSH
  module AltTracker
    # The alt registration side of the stock `ban` and `ban/remove`, and `alt/unban`. Stock `ban` finds alts only
    # through AresCentral handles, which this game doesn't use, so Login.ban_player calls in here to cover every
    # character registered to the banned player's email, record the ban on the player, and block the email.
    module Bans

      # The characters a ban covers: the handle's alts, the character banned, and every character registered to
      # any of their players.
      def self.targets(model, handle_alts)
        chars = (handle_alts.to_a + [ model ]).uniq
        players = chars.map { |c| c.player }.compact.uniq
        (chars + players.map { |p| p.characters.to_a }.flatten).uniq
      end

      # The sentence the trouble job gains, naming the other characters the ban covers and their IPs.
      def self.alts_note(model, alts)
        others = alts.reject { |c| c == model }.sort_by { |c| c.name }
        return "" if others.empty?
        list = others.map { |c| c.last_ip.to_s.blank? ? c.name : "#{c.name} (IP: #{c.last_ip})" }
        "  " + t('alttracker.ban_job_alts', :names => list.join(", "))
      end

      # Runs after the stock steps, which blocked the banned character's own site, reset passwords, booted that
      # character, and opened the trouble job. Blocks every other alt's last IP, boots every other alt, and marks
      # each player banned with a history entry.
      def self.extend!(enactor, model, reason, alts, ban_message, job)
        sites = block_sites(alts, ban_message)

        alts.each do |alt|
          next if alt == model || alt.is_admin?
          Login.boot_char(enactor, alt, t('manage.you_have_been_banned'))
        end

        entry = {
          'reason' => reason,
          'at' => Time.now.to_i,
          'by' => enactor.name,
          'alts' => alts.map { |c| c.name }.sort,
          'sites' => sites,
          'message' => ban_message,
          'job' => job ? job.id : nil
        }
        alts.map { |c| c.player }.compact.uniq.each do |player|
          player.update(banned: reason, ban_history: (player.ban_history || []) + [ entry ])
        end
      end

      # Adds the ban's message to each alt's last IP on the site ban list, once, and returns the IPs.
      def self.block_sites(alts, ban_message)
        banned = Game.master.banned_sites || {}
        sites = alts.map { |c| c.last_ip.to_s }.reject { |s| s.blank? }.uniq
        sites.each do |site|
          existing = banned[site]
          next if existing && existing.split("\n\n").include?(ban_message)
          banned[site] = existing ? "#{existing}\n\n#{ban_message}" : ban_message
        end
        Game.master.update(banned_sites: banned)
        sites
      end

      # What `alt/unban` and the portal's Lift Ban do: finds the one banned player that target (an email or a name)
      # points at and lifts the ban. Returns { error: } or { message:, player:, unblocked: }.
      def self.unban(enactor, target)
        players = AltTracker.lookup_players(target, enactor)
        return { error: t('alttracker.no_player_found', :target => target) } if players.empty?

        banned = players.select { |p| p.banned }
        return { error: t('alttracker.player_not_banned', :target => target) } if banned.empty?
        return { error: t('alttracker.unban_ambiguous', :target => target) } if banned.count > 1

        player = banned.first
        unblocked = lift!(enactor, player)
        message = unblocked.empty? ?
          t('alttracker.unbanned_no_sites', :email => player.name) :
          t('alttracker.unbanned', :email => player.name, :sites => unblocked.join(", "))
        { message: message, player: player, unblocked: unblocked }
      end

      # Lifts a player's ban: clears the email ban, takes this ban's message off each site it blocked (removing a
      # site only when no other ban is left on it), marks the history entry lifted, and opens a trouble job.
      # Returns the sites it unblocked.
      def self.lift!(enactor, player)
        entry = player.current_ban
        unblocked = entry ? unblock_sites(entry['sites'] || [], entry['message']) : []

        history = (player.ban_history || []).map { |e| e.dup }
        if entry
          history[-1] = history[-1].merge('lifted_at' => Time.now.to_i, 'lifted_by' => enactor.name)
        end
        player.update(banned: nil, ban_history: history)

        sites = unblocked.empty? ? t('alttracker.unban_job_no_sites') : unblocked.join(", ")
        message = t('alttracker.unban_job', :name => enactor.name, :email => player.name, :sites => sites)
        Global.logger.warn message
        Jobs.create_job(Jobs.trouble_category, t('manage.ban_title'), message, Game.master.system_character)
        unblocked
      end

      def self.unblock_sites(sites, ban_message)
        banned = Game.master.banned_sites || {}
        unblocked = []
        sites.each do |site|
          next if !banned.has_key?(site)
          rest = banned[site].split("\n\n").reject { |part| part == ban_message }
          if rest.empty?
            banned.delete(site)
            unblocked << site
          else
            banned[site] = rest.join("\n\n")
          end
        end
        Game.master.update(banned_sites: banned)
        unblocked
      end

      # Players whose current ban blocked this site.
      def self.players_banned_at(site)
        Player.all.select { |p| p.current_ban && (p.current_ban['sites'] || []).include?(site) }
      end

      # The bans a just-removed site belonged to: whose, by whom, when, and the ban's sites still on the list. The
      # game's `ban/remove` and the portal's Banned page both say this.
      def self.removed_site_bans(site, viewer = nil)
        listed = Game.master.banned_sites || {}
        players_banned_at(site).map do |p|
          entry = p.current_ban
          others = (entry['sites'] || []).select { |s| s != site && listed.has_key?(s) }
          { site: site, email: p.name, by: entry['by'], date: Web.date(viewer, entry['at']), other_sites: others }
        end
      end

      # What staff see after `ban/remove <site>`: the player's ban still stands until `alt/unban`.
      def self.site_removed_note(site, viewer = nil)
        bans = removed_site_bans(site, viewer)
        return t('alttracker.ban_remove_general_note') if bans.empty?
        bans.map do |ban|
          others = ban[:other_sites]
          key = others.empty? ? 'ban_remove_note_no_sites' : (others.count == 1 ? 'ban_remove_note' : 'ban_remove_note_many')
          t("alttracker.#{key}", :site => site, :by => ban[:by], :email => ban[:email], :date => ban[:date], :sites => others.to_sentence)
        end.join("%R")
      end
    end
  end
end
