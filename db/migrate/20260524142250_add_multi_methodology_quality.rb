class AddMultiMethodologyQuality < ActiveRecord::Migration[8.1]
  def change
    add_column :file_reports, :mi, :float
    add_column :file_reports, :halstead_volume, :float
    add_column :file_reports, :halstead_difficulty, :float
    add_column :file_reports, :halstead_effort, :float
    add_column :file_reports, :halstead_bugs, :float

    add_column :file_reports, :consensus_count, :integer, default: 0, null: false
    add_column :file_reports, :flagged_by_sqale, :boolean, default: false, null: false
    add_column :file_reports, :flagged_by_ck, :boolean, default: false, null: false
    add_column :file_reports, :flagged_by_mi, :boolean, default: false, null: false
    add_column :file_reports, :flagged_by_halstead, :boolean, default: false, null: false

    add_index :file_reports, :consensus_count

    add_column :analyses, :ck_score, :integer
    add_column :analyses, :maintainability_index, :integer
    add_column :analyses, :halstead_health, :integer
    add_column :analyses, :halstead_bugs, :float
    add_column :analyses, :mood_mhf, :float
    add_column :analyses, :mood_mif, :float
    add_column :analyses, :mood_cof, :float
  end
end
