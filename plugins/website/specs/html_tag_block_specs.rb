require "plugin_test_loader"

module AresMUSH
  module Website
    describe StartHtmlBlockMarkdownExtension do
      def render(text)
        text.gsub(StartHtmlBlockMarkdownExtension.regex) { StartHtmlBlockMarkdownExtension.parse(Regexp.last_match) }
      end

      it "should keep a single class" do
        expect(render('[[div class="ea-grid"]]')).to eq '<div class="ea-grid">'
      end

      it "should keep every class when there are several" do
        expect(render('[[div class="ea-grid ea-banner"]]')).to eq '<div class="ea-grid ea-banner">'
        expect(render("[[span class='one two three']]")).to eq "<span class='one two three'>"
      end

      it "should keep a class without quotes" do
        expect(render('[[td class=ea-td]]')).to eq '<td class=ea-td>'
      end

      it "should drop every other attribute" do
        expect(render('[[div style="color:red" class="one two" onclick="x()"]]')).to eq '<div class="one two">'
        expect(render('[[div data-class="one"]]')).to eq '<div >'
        expect(render('[[div class="one"onclick="x()"]]')).to eq '<div class="one">'
      end

      it "should render several classes through the wiki formatter" do
        allow(Global).to receive(:read_config).and_return(nil)
        allow(Website).to receive(:get_emoji_regex).and_return(/(\u{2764})/)
        formatter = WikiMarkdownFormatter.new(true, Website)
        html = formatter.to_html("[[div class=\"ea-grid ea-banner\"]]\nSome **bold** text\n[[/div]]")

        expect(html).to include '<div class="ea-grid ea-banner">'
        expect(html).to include '<strong>bold</strong>'
        expect(html).to include '</div>'
      end
    end
  end
end
