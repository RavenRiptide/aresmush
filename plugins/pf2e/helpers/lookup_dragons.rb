module AresMUSH
  module Pf2e
    module Lookup

      # Ea's dragons as the Pathfinder Compendium shows them, from `pf2e_dragons.yml`. Each kept dragon carries the
      # tradition, breath damage type, save and breath shape `scripts/ea_dragons.py` copies there from Dragon Form.
      module Dragons

        FACTS = %w{tradition damage save breath}.freeze

        HEADINGS = [ 'Tradition', 'Breath Damage', 'Save', 'Breath' ].freeze

        # { "Avarice" => { "name" => "Avarice", "tradition" => "occult", ... } }, by Ea name.
        def self.rows
          replaces = Global.read_config('pf2e_dragons', 'replaces') || {}

          replaces.values.select { |row| row.is_a?(Hash) && row['name'] }.to_h { |row| [ row['name'].to_s, row ] }
        end

        def self.facts(name)
          rows[name.to_s]
        end

        # "Avarice: occult, poison, Fortitude, cone", or nil for a name that isn't one of Ea's dragons.
        def self.line(name)
          row = facts(name)
          return nil unless row

          details = FACTS.map { |key| row[key] }.compact

          details.empty? ? name.to_s : "#{name}: #{details.join(', ')}"
        end
      end
    end
  end
end
