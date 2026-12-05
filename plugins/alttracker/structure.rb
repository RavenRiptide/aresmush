module AresMUSH
  class Player < Ohm::Model
    include ObjectModel
    include FindByName

    attribute :email
    attribute :name
    attribute :name_upcase
    attribute :codeword
    # The current ban's reason, or nil when the player isn't banned.
    attribute :banned
    # Every ban, newest last: reason, when, by whom, the characters and sites it covered, its trouble job, and when
    # and by whom it was lifted. Bans from before this was kept have no entry.
    attribute :ban_history, :type => DataType::Array, :default => []
    # Unread. The idle sweep that set it is gone, but live records still store it.
    attribute :mark_idle
    collection :characters, "AresMUSH::Character"

    index :name_upcase

    before_save :set_upcase_name

    before_delete :unlink_alts

    def unlink_alts
      self.characters.each do |c|
        c.update(player: nil)
      end
    end

    def set_upcase_name
      self.name_upcase = self.name.upcase
    end

    def current_ban
      return nil if !self.banned
      entry = (self.ban_history || []).last
      entry && !entry['lifted_at'] ? entry : nil
    end

  end

  class Character
    reference :player, "AresMUSH::Player"
  end
end
