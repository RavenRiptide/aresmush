module AresMUSH
  module Pf2e

    # A feat's prerequisites in the words Archives of Nethys uses: "expert in Athletics", "Power Attack",
    # "leaf order", "Strength +2". `feat/info` and the portal's feat card both read these.
    #
    # One row per `prereq` key, each turning the stored value into phrases. A key whose list means "all of
    # these" gives one phrase per item; a key whose list means "any of these" gives one phrase joined with
    # "or", as `meets_prereqs?` reads it. The level isn't a phrase: a feat shows its level on its own.
    module PrereqWords

      # The context a row may need: the classes the feat belongs to, which settle a subclass name two classes
      # share (an animal instinct or an animal order).
      PHRASES = {
        'ability' => lambda { |value, _context|
          Array(value).map do |entry|
            attribute, score = entry.to_s.split(%r{[/ ]}, 2)
            "#{attribute} #{signed((score.to_i - 10) / 2)}"
          end
        },
        'skill' => lambda { |value, _context| Array(value).map { |entry| skill_rank(entry) } },
        'orskill' => lambda { |value, _context| [ or_skills(Array(value)) ] },
        'anyskills' => lambda { |value, _context|
          Array(value).map do |entry|
            rank, count = entry.to_s.split('/')
            count = (count || 1).to_i
            "#{rank} in at least #{count == 1 ? 'one skill' : "#{count} skills"}"
          end
        },
        'tradition_skill' => lambda { |value, _context|
          Array(value).map do |entry|
            source, rank = entry.to_s.split('/')
            "#{rank} in the skill for the tradition of your #{source.to_s.downcase} spells"
          end
        },
        'recall_skill' => lambda { |value, _context| [ "#{value} in a skill with the Recall Knowledge action" ] },
        'feat' => lambda { |value, _context| Array(value).map(&:to_s) },
        'orfeat' => lambda { |value, _context| [ or_list(Array(value)) ] },
        'feature' => lambda { |value, _context|
          Array(value).map do |name|
            name = name.to_s.strip
            name.start_with?('!') ? "you don't have #{name.delete_prefix('!').strip}" : name
          end
        },
        'specialize' => lambda { |value, context|
          banned, wanted = Array(value).map { |one| one.to_s.strip }.reject(&:empty?).partition { |one| one.start_with?('!') }
          phrases = []
          phrases << or_list(wanted.map { |one| specialty(one, context) }) if wanted.any?
          banned.each { |one| phrases << "not #{specialty(one.delete_prefix('!'), context)}" }
          phrases
        },
        'heritage' => lambda { |value, _context|
          name = value.to_s.strip
          [ name.start_with?('!') ? "not #{name.delete_prefix('!').strip} heritage" : "#{name} heritage" ]
        },
        'orheritage' => lambda { |value, _context| [ "#{or_list(Array(value))} heritage" ] },
        'special' => lambda { |value, _context| Array(value).map { |one| one.to_s.downcase } },
        'speed' => lambda { |value, _context| Array(value).map { |type| "a #{type.to_s.downcase} Speed" } },
        'caster' => lambda { |value, _context| [ "ability to cast #{value}" ] },
        'tradition' => lambda { |value, _context| [ "ability to cast #{value} spells" ] },
        'innate_tradition' => lambda { |value, _context| [ "ability to cast #{or_list(Array(value))} innate spells" ] },
        'focus_spell' => lambda { |value, _context|
          [ "#{or_list(Array(value).map { |one| one.to_s.downcase })} focus spell" ]
        },
        'has_focus_pool' => lambda { |_value, _context| [ 'a focus pool' ] },
        'repertoire_spell' => lambda { |value, _context|
          Array(value).map { |one| "#{one.to_s.downcase} in your spell repertoire" }
        },
        'divine_font' => lambda { |value, _context| [ "#{or_list(Array(value))} divine font" ] },
        'sanctification' => lambda { |value, _context| [ "#{or_list(Array(value))} sanctification" ] },
        'ordeity' => lambda { |value, _context| [ "follower of #{or_list(Array(value))}" ] },
        'oralign' => lambda { |value, _context| [ "#{or_list(Array(value))} alignment" ] },
        'familiar' => lambda { |_value, _context| [ 'a familiar' ] },
        'stances' => lambda { |value, _context|
          count = value.to_i
          [ "at least #{count == 1 ? 'one stance feat' : "#{count} stance feats"}" ]
        },
        'combat_stats' => lambda { |value, _context|
          factor, rank = value.to_s.split('/')
          thing = case factor.to_s.downcase
                  when 'fortitude', 'reflex', 'will' then "#{factor.capitalize} saves"
                  when 'weapon' then 'at least one weapon or unarmed attack'
                  else factor
                  end
          [ "#{rank} in #{thing}" ]
        },
        'max_class_hp' => lambda { |value, _context|
          [ "a class granting no more Hit Points per level than #{value} + your Constitution modifier" ]
        }
      }.freeze

      # [ [ key, phrase ] ] in the order the prereq hash lists them.
      def self.lines(prereq, charclasses = [])
        return [] unless prereq.is_a?(Hash)

        context = { 'charclasses' => Array(charclasses).map(&:to_s) }

        prereq.flat_map do |key, value|
          next [] if key == 'level'

          row = PHRASES[key]

          unless row
            Global.logger.warn "No words for the feat prerequisite '#{key}'."
            next [ [ key, "#{key}: #{Array(value).join(', ')}" ] ]
          end

          row.call(value, context).map { |phrase| [ key, phrase ] }
        end
      end

      def self.signed(number)
        number.negative? ? number.to_s : "+#{number}"
      end

      # "a", "a or b", "a, b, or c".
      def self.or_list(items)
        items = items.map(&:to_s)

        case items.size
        when 0 then ''
        when 1 then items.first
        when 2 then items.join(' or ')
        else "#{items[0..-2].join(', ')}, or #{items.last}"
        end
      end

      # "Athletics/expert" to "expert in Athletics".
      def self.skill_rank(entry)
        skill, rank = entry.to_s.split('/')

        "#{rank} in #{skill}"
      end

      # "trained in Arcana or Nature" when every skill asks the same rank; otherwise each skill with its own.
      def self.or_skills(entries)
        pairs = entries.map { |entry| entry.to_s.split('/') }
        ranks = pairs.map(&:last).uniq

        return "#{ranks.first} in #{or_list(pairs.map(&:first))}" if ranks.size == 1

        or_list(entries.map { |entry| skill_rank(entry) })
      end

      # "leaf" to "leaf order", from the class whose subclasses include it and that class's `subclass_names`
      # label. A name written as a title ("Department of Mana Syntaxia") already says what it is.
      def self.specialty(name, context)
        name = name.to_s.strip
        return name if name.include?(' ') && name =~ /[A-Z]/

        table = Global.read_config('pf2e_specialty') || {}
        owners = table.select { |_charclass, options| options.is_a?(Hash) && options.keys.any? { |one| one.to_s.casecmp?(name) } }.keys
        owners = owners & context['charclasses'] if owners.size > 1 && (owners & context['charclasses']).any?

        label = owners.size == 1 ? (Global.read_config('pf2e', 'subclass_names') || {})[owners.first] : nil

        label ? "#{name.downcase} #{label.downcase}" : name.downcase
      end
    end
  end
end
