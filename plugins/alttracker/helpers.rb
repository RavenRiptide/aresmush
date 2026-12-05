module AresMUSH
  module AltTracker

    def self.find_player_by_email(email, char)
      result = ClassTargetFinder.find(email, Player, char)
        if result.found?
          player = result.target
        else
          player = nil
        end
      return player
    end

    def self.find_alts_by_email(email, char)
      player = self.find_player_by_email(email, char)
      return nil unless player
      alts = player.characters.map { |c| c.name }
    end

    def self.get_altlist_by_name(name)
      char = Character.find_one_by_name(name)
      return false unless char.player
      alts = char.player.characters.map { |c| c.name }.sort
    end

    def self.get_altlist_by_object(player)
      alts = player.characters.map { |c| c.name }.sort
    end

    VALID_EMAIL = /\A([\w+\-].?)+@[a-z\d\-]+(\.[a-z]+)*\.[a-z]+\z/i

    def self.is_email?(text)
      !!(text.to_s =~ VALID_EMAIL)
    end

    # The players a lookup by email or character name finds. An email finds its player. A name finds the
    # character's player, plus any banned player who had a character with that name when banned, so a ban can
    # still be found after its characters are renamed or deleted.
    def self.lookup_players(target, char)
      if is_email?(target)
        player = find_player_by_email(target, char)
        return player ? [ player ] : []
      end

      found = []
      current = Character.find_one_by_name(target)&.player
      found << current if current
      banned = Player.all.select do |p|
        (p.ban_history || []).any? { |entry| (entry['alts'] || []).any? { |name| name.casecmp?(target.to_s) } }
      end
      (found + banned).uniq
    end

  end
end
