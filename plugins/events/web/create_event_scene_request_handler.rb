module AresMUSH
  module Events
    class CreateEventSceneRequestHandler
      def handle(request)
        event_id = request.args['event_id']
        enactor = request.enactor
        
        error = Website.check_login(request)
        return error if error
        
        request.log_request
        
        event = Event[event_id.to_i]
        if (!event)
          return { error: t('webportal.not_found') }
        end        
        
        # Emblem of Ea: Custom Ares change: organizer or staff only, and one open scene per event (eaevents)
        if (!Events.can_manage_event?(enactor, event))
          return { error: t('dispatcher.not_allowed') }
        end
        existing = EaEvents.open_event_scene(event)

        scene = Events.create_event_scene(event, enactor)
        {
          scene_id: scene.id,
          existing: !!existing # Emblem of Ea: Custom Ares change: one open scene per event (eaevents)
        }
      end
    end
  end
end


