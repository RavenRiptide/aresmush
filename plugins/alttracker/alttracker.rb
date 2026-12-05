$:.unshift File.dirname(__FILE__)

module AresMUSH
  module AltTracker

    def self.plugin_dir
      File.dirname(__FILE__)
    end

    def self.shortcuts
      Global.read_config("alttracker", "shortcuts")
    end

    def self.get_cmd_handler(client, cmd, enactor)
      case cmd.root
      when "register"
        return RegisterPlayerCmd
      when "alts"
        return ViewAltsCmd
      when "alt"
        case cmd.switch
        when "add"
          return AddAltCmd
        when "unregister"
          return UnregisterAltCmd
        when "unban"
          return UnbanPlayerCmd
        when "remove", "ban"
          return RetiredAltCmd
        end
      when "email"
        return ChangeEmailCmd
      when "codeword"
        return ChangeCodeWordCmd
      end
      nil
    end

    def self.get_event_handler(event_name)
      nil
    end

    def self.get_web_request_handler(request)
      case request.cmd
      when "altRegistration"
        return AltRegistrationRequestHandler
      when "altRegister"
        return AltRegisterRequestHandler
      when "altChangeEmail"
        return AltChangeEmailRequestHandler
      when "altChangeCodeword"
        return AltChangeCodewordRequestHandler
      when "altAddAlt"
        return AltAddAltRequestHandler
      when "altUnregister"
        return AltUnregisterRequestHandler
      when "altLookup"
        return AltLookupRequestHandler
      when "altUnban"
        return AltUnbanRequestHandler
      end
      nil
    end

  end
end
