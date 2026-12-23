module AresMUSH
  module Pf2e

    # The Level Advancement tab of the profile. Only the character themselves may ask for any of these. A request
    # that changes the level sends back the `stamp` of the view it was made from, and answers the new view with
    # `notices` or `refused`.

    # `pf2AdvanceState` - the tab as the level stands: `{ id }`.
    class PF2AdvanceStateHandler
      def handle(request)
        AdvanceWeb.answer(request) { |char| AdvanceView.of(char) }
      end
    end

    # `pf2AdvanceAct` - one choice made on the tab: `{ id, action, args, stamp }`.
    class PF2AdvanceActHandler
      def handle(request)
        AdvanceWeb.answer(request) { |char| AdvanceWeb.act(char, request.args['action'], request.args['args'], request.args['stamp']) }
      end
    end

    # `pf2AdvanceOptions` - one page of an open pick's list: `{ id, element, filter, page, all, group }`.
    class PF2AdvanceOptionsHandler
      def handle(request)
        AdvanceWeb.answer(request) { |char| AdvanceWeb.options(char, request.args) }
      end
    end

    # `pf2AdvanceUndo` - takes back the last change: `{ id, stamp }`.
    class PF2AdvanceUndoHandler
      def handle(request)
        AdvanceWeb.answer(request) { |char| AdvanceWeb.move(char, 'undo', request.args['stamp']) }
      end
    end

    # `pf2AdvanceRedo` - puts back the last change Undo took back: `{ id, stamp }`.
    class PF2AdvanceRedoHandler
      def handle(request)
        AdvanceWeb.answer(request) { |char| AdvanceWeb.move(char, 'redo', request.args['stamp']) }
      end
    end
  end
end
