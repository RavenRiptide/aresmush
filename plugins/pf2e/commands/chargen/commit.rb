module AresMUSH
  module Pf2e
    # Shell only: `ChargenStep` asks whether the pick may be made, records it for `cg/undo`, and runs it.
    # The stage machine and its completeness checks are Pf2e::Chargen::Lifecycle; what each stage sets up
    # when it's committed is `ChargenStep::STAGE_SETUP`.
    class PF2CommitCmd
      include CommandHandler

      attr_accessor :commit

      def parse_args
        # What am I committing?
        self.commit = downcase_arg(cmd.args)
      end

      def required_args
        [ self.commit ]
      end

      def handle
        result = ChargenStep.run(enactor, 'commit_stage', 'stage' => self.commit)
        ChargenStep.emit!(client, result)
      end
    end
  end
end
