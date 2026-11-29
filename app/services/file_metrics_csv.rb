module FileMetricsCsv
  COLUMNS = %w[
    file_path loc wmc cbo lcom4 dit rfc avg_cc mi
    halstead_volume halstead_difficulty halstead_effort halstead_bugs
    violations_count debt_minutes
    flagged_by_sqale flagged_by_ck flagged_by_mi flagged_by_halstead consensus_count
  ].freeze

  module_function

  def rows(analysis)
    analysis.file_reports.order(:file_path).pluck(*COLUMNS)
  end

  def generate(analysis)
    SimpleCsv.dump(COLUMNS, rows(analysis))
  end
end
