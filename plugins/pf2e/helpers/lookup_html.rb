module AresMUSH
  module Pf2e
    module Lookup

      # A card hash as HTML, for wiki pages. The markup and classes match the portal's `Pf2Card` component, so one
      # stylesheet draws both. One line, because the wiki's finalizer reads the page line by line.
      module Html

        def self.card(card)
          parts = [ '<div class="pf2-card">', head(card), traits(card), stats(card) ]
          parts << "<div class=\"pf2-card-body\">#{card[:body]}</div>" unless card[:body].to_s.empty?
          parts << after(card) unless card[:after].to_s.empty?
          parts << '</div>'
          parts.join
        end

        def self.head(card)
          label = card[:label].to_s.empty? ? '' : "<span class=\"pf2-card-label\">#{CGI.escapeHTML(card[:label])}</span>"

          "<div class=\"pf2-card-head\"><h4 class=\"pf2-card-name\">#{CGI.escapeHTML(card[:name])} #{card[:actions]}</h4>#{label}</div>"
        end

        def self.traits(card)
          cells = []
          rarity = card[:rarity].to_s

          unless rarity.empty? || rarity == 'common'
            cells << "<td class=\"trait-#{rarity}\">#{compendium_link(card[:kind], { 'rarity' => rarity }, rarity)}</td>"
          end

          Array(card[:traits]).each do |trait|
            cells << "<td class=\"trait-keyword\">#{compendium_link(card[:kind], { 'trait' => trait.to_s.downcase }, trait)}</td>"
          end

          return '' if cells.empty?

          "<table class=\"trait-table pf2-card-traits\"><tbody><tr>#{cells.join}</tr></tbody></table>"
        end

        def self.stats(card)
          return '' if Array(card[:stats]).empty?

          rows = card[:stats].map do |label, html|
            "<div class=\"pf2-card-stat\"><dt>#{CGI.escapeHTML(label)}</dt><dd>#{html}</dd></div>"
          end

          "<dl class=\"pf2-card-stats\">#{rows.join}</dl>"
        end

        def self.after(card)
          heading = card[:kind] == 'spell' ? '<h5>Heightened</h5>' : ''

          "<div class=\"pf2-card-after\">#{heading}#{card[:after]}</div>"
        end

        # A link to the compendium showing `kind`, filtered.
        def self.compendium_link(kind, filters, text)
          "<a href=\"#{CGI.escapeHTML(compendium_url({ 'kind' => kind }.merge(filters)))}\">#{CGI.escapeHTML(text.to_s)}</a>"
        end

        def self.compendium_url(filters)
          query = filters.reject { |_key, value| value.to_s.empty? }

          query.empty? ? '/pf2/compendium' : "/pf2/compendium?#{URI.encode_www_form(query)}"
        end

        # An index row's action code as icons: 1, 2, 3, r, f, a range "1-3", a choice "1/2", or "long".
        def self.code_icons(code)
          text = code.to_s

          case text
          when '' then ''
          when 'long' then '1 minute or more'
          when /\A(\d)([-\/])(\d)\z/ then "#{Text.icon($1)} #{$2 == '-' ? 'to' : 'or'} #{Text.icon($3)}"
          else Text.icon(text)
          end
        end
      end
    end
  end
end
