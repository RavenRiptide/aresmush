module AresMUSH
  module Pf2e
    module Lookup

      # Game text to HTML for a card: `%r` line breaks (two make a paragraph), table rows (`a | b`), `%t`,
      # `**bold**`, `*italic*`, `` `code` ``, and the action tokens `[1]` `[2]` `[3]` `[r]` `[f]`. Everything
      # else is escaped, and colour codes are dropped. It deliberately skips the wiki's markdown, which runs
      # every wiki extension and the site's HTML setting over the text.
      module Text

        ICONS = {
          '1' => [ '1action', 'One action' ],
          '2' => [ '2action', 'Two actions' ],
          '3' => [ '3action', 'Three actions' ],
          'r' => [ 'react', 'Reaction' ],
          'f' => [ 'freeact', 'Free action' ]
        }.freeze

        ICON_PATH = '/game/uploads/theme_images'.freeze

        # Foundry writes an activation's cost as a letter after its bold label: "**Activate** A (manipulate)".
        GLYPHS = { 'A' => '1', 'D' => '2', 'T' => '3', 'R' => 'r', 'F' => 'f' }.freeze

        # The words that open a line of Foundry text, which writes them without bold. The proficiency ranks
        # open the lines of a skill action's sample tasks.
        LEADERS = [ 'Critical Success', 'Critical Failure', 'Success', 'Failure', 'Trigger', 'Requirements',
                    'Frequency', 'Effect', 'Special', 'Cost', 'Activate',
                    'Untrained', 'Trained', 'Expert', 'Master', 'Legendary' ].freeze

        # A skill action's heading for its sample tasks, a line of its own: "Sample Balance Tasks".
        SAMPLE_TASKS = /^Sample [^\n]{1,40} Tasks$/

        def self.icon(code)
          file, alt = ICONS[code.to_s.downcase]
          return '' unless file

          "<img class=\"pf2-action\" src=\"#{ICON_PATH}/#{file}-w.webp\" alt=\"#{alt}\">"
        end

        # `leaders: true` bolds the leaders that open a line. `link_spells: true` links an italic spell name.
        def self.to_html(text, leaders: false, link_spells: false)
          text = text.to_s
          return '' if text.strip.empty?

          html = CGI.escapeHTML(text.gsub(/%[xX](?:\d{1,3}|[a-zA-Z])/, ''))
          html = html.gsub(/%r/i, "\n").gsub(/%t/i, '&emsp;')
          html = bold_leaders(html) if leaders
          html = html.gsub(/`([^`\n]+)`/) { "<code>#{$1}</code>" }
          html = html.gsub(/(\*\*Activate[^*]*\*\*) ([ADTRF])(?= )/) { "#{$1} [#{GLYPHS[$2]}]" }
          html = html.gsub(/\*\*(.+?)\*\*/m) { "<strong>#{$1}</strong>" }
          html = html.gsub(/(?<![\w*])\*([^*\n]+?)\*(?![\w*])/) { italic($1, link_spells) }
          html = html.gsub(/\[([123rfRF])\]/) { icon($1) }

          paragraphs(html)
        end

        # The same, for a stat line: no paragraphs.
        def self.inline(text, link_spells: false)
          to_html(text, link_spells: link_spells).gsub('</p><p>', '<br>').delete_prefix('<p>').delete_suffix('</p>')
        end

        # Each condition and basic action the Compendium has, named in card HTML, as a link to its card, as Archives of
        # Nethys links them. A condition matches in any case and takes its value with it ("frightened 1"). An action
        # matches only capitalized, as rules text writes one, and with an -s, -es, -d or -ed ending ("Strides"), so
        # "aid" in running text stays a word; and not right after another capitalized word, where it is part of a longer
        # name ("Badger Rage"). Tags, and text already inside a link, are left alone.
        def self.link_rules(html)
          pattern = rules_pattern
          return html.to_s unless pattern

          linked = 0
          html.to_s.split(/(<[^>]+>)/).map do |piece|
            if piece.start_with?('<')
              linked += 1 if piece =~ /\A<a[\s>]/i
              linked -= 1 if piece =~ /\A<\/a>/i
              next piece
            end
            next piece if linked.positive?

            piece.gsub(pattern) do
              found = Regexp.last_match
              if found[:condition]
                Lookup.link('condition', CGI.unescapeHTML(found[:condition]), CGI.unescapeHTML(found[0]))
              elsif found.pre_match =~ /[A-Z][\w'-]*\s\z/
                found[0]
              else
                Lookup.link('action', CGI.unescapeHTML(found[:action]), CGI.unescapeHTML(found[0]))
              end
            end
          end.join
        end

        # Longest names first, so "Command an Animal" isn't read as a shorter one. Nil when there are no names. Kept
        # until the index changes.
        def self.rules_pattern
          version = Lookup.version
          return @rules_pattern.last if @rules_pattern && @rules_pattern.first == version

          @rules_pattern = [ version, build_rules_pattern ]
          @rules_pattern.last
        end

        def self.build_rules_pattern
          names = lambda do |kind|
            found = Lookup.names_of(kind).sort_by { |one| -one.size }.map { |one| Regexp.escape(CGI.escapeHTML(one)) }
            found.empty? ? '(?!)' : found.join('|')
          end
          return nil if Lookup.names_of('condition').empty? && Lookup.names_of('action').empty?

          /\b(?:(?<condition>(?i:#{names.call('condition')}))(?:\s\d+)?|(?<action>#{names.call('action')})(?:e?s|e?d)?)\b/
        end

        # Every line of text that opens with a leader, its leader in bold, but not a table row's first cell ("Trained | 15").
        # A sample tasks heading is bold too, and opens a paragraph of its own, apart from the degrees of success above it.
        def self.bold_leaders(html)
          pattern = /^(#{LEADERS.map { |one| Regexp.escape(one) }.join('|')})(?= (?!\| ))/

          html.gsub(pattern) { "<strong>#{$1}</strong>" }.gsub(SAMPLE_TASKS) { |line| "\n<strong>#{line}</strong>" }
        end

        def self.italic(inner, link_spells)
          if link_spells
            found = Lookup.canonical('spell', CGI.unescapeHTML(inner))
            return "<em>#{Lookup.link('spell', found, CGI.unescapeHTML(inner))}</em>" if found
          end

          "<em>#{inner}</em>"
        end

        def self.paragraphs(html)
          html.strip.split(/\n{2,}/).map { |para| blocks(para.strip.split("\n")) }.join
        end

        # A table row in config text: its cells parted by " | " ("**1** | You spin just like the top.").
        TABLE_CELL = ' | '.freeze

        # A cell that is all bold, as a table's heading row writes each of its cells.
        BOLD_CELL = /\A<strong>(?:(?!<\/strong>).)*<\/strong>\z/

        # A list item in config text: a line that opens with "- ".
        LIST_ITEM = /\A- /

        # One paragraph's lines: a run of list items as a list, a run of two or more table rows as a table, the
        # lines around them as text.
        def self.blocks(lines)
          runs = lines.chunk_while { |one, two| kind(one) == kind(two) }.map do |run|
            type = kind(run.first)
            [ type == :row && run.size < 2 ? :text : type, run ]
          end

          runs.chunk_while { |one, two| one.first == :text && two.first == :text }.map do |group|
            type, run = group.first
            case type
            when :item then list(run)
            when :row then table(run)
            else "<p>#{group.flat_map(&:last).join('<br>')}</p>"
            end
          end.join
        end

        def self.kind(line)
          return :item if line.match?(LIST_ITEM)
          return :row if row?(line)

          :text
        end

        def self.row?(line)
          line.include?(TABLE_CELL)
        end

        def self.list(lines)
          "<ul class=\"pf2-card-list\">#{lines.map { |line| "<li>#{line.sub(LIST_ITEM, '')}</li>" }.join}</ul>"
        end

        # A first row whose cells are all bold is the heading. The table sits in a box that scrolls sideways, so
        # a narrow card doesn't squash its columns.
        def self.table(lines)
          rows = lines.map { |line| line.split(TABLE_CELL).map(&:strip) }
          head = rows.first.all? { |cell| cell.match?(BOLD_CELL) } ? rows.shift : nil

          heading = head ? "<thead><tr>#{head.map { |cell| "<th>#{cell.delete_prefix('<strong>').delete_suffix('</strong>')}</th>" }.join}</tr></thead>" : ''
          body = rows.map { |row| "<tr>#{row.map { |cell| "<td>#{cell}</td>" }.join}</tr>" }.join

          "<div class=\"pf2-card-table-wrap\"><table class=\"pf2-card-table\">#{heading}<tbody>#{body}</tbody></table></div>"
        end

        # The lines that open `text` with one of `labels` written in bold (`**Trigger** ...`), lifted out as
        # [ [ label, text ] ], and what's left. A run ends at a line break or at "; **".
        def self.lift_bold(text, labels)
          lifted = []
          rest = text.to_s
          pattern = /\A\s*\*\*(#{labels.map { |one| Regexp.escape(one) }.join('|')})\*\*:?\s*/

          while (match = rest.match(pattern))
            rest = rest[match.end(0)..]
            stop = rest.index(/%r|;\s*\*\*/i) || rest.size
            lifted << [ match[1], rest[0...stop].strip.sub(/;\z/, '') ]
            rest = rest[stop..].sub(/\A;\s*/, '').sub(/\A(%r)+/i, '')
          end

          [ lifted, rest ]
        end

        # The same for Foundry text, which writes the label as a plain word (`Trigger An ally...%r`).
        def self.lift_plain(text, labels)
          lifted = []
          rest = text.to_s
          pattern = /\A\s*(#{labels.map { |one| Regexp.escape(one) }.join('|')}) /

          while (match = rest.match(pattern))
            rest = rest[match.end(0)..]
            stop = rest.index(/%r/i) || rest.size
            lifted << [ match[1], rest[0...stop].strip ]
            rest = rest[stop..].sub(/\A(%r)+/i, '')
          end

          [ lifted, rest ]
        end
      end
    end
  end
end
