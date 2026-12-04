module AresMUSH
  module Pf2e

    # `pf2ChargenState` - the Pathfinder 2e tab of the chargen page: `{ id }`.
    class PF2ChargenStateHandler
      def handle(request)
        ChargenWeb.answer(request) { |char, viewer| ChargenView.of(char, viewer) }
      end
    end

    # `pf2ChargenAct` - one choice made on the tab: `{ id, action, args }`. Only the character themselves, and not
    # while their application is submitted.
    class PF2ChargenActHandler
      def handle(request)
        ChargenWeb.answer(request, write: true) do |char, viewer|
          ChargenWeb.act(char, viewer, request.args['action'], request.args['args'])
        end
      end
    end

    # `pf2ChargenOptions` - one page of a step 4 list: `{ id, element, filter, page, all }`. Only the character
    # themselves, who are the only one offered the controls that open a list.
    class PF2ChargenOptionsHandler
      def handle(request)
        ChargenWeb.answer(request, write: true) { |char, _viewer| ChargenWeb.options(char, request.args) }
      end
    end

    # `pf2ChargenUndo` - takes back the last change: `{ id }`.
    class PF2ChargenUndoHandler
      def handle(request)
        ChargenWeb.answer(request, write: true) { |char, viewer| ChargenWeb.move(char, viewer, 'undo') }
      end
    end

    # `pf2ChargenRedo` - puts back the last change Undo took back: `{ id }`.
    class PF2ChargenRedoHandler
      def handle(request)
        ChargenWeb.answer(request, write: true) { |char, viewer| ChargenWeb.move(char, viewer, 'redo') }
      end
    end

    # `pf2ChargenSheet` - the finished sheet on the tab's Done step, laid out as the profile's Sheet tab:
    # `{ id }`. A sheet exists once the basic information is committed.
    class PF2ChargenSheetHandler
      def handle(request)
        ChargenWeb.answer(request) do |char, _viewer|
          next ProfileSheet.error(Err.new(:no_sheet, 'pf2e.cg_web_no_sheet_yet', 'name' => char.name)) unless Sheet.available(char, 'all').ok?

          SheetView.of(char)
        end
      end
    end
  end
end
