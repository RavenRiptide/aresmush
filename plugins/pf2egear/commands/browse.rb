module AresMUSH
  module Pf2egear
    class PF2BrowseGearCmd
      include CommandHandler

      attr_accessor :category

      def parse_args
        self.category = downcase_arg(cmd.args)
      end

      def required_args
        [ self.category ]
      end

      def handle
        kind = Pf2e::SpellItems.kind(self.category)

        return browse_spell_items(kind) if kind
        return browse_runes if %w{rune runes}.include?(self.category)
        return browse_materials if %w{material materials}.include?(self.category)

        category = Pf2egear::Inventory.shop_category(self.category)

        unless category
          client.emit_failure t('pf2egear.bad_shop_category', :category => self.category, :cmd => 'browse',
                                :categories => (Pf2egear::Inventory.shop_category_names + %w{scroll wand rune}).join(', '))
          return
        end

        self.category = category
        list = Global.read_config(Pf2egear::Inventory.config(category)) || {}

        # The list shows what the character can buy: items of their level or lower, common or ones they
        # have access to, and not something only a class feature makes, such as a versatile vial, or a magical
        # assistive item, which comes only from staff through its RPP spend.
        charlevel = enactor.pf2_level
        access = Pf2e::ItemAccess.of(enactor)
        available_items = list.select do |k,v|
          v['level'] <= charlevel && !v['made_only'] && !Pf2e::AssistiveSpend.gated?(v) && Pf2e::ItemAccess.allows?(access, self.category, k, v)
        end

        template = Pf2eBrowseGearTemplate.new(enactor, self.category, available_items.sort.to_h)

        # Every row asks whether the character is proficient, which reads their effects and feats.
        # Holding the sheet reads them once for the list rather than once per item.
        client.emit Pf2e::SheetReads.holding(enactor) { template.render }

      end

      # Scrolls and wands hold any spell, so they aren't listed one by one: the table of what each rank costs,
      # and how to buy one.
      def browse_spell_items(kind)
        row = Pf2e::SpellItems.table[kind]
        lines = (row['ranks'] || {}).sort_by { |rank, _at| rank.to_i }.map do |rank, at|
          t('pf2e.spell_item_browse_line', :rank => rank, :level => at['level'], :price => Pf2egear.display_money(at['price']))
        end

        title = t('pf2e.spell_item_browse_title', :kind => kind.capitalize)
        footer = [ t('pf2e.spell_item_browse_how', :kind => kind) ]
        footer << t('pf2e.spell_item_browse_specialty') unless (row['specialties'] || {}).empty?

        client.emit BorderedListTemplate.new(lines + [ '' ] + footer, title).render
      end

      # Precious materials go into an item rather than being one, so they get a table of their own: each
      # material's grades by kind of item, with the level and price of each.
      def browse_materials
        lines = []

        Materials.materials.each do |name, row|
          rpp = ((Materials.table['rpp'] || {})[row['rarity'].to_s]).to_i
          key = rpp.positive? ? 'pf2egear.material_browse_heading' : 'pf2egear.material_browse_heading_common'
          lines << t(key, :material => name, :rarity => row['rarity'], :rpp => rpp)

          (row['grades'] || {}).each do |kind, grades|
            shown = grades.map do |grade, at|
              t('pf2egear.material_browse_grade', :grade => grade, :level => at['level'],
                :price => Pf2egear.display_money(at['price'].to_i))
            end

            lines << t('pf2egear.material_browse_kind', :kind => t("pf2egear.material_kind_#{kind}"), :grades => shown.join(', '))
          end
        end

        footer = [ '', t('pf2egear.material_browse_price'), t('pf2egear.material_browse_how') ]

        client.emit BorderedListTemplate.new(lines + footer, t('pf2egear.material_browse_title')).render
      end

      # Runes go on an item rather than being one, so they get a list of their own: every grade of each
      # fundamental rune, then the property runes the character could buy, with what each is etched onto.
      def browse_runes
        client.emit BorderedListTemplate.new(rune_lines, t('pf2egear.rune_browse_title')).render
      end

      def rune_lines
        lines = [ t('pf2egear.rune_browse_fundamental') ]

        RuneVendor.fundamentals.each_value do |runes|
          runes.each_value do |grades|
            grades.sort_by { |grade, _row| grade.to_i }.each { |_grade, row| lines << rune_line(row['name'], row) }
          end
        end

        access = Pf2e::ItemAccess.of(enactor)
        buyable = Pf2egear.runes.select do |name, info|
          info['level'].to_i <= enactor.pf2_level.to_i && Pf2e::ItemAccess.allows?(access, 'runes', name, info)
        end

        { 'weapon' => 'weapons', 'armor' => 'armor' }.each_pair do |kind, shown|
          lines << ''
          lines << t('pf2egear.rune_browse_property', :kind => shown)

          buyable.select { |_name, info| info['kind'] == kind }.sort_by { |name, info| [ info['level'].to_i, name ] }
                 .each do |name, info|
                   lines << rune_line(name, info)
                   # A rune for any weapon or any armor says nothing more; one for some says which.
                   lines << "    only on #{RuneFit::USAGES.dig(info['usage'].to_s, 1)}" unless %w{weapon armor}.include?(info['usage'])
                 end
        end

        lines + [ '', t('pf2egear.rune_browse_how') ]
      end

      def rune_line(name, info)
        "#{name.to_s.ljust(30)} #{"level #{info['level']}".ljust(10)} #{Pf2egear.display_money(info['price'].to_i).strip}"
      end

    end
  end
end
