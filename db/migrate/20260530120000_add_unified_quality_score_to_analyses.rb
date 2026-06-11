class AddUnifiedQualityScoreToAnalyses < ActiveRecord::Migration[8.1]
  def change
    # Single 0..100 composite that aggregates SQALE, C&K, MI, Halstead and
    # security onto one common scale (see Quality::UnifiedQualityScore).
    # Persisted so the dashboard can chart it over time without recomputation.
    add_column :analyses, :unified_quality_score, :integer
  end
end
