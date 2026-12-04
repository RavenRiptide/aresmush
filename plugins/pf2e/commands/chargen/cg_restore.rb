module AresMUSH
  module Pf2e
    # Shell only: `ChargenStep` asks whether the pick may be made, records it for `cg/undo`, and runs it.
    # Which stages may be rewound to is Pf2e::Chargen::Lifecycle.restore; moving the character is
    # Pf2e::Checkpoints.
    class PF2RestoreChargenCmd
      include CommandHandler

      attr_accessor :checkpoint

      def parse_args
        self.checkpoint = downcase_arg(cmd.args)
      end

      def handle
        result = ChargenStep.run(enactor, 'restore_stage', 'checkpoint' => self.checkpoint)
        ChargenStep.emit!(client, result)
      end
    end
  end
end
