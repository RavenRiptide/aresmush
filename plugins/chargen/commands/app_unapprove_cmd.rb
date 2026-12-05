module AresMUSH
  module Chargen
    class AppUnapproveCmd
      include CommandHandler
      
      attr_accessor :name, :confirm

      def parse_args
        args = cmd.parse_args(ArgParser.arg1_equals_optional_arg2) # Emblem of Ea: Custom Ares change: app/unapprove <name>=confirm (alttracker)
        self.name = trim_arg(args.arg1)
        self.confirm = args.arg2 # Emblem of Ea: Custom Ares change: app/unapprove <name>=confirm (alttracker)
      end
      
      def required_args
        [ self.name ]
      end

      def check_permission
        return t('dispatcher.not_allowed') if !Chargen.can_approve?(enactor)
        return nil
      end
      
      def handle
        ClassTargetFinder.with_a_character(self.name, client, enactor) do |model|
          if (!model.is_approved?)
            client.emit_failure t('chargen.not_approved', :name => model.name) 
            return
          end

          warning = AltTracker::Unapprove.warning(model, AltTracker::Unapprove.confirmed?(self.confirm)) # Emblem of Ea: Custom Ares change: warn before unapproving a character who has played (alttracker)
          return client.emit_failure(warning) if warning # Emblem of Ea: Custom Ares change: warn before unapproving a character who has played (alttracker)

          model.update(approval_job: nil)
          model.update(chargen_locked: false)
          Roles.remove_role(model, "approved")
          client.emit_success t('chargen.app_unapproved', :name => model.name)
        end
      end
    end
  end
end