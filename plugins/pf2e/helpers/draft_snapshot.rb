module AresMUSH
  module Pf2e

    # What a character's draft looks like, and how to move it back to an earlier shape.
    #
    # A draft lives in attributes on the character, the skill and ability rows, the three rows the
    # character references (their magic, their combat proficiencies and their hit points), and their
    # spellcasting entries, which hold every focus spell. A snapshot reads all of them; a diff of two
    # snapshots holds only what changed, with the value from the `before` side; restoring writes
    # those values back.
    #
    # Attributes are taken by rule rather than by list - everything the chargen and advancement
    # code can write, minus the few things a draft does not own. A list would have to be extended
    # whenever an attribute is added, and the failure mode of forgetting is a value that silently
    # does not come back. The rule covers a new attribute on its own.
    module DraftSnapshot

      # Not part of a draft: a balance, a condition, a display preference, or a timestamp. Undoing
      # a pick must not take back an XP award that happened to land during the same command.
      NOT_DRAFT = %w{
        pf2_xp pf2_money pf2_conditions pf2_is_dead pf2_viewsheet
        pf2_roll_aliases pf2_known_for pf2_gear pf2_invested_list pf2_ledger_entries
      }.freeze

      # Attributes outside the pf2_ prefix that a draft does own.
      ALSO_DRAFT = %w{chargen_stage advancing}.freeze

      def self.attrs
        @attrs ||= (Character.attributes.map(&:to_s).select { |a| a.start_with?('pf2_') } + ALSO_DRAFT)
          .reject { |a| NOT_DRAFT.include?(a) }
          .sort
          .freeze
      end

      # The rows a draft writes besides the character's own attributes: one each, reached by a
      # reference. `transient` names what belongs to play rather than to the build - undoing a pick
      # must not heal the damage a character took while they were making it.
      #
      # A caster's focus pool is not in that list. It holds the maximum, which a level raises, in
      # the same hash as what is left of it, and putting the maximum back is the point. Undoing a
      # pick therefore also puts back the focus points spent during the same draft, which a rest or
      # a refocus restores anyway.
      SIDE_MODELS = {
        'magic' => { 'model' => 'PF2Magic', 'transient' => %w{spells_prepared spells_today prepared_lists slot_pairs} },
        'combat' => { 'model' => 'Pf2eCombat', 'transient' => [] },
        'hp' => { 'model' => 'Pf2eHP', 'transient' => %w{damage temp_max temp_current temp_hp} }
      }.freeze

      # When a row was created and last saved is the record's own bookkeeping, not part of a build. A save
      # that changes no value still moves `updated_at`, and reading it would record a step that changed
      # nothing and make `DraftJournal.stale?` refuse an undo.
      BOOKKEEPING = %w{created_at updated_at}.freeze

      def self.side_attrs(name)
        row = SIDE_MODELS[name]

        AresMUSH.const_get(row['model']).attributes.map(&:to_s) - row['transient'] - BOOKKEEPING
      end

      def self.read_side(char, name)
        row = char.send(name)

        return {} unless row

        side_attrs(name).each_with_object({}) { |a, h| h[a] = row.send(a) }
      end

      # What a side slice's delta holds when the row did not exist on the before side. A string,
      # because a journal step keeps its deltas as JSON.
      ABSENT = '_absent'.freeze

      # A row the before side did not have goes back to its factory defaults rather than being
      # deleted: the character references it, and every other path treats a defaulted row as a
      # blank one. Leaving it as it was is what let a rewound base options stage keep the first
      # class's spellcasting, armor and saves when the player picked a different class.
      #
      # A nil value on a row that did exist is a single attribute that was unset, and stays as it is.
      def self.write_side(char, name, values)
        row = char.send(name)

        return unless row

        if values[ABSENT]
          AresMUSH.const_get(SIDE_MODELS[name]['model']).factory_default(char)
          return
        end

        values.each_pair { |a, v| row.update(a.to_sym => v) unless v.nil? }
      end

      def self.side_slice(name)
        {
          'read' => lambda { |char| DraftSnapshot.read_side(char, name) },
          'write' => lambda { |char, values| DraftSnapshot.write_side(char, name, values) }
        }
      end

      # One row per place a draft is held: how to read it, and how to write one back.
      SLICES = {
        'attrs' => {
          'read' => lambda { |char| DraftSnapshot.attrs.each_with_object({}) { |a, h| h[a] = char.send(a) } },
          'write' => lambda { |char, values| values.each_pair { |a, v| char.update(a.to_sym => v) } }
        },
        'skills' => {
          'read' => lambda { |char| DraftSnapshot.skill_ranks(char) },
          'write' => lambda { |char, values|
            values.each_pair do |name, held|
              row = Pf2eSkills.find_skill(name, char) || Pf2eSkills.create_skill_for_char(name, char)

              # No entry on the before side means the step created the row. An untrained row is how
              # a skill goes away: the row itself is kept, because that is what the game does with a
              # skill nobody has trained.
              rank, cg_skill = held || [ 'untrained', false ]

              row.update(:prof_level => rank, :cg_skill => cg_skill)
            end
          }
        },
        'abilities' => {
          'read' => lambda { |char| DraftSnapshot.ability_scores(char) },
          'write' => lambda { |char, values|
            # A score of nil means the step created the row. Committing base options does that, after
            # the info checkpoint is taken, and the stage then boosts the new rows - so the row goes
            # back to the score it was created with, not the one the boosts left it at.
            values.each_pair do |name, score|
              Ledger.apply_ability_score(char, name, score.nil? ? 10 : score)
            end
          }
        },
        'magic' => side_slice('magic'),
        'combat' => side_slice('combat'),
        'hp' => side_slice('hp'),
        # A collection on the character, not an attribute of the magic row, so the magic slice does
        # not see it. Without this a rewound feat left the focus spell it granted behind, and taking
        # the feat again granted a second one.
        'spellcasting' => {
          'read' => lambda { |char| DraftSnapshot.entries(char) },
          'write' => lambda { |char, values| DraftSnapshot.write_entries(char, values) }
        }
      }.freeze

      # What a spellcasting entry holds that belongs to play rather than to the build: the spells
      # prepared today and the uses spent, kept out for the reason SIDE_MODELS keeps its transients.
      ENTRY_TRANSIENT = %w{prepared uses}.freeze

      # An entry is identified by name, category and source together, as Entries.store! finds one.
      def self.entry_key(held)
        [ held['name'], held['category'], held['granted_by'] ].map(&:to_s).join('|')
      end

      def self.entries(char)
        return {} unless char.respond_to?(:spellcasting_entries)

        char.spellcasting_entries.to_a.each_with_object({}) do |row, held|
          values = row.to_h.reject { |field, _v| ENTRY_TRANSIENT.include?(field) }

          held[entry_key(values)] = values
        end
      end

      # No entry on the before side means the step created it, so it goes. An entry the step took
      # away is made again.
      def self.write_entries(char, values)
        return unless char.respond_to?(:spellcasting_entries)

        rows = char.spellcasting_entries.to_a.group_by { |row| entry_key(row.to_h) }

        values.each_pair do |key, held|
          found = Array(rows[key])

          if held.nil?
            found.each { |row| row.delete }
            next
          end

          row = found.first || Pf2eSpellcastingEntry.create(:character => char, :name => held['name'])

          row.update(held.reject { |field, _v| field == 'name' }.transform_keys(&:to_sym))
        end
      end

      # Every skill row's rank, in two round trips rather than one per row.
      #
      # A character holds a row for every skill the game defines - 255 of them - and
      # `char.skills.to_a` builds an object per row, each its own HGETALL. A snapshot is taken on
      # every draft command a player types, on the one reactor thread the whole game shares, so the
      # rows are read in one pipeline instead: 1.4 ms for a whole snapshot rather than twenty.
      def self.skill_ranks(char)
        ids = char.skills.ids

        return {} if ids.empty?

        ids.each { |id| Ohm.redis.queue('HGETALL', Pf2eSkills.key[id]) }

        Ohm.redis.commit.each_with_object({}) do |flat, ranks|
          row = Hash[*Array(flat)]

          next if row['name'].blank?

          ranks[row['name']] = [ row['prof_level'], row['cg_skill'] == 'true' ]
        end
      end

      # The six ability scores, read the same way and for the same reason.
      def self.ability_scores(char)
        ids = char.abilities.ids

        return {} if ids.empty?

        ids.each { |id| Ohm.redis.queue('HGETALL', Pf2eAbilities.key[id]) }

        Ohm.redis.commit.each_with_object({}) do |flat, scores|
          row = Hash[*Array(flat)]

          next if row['name'].blank?

          scores[row['name']] = row['base_val'].to_i
        end
      end

      def self.of(char)
        SLICES.each_with_object({}) { |(name, slice), shot| shot[name] = slice['read'].call(char) }
      end

      # What to write to turn `after` back into `before`: the before value of every key the two
      # disagree on, and nothing for a slice they agree on entirely.
      #
      # A slice the before side does not hold at all is skipped. A checkpoint or journal step saved
      # before that slice existed would otherwise read as "nothing there", and restoring it would
      # delete every row the slice covers.
      def self.diff(before, after)
        SLICES.keys.each_with_object({}) do |name, delta|
          next unless before.key?(name)

          was = before[name] || {}
          now = after[name] || {}

          # A row that exists reads as every one of its attributes, so an empty side slice is a
          # row the step created. Its values alone would read as attributes that were nil.
          if SIDE_MODELS.key?(name) && was.empty? && !now.empty?
            delta[name] = { ABSENT => true }
            next
          end

          changed = (was.keys | now.keys).reject { |key| was[key] == now[key] }

          next if changed.empty?

          # A key present only in `now` is one the step created. Writing the before value back is
          # how it goes away, and a nil skill rank reads as untrained.
          delta[name] = changed.each_with_object({}) { |key, slice| slice[key] = was[key] }
        end
      end

      # A short, stable fingerprint of a whole snapshot. Sorted so two equal drafts agree whatever
      # order Ohm handed their rows back in.
      def self.digest(shot)
        Digest::SHA1.hexdigest(stable(shot).to_s)
      end

      def self.stable(value)
        case value
        when Hash then value.keys.map(&:to_s).sort.map { |key| [ key, stable(value[key] || value[key.to_sym]) ] }
        when Array then value.map { |v| stable(v) }
        else value.to_s
        end
      end

      def self.restore!(char, delta)
        Array(delta).each do |name, values|
          SLICES[name]['write'].call(char, values) if SLICES.key?(name)
        end

        Character[char.id]
      end
    end
  end
end
