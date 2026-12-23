module AresMUSH
  module Pf2e

    # Drives the Level Advancement tab's requests for a character, and types the same picks, so a spec can level
    # one character each way.
    module AdvanceWebDriver

      class Transcript
        attr_reader :lines
        def initialize; @lines = []; end
        def logged_in?; true; end
        def screen_reader; false; end
        def char; nil; end
        def width; 80; end
        def to_s; "AdvanceWebDriver"; end
        def emit_success(msg); @lines << msg.to_s; end
        def emit_failure(msg); @lines << "FAILED: #{msg}"; end
        def emit_ooc(msg); @lines << msg.to_s; end
        def emit(msg); @lines << msg.to_s; end
      end

      def set_up_web
        bootstrapper = AresMUSH::Bootstrapper.new
        bootstrapper.config_reader.load_game_config
        bootstrapper.db.load_config

        allow(Jobs).to receive(:notify)
        allow(Login).to receive(:notify)
        allow(Website).to receive(:check_login).and_return(nil)

        @chars = []
      end

      def fresh(char = @char)
        Character[char.id]
      end

      def make(name)
        found = Character.create(:name => "#{name}#{rand(1000000)}")
        @chars << found
        found
      end

      # An approved character of the class at `level`, built by the same picks every time.
      def built(charclass, level = 1, option: nil)
        @char = make("AdvAct")
        builder = AutoBuilder.new(@char)
        builder.build_level_one(charclass, option: option)
        builder.advance_to(level)
        raise builder.notes.join("\n") unless fresh.pf2_level == level

        fresh
      end

      def score(scores)
        Ledger.write(fresh, :source_type => 'staff', :source_ref => 'spec', :effective_level => nil) do |txn|
          scores.each { |name, to| txn.grant('set_ability_score', 'ability' => name, 'to' => to) }
        end
      end

      def request(handler, args = {}, viewer: nil, char: @char)
        handler.new.handle(double(:args => { 'id' => char.id }.merge(args), :enactor => viewer || fresh(char)))
      end

      def view
        request(PF2AdvanceStateHandler)
      end

      # A pick from a page that shows the level as it stands, unless a stamp is given. The pick's own
      # arguments may be written without braces, which Ruby reads as keywords.
      def act(action, args = {}, stamp: view[:stamp], viewer: nil, **unbraced)
        request(PF2AdvanceActHandler, { 'action' => action, 'args' => args.merge(unbraced), 'stamp' => stamp }, :viewer => viewer)
      end

      def undo(stamp: view[:stamp])
        request(PF2AdvanceUndoHandler, { 'stamp' => stamp })
      end

      def redo_step(stamp: view[:stamp])
        request(PF2AdvanceRedoHandler, { 'stamp' => stamp })
      end

      def options(element, args = {})
        request(PF2AdvanceOptionsHandler, { 'element' => element }.merge(args))
      end

      # Every row of a list, page by page.
      def every(element, args = {})
        found = []

        (1..100).each do |page|
          answer = options(element, args.merge('page' => page))
          found.concat(answer[:rows])
          break unless answer[:more]
        end

        found
      end

      def say(text, char: @char)
        client = Transcript.new
        cmd = Command.new(text)
        handler = AutoBuilder::PLUGINS.lazy.map { |name| (AresMUSH.const_get(name).get_cmd_handler(client, cmd, fresh(char)) rescue nil) }.find { |h| h }
        raise "no handler for #{text}" unless handler

        handler.new(client, cmd, fresh(char)).on_command
        client.lines
      end

      def open_pick(kind, type = nil, from: view)
        from[:open].find { |one| one[:kind] == kind && (type.nil? || one[:type] == type) }
      end
    end
  end
end
