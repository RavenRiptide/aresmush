module AresMUSH

  module Events
    class EventCreateSceneCmd
      include CommandHandler
      
      attr_accessor :num
      
      def parse_args
        self.num = integer_arg(cmd.args)
      end
      
      def required_args
        [ self.num ]
      end
      
      def handle
        Events.with_an_event(self.num, client, enactor) do |event|
          # Emblem of Ea: Custom Ares change: organizer or staff only, and one open scene per event (eaevents)
          if (!Events.can_manage_event?(enactor, event))
            client.emit_failure t('dispatcher.not_allowed')
            return
          end
          existing = EaEvents.open_event_scene(event)
          scene = Events.create_event_scene(event, enactor)
          client.emit_ooc t('eaevents.event_scene_exists', :title => event.title, :num => scene.id) if existing
          Rooms.move_to(client, enactor, scene.room)
        end
      end
    end
  end
end
