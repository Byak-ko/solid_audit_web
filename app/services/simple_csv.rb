# Minimal RFC 4180 writer. Ruby 3.4 ships `csv` as a bundled gem that is not in
# the Gemfile, and writing is all this app needs.
module SimpleCsv
  FORMULA_TRIGGERS = /\A[=+\-@\t\r]/

  module_function

  def dump(header, rows)
    ([ header ] + rows).map { |row| line(row) }.join
  end

  def line(values)
    values.map { |v| field(v) }.join(",") + "\n"
  end

  def field(value)
    text = value.is_a?(Float) ? value.round(6).to_s : value.to_s
    text = "'#{text}" if value.is_a?(String) && text.match?(FORMULA_TRIGGERS)
    text.match?(/[",\r\n]/) ? "\"#{text.gsub('"', '""')}\"" : text
  end
end
