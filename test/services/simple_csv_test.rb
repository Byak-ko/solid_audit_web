require "test_helper"

class SimpleCsvTest < ActiveSupport::TestCase
  test "quotes fields with separators, quotes and line breaks" do
    assert_equal %("a,b","say ""hi""","x\r\ny"\n), SimpleCsv.line([ "a,b", 'say "hi"', "x\r\ny" ])
  end

  test "text that a spreadsheet would run as a formula is neutralised" do
    assert_equal "'=HYPERLINK(1),-3,'@x\n", SimpleCsv.line([ "=HYPERLINK(1)", -3, "@x" ])
  end
end
