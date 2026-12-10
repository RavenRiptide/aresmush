module AresMUSH
  module Pf2e
    module Lookup

      # Game text to HTML for a card: `%r` line breaks (two make a paragraph), `%t`, `**bold**`, `*italic*`,
      # `` `code` ``, and the action tokens `[1]` `[2]` `[3]` `[r]` `[f]`. Everything else is escaped, and
      # colour codes are dropped. It deliberately skips the wiki's markdown, which runs every wiki extension
      # and the site's HTML setting over the text.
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

        # Every line of text that opens with a leader, its leader in bold.
        def self.bold_leaders(html)
          pattern = /^(#{LEADERS.map { |one| Regexp.escape(one) }.join('|')})(?= )/

          html.gsub(pattern) { "<strong>#{$1}</strong>" }.gsub(SAMPLE_TASKS) { |line| "<strong>#{line}</strong>" }
        end

        def self.italic(inner, link_spells)
          if link_spells
            found = Lookup.canonical('spell', CGI.unescapeHTML(inner))
            return "<em>#{Lookup.link('spell', found, CGI.unescapeHTML(inner))}</em>" if found
          end

          "<em>#{inner}</em>"
        end

        def self.paragraphs(html)
          html.strip.split(/\n{2,}/).map { |para| "<p>#{para.strip.gsub("\n", '<br>')}</p>" }.join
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
