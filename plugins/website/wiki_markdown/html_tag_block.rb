module AresMUSH
  module Website
    class StartHtmlBlockMarkdownExtension
      def self.regex
        /(<p>)?(<br>)?\[\[(div|span|table|th|tr|td|tbody|thead|pre|br)([^\]]*)\]\](<\/?br\/?>)?(<\/p>)?/i
      end
      
      def self.parse(matches)
        tag = matches[3]
        attrs = matches[4][/(?<!\S)class=("[^"]*"|'[^']*'|[^\s"'>]+)/i] # Emblem of Ea: Custom Ares change: keep every class in class="one two"; stock cuts it at the space

        return "" if !tag
        
        "<#{tag} #{attrs}>"
      end
    end
    
    class EndHtmlBlockMarkdownExtension
      def self.regex
        /(<p>)?(<br>)?\[\[\/(div|span|table|th|tr|td|tbody|thead|pre)\]\](<\/?br\/?>)?(<\/p>)?/i
      end
      
      def self.parse(matches)        
        tag = matches[3]

        return "" if !tag

        "</#{tag}>"
      end
    end
  end
end